"""Uses the full config the way a person would, with a virtual pointer and keyboard, and watches what happens.
Programs that would power off or record the machine are replaced by stubs that only log the request.
Run by tests/config/run.sh. Usage: driver.py CONFIG SCRIPT [SHOTS]"""
import os, re, subprocess as sp, sys, time, pathlib, json
HERE = pathlib.Path(__file__).resolve().parent; ROOT = HERE.parent.parent
B = str(ROOT / "build/bloodshell"); CFG = pathlib.Path(sys.argv[1]).resolve(); SHOTS = sys.argv[3] if len(sys.argv) > 3 else None
R = os.environ["XDG_RUNTIME_DIR"]; W, H = 1536, 960
SC = float(os.environ.get("SC", "1.25")); W, H = round(1920 / SC), round(1200 / SC)
bin_, home, log = pathlib.Path(R) / "bin", pathlib.Path(R) / "home", pathlib.Path(R) / "cmds"
scripts = home / ".config/hypr/scripts"; scripts.mkdir(parents=True); log.touch()
def stub(path, body=""): path.write_text(f'#!/bin/sh\necho "{path.name} $*" >> {log}\n{body}\n'); path.chmod(0o755)
for n in "systemctl loginctl hyprlock pavucontrol kitty poweroff reboot".split(): stub(bin_ / n)
stub(bin_ / "hyprsunset", "exec sleep 1000")
stub(scripts / "screenshot-all.sh"); stub(scripts / "screen-record.sh", 'trap "echo /tmp/x.mp4; exit 0" INT; while :; do sleep 0.05; done')
light = pathlib.Path(R) / "sys/class/backlight/intel"; light.mkdir(parents=True, exist_ok=True); (light / "max_brightness").write_text("400"); (light / "brightness").write_text("240")
env = {**os.environ, "HOME": str(home), "BLOODSHELL_SYS": R + "/sys", "XDG_CACHE_HOME": R + "/cache", "XDG_DATA_HOME": os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))}
os.environ.update(env)
for t in ("first", "second text", "https://example.org"): sp.run(["cliphist", "store"], input=t.encode()); time.sleep(.01)
p = sp.Popen([B, "run", *os.environ.get("BLOODSHELL_ARGS", "").split(), str(CFG)], stderr=open(R + "/usage.log", "w")); time.sleep(1.2)
inp = sp.Popen([str(ROOT / "build/bench/input")], stdin=sp.PIPE, stdout=sp.PIPE, text=True)
def do(s): inp.stdin.write(s + "\n"); inp.stdin.flush(); inp.stdout.readline()
do(f"size {W} {H}")
def ipc(*a): return sp.run([B, "ipc", "call", *a], capture_output=True, text=True).stdout.strip()
def tree():
    out, cur = {}, None
    for l in sp.run([B, "inspect"], capture_output=True, text=True).stdout.splitlines():
        m = re.match(r"(\S+)@\S+ (\d+)x(\d+)", l)
        if m: cur = out.setdefault(m[1], {"w": int(m[2]), "h": int(m[3]), "n": []}); continue
        m = re.match(r"\s+Kind\.(\w+) (-?\d+),(-?\d+) (\d+)x(\d+)(?: key=(\S+))?(?: (\*))?(?: \"(.*)\")?", l)
        if m and cur is not None: cur["n"].append(dict(kind=m[1], x=int(m[2]), y=int(m[3]), w=int(m[4]), h=int(m[5]), key=m[6], text=m[8] or ""))
    return out
def texts(w): return [n["text"] for n in tree().get(w, {"n": []})["n"] if n["text"]]
CHIP = {}
def origin(win, t):
    if win in ("bar", "screenshot"): return 0, 0
    if win == "toasts": return W - t[win]["w"] - 5, 65
    anchor = OPEN[-1]; b = [n for n in t["bar"]["n"] if n["key"] == anchor] or [n for n in t["bar"]["n"] if n["key"] == "center"]
    cx = b[0]["x"] + b[0]["w"] / 2; w = t[win]["w"]
    return min(max(cx - w / 2, 0), W - w), 30
OPEN = ["control"]
def at(win, what, nth=0):
    t = tree()
    if win not in t: raise LookupError(f"{win} is not open: {list(t)}")
    f = [n for n in t[win]["n"] if (n["text"] == what or n["key"] == what)]
    if len(f) <= nth: raise LookupError(f"there is no {what!r} in {win}: {texts(win)}")
    ox, oy = origin(win, t); n = f[nth]; return ox + n["x"] + n["w"] / 2, oy + n["y"] + n["h"] / 2
def move(win, what, nth=0, dx=0): x, y = at(win, what, nth); do(f"move {x + dx:.0f} {y:.0f}"); time.sleep(.03)
def click(win, what, button="left", nth=0, dx=0): move(win, what, nth, dx); do(f"click {button}"); time.sleep(.15)
def wheel(win, what, steps): move(win, what); do(f"wheel {steps}"); time.sleep(.2)
def key(k): do(f"key {k}"); time.sleep(.12)
def opens(name): return name in tree()
def cmds(): return log.read_text()
def fake(code): return sp.run(["gdbus", "call", "--session", "-d", "test.Fake", "-o", "/fake", "-m", "test.Fake.Run", code], capture_output=True, text=True).stdout
def hyprlog(): return open(R + "/hypr.log").read()
def close(): ipc("shell", "closePopups"); do(f"move {W/2} {H-40}"); time.sleep(.3)
def shot(n):
    if SHOTS: sp.run(["grim", f"{SHOTS}/{n}.png"])
bad = 0
def check(name, f, wait=1.5):
    global bad
    end = time.time() + wait; v = None
    while time.time() < end:
        try: v = f()
        except Exception as e: v = None; err = repr(e)
        if v: break
        time.sleep(.05)
    print("ok " if v else "FAIL", name, flush=True)
    if not v: bad += 1
def step(f):
    global bad
    try: f()
    except Exception as e: bad += 1; print("FAIL", f.__name__, repr(e)[:400], flush=True)
    close()
exec(open(HERE / (sys.argv[2] + ".py")).read())
alive = p.poll() is None
print("failures:", bad); print(open(R + "/usage.log").read()[:1500])
inp.stdin.close(); p.terminate(); p.wait()
sys.exit(0 if alive and bad == 0 else 1)
