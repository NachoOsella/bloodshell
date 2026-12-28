#!/usr/bin/env python3
"""Measures the full config inside bench/world. bench/run calls it; one JSON line per scenario.

  full.py startup DOTFILES ROUNDS PROGRAM...      startups alternated on the same desktop
  full.py cold DOTFILES ROUNDS PROGRAM...         the same, with nothing of theirs in the disk cache
  full.py life DOTFILES PROGRAM IDLE BUSY         one life: idle, changes, music, pointer, typing, menus...
  full.py monitors DOTFILES PROGRAM IDLE BUSY     with two monitors
  full.py reload DOTFILES PROGRAM ROUNDS          from saving a file of the config to seeing it
  full.py pixels DOTFILES PROGRAM SECONDS         what each one sends to the compositor
  full.py long DOTFILES PROGRAM MINUTES           mixed use, with the memory once per minute
"""
import io, json, os, re, shutil, subprocess as sp, sys, threading, time
import measure as m

BS = os.path.join(m.ROOT, "build/bloodshell")
RUN = os.environ["XDG_RUNTIME_DIR"]
SCALE = float(os.environ["BENCH_SCALE"])
MODE_W, MODE_H = map(int, os.environ.get("BENCH_MODE", "1920x1200").split("x"))
W, H = round(MODE_W / SCALE), round(MODE_H / SCALE)
WALL = "504945"
SHORTCUTS = ["control", "notifications", "power", "calculator", "clipboard", "network", "sound", "bluetooth", "energy", "system", "media", "calendar"]
# How each program draws: "bloodshell" is with the CPU, and "bloodshell-default" what it picks by itself. The three Quickshells run the same config, without changes.
PROGRAMS = {
    "bloodshell": {},
    "bloodshell-gpu": {},
    "bloodshell-default": {},
    "quickshell-gl": {"QSG_RHI_BACKEND": "opengl"},
    "quickshell-vk": {"QSG_RHI_BACKEND": "vulkan"},
    "quickshell-sw": {"QT_QUICK_BACKEND": "software"},
}


def drawing(name):
    """The option that makes bloodshell draw that way. Builds from before `--cpu` already drew with the CPU without it."""
    if name == "bloodshell-gpu":
        return ["--gpu"]
    r = sp.run([BS, "help"], capture_output=True, text=True)
    usage = r.stdout + r.stderr
    return ["--cpu"] if name == "bloodshell" and "--cpu" in usage else []


class Shell:
    def __init__(self, name, dots):
        self.name, self.env, self.ours = name, PROGRAMS[name], name.startswith("bloodshell")
        self.qs = [os.path.join(m.ROOT, "bench/lib/quickshell.sh")]
        self.conf = f"{dots}/bloodshell/.config/bloodshell" if self.ours else f"{dots}/quickshell/.config/quickshell"
        self.cmd = [BS, "run", *drawing(name), self.conf] if self.ours else [*self.qs, "-p", self.conf]

    def call(self, *args):
        """The same command a keyboard shortcut runs."""
        return [BS, "ipc", "call", *args] if self.ours else [*self.qs, "ipc", "-p", self.conf, "call", *args]

    def ipc(self, *args):
        return sp.run(self.call(*args), stdout=sp.DEVNULL, stderr=sp.DEVNULL).returncode == 0

    def start(self):
        self.proc = m.start(self.cmd, self.env)
        for _ in range(200):
            if self.ipc("shell", "closePopups"):
                break
            time.sleep(0.05)
        else:
            sys.exit(f"{self.name} does not answer")
        # If the card cannot be used, bloodshell goes on with the CPU: that is not what is being measured.
        if self.name == "bloodshell-gpu" and "drawing: GPU" not in sp.run([BS, "stats"], capture_output=True, text=True).stdout:
            sys.exit("bloodshell --gpu could not use the graphics driver")
        time.sleep(4)  # so the data from all the services can arrive

    def alive(self):
        if self.proc.poll() is not None:
            sys.exit(f"{self.name} closed by itself")

    def close(self):
        self.ipc("shell", "closePopups")
        time.sleep(0.35)


def fake(code):
    sp.run(["gdbus", "call", "--session", "-d", "test.Fake", "-o", "/fake", "-m", "test.Fake.Run", code], stdout=sp.DEVNULL, check=True)


def hypr(line):
    with open(f"{RUN}/hypr.ctl", "w") as f:
        f.write(line + "\n")


def grab(area):
    return sp.run(["grim", "-g", area, "-t", "ppm", "-"], capture_output=True, check=True).stdout


def bar():
    return grab(f"0,0 {W}x30")


def screen():
    return grab(f"0,0 {W}x{H}")


class Changes:
    """Changes the workspace `hz` times per second: data that both bars show."""

    def __init__(self, hz):
        self.hz, self.on, self.n = hz, True, 0
        self.thread = threading.Thread(target=self.loop)

    def loop(self):
        nxt = time.monotonic()
        with open(f"{RUN}/hypr.ctl", "w", buffering=1) as f:
            while self.on:
                self.n += 1
                f.write(f"workspace {self.n % 5 + 1}\n")
                nxt += 1 / self.hz
                time.sleep(max(0, nxt - time.monotonic()))

    def __enter__(self):
        self.thread.start()
        time.sleep(0.5)
        return self

    def __exit__(self, *_):
        self.on = False
        self.thread.join()


def window(shell, seconds, do=lambda: None):
    """What the program and its children used while `seconds` went by."""
    pids, comp = m.tree(shell.proc.pid), [int(os.environ["BENCH_COMP_PID"])]
    card, card_comp = m.Card(pids), m.Card(comp)
    c0, s0, w0, t0 = m.cpu_ns(pids), m.cpu_ns(comp), m.wakeups(pids), time.monotonic_ns()
    done0 = m.reaped_ns(pids)
    do()
    left = seconds - (time.monotonic_ns() - t0) / 1e9
    time.sleep(max(0, left))
    dt = time.monotonic_ns() - t0
    now = m.tree(shell.proc.pid)
    # The parent accumulates the children that were born and died in between.
    cpu = m.cpu_ns(now) - c0 + m.reaped_ns(now) - done0
    out = {"cpu_pct": 100 * cpu / dt, "cpu_ms": cpu / 1e6, "compositor_pct": 100 * (m.cpu_ns(comp) - s0) / dt, "wakeups_s": (m.wakeups(now) - w0) * 1e9 / dt, "children": len(now) - 1}
    # Of the card, apart from the CPU: the part of the compositor is what it spends putting the bar on the screen.
    out["card"], out["compositor_card"] = card.use(now), card_comp.use(comp)
    out.update(m.memory(now))
    shell.alive()
    return out


def emit(scenario, **row):
    print(json.dumps({"scenario": scenario, **row}), flush=True)


def startup(dots, rounds, names, cold=False):
    shells = [Shell(n, dots) for n in names]
    for s in shells:
        if s.name == "bloodshell-gpu":
            s.start()
            m.stop(s.proc)
    for i in range(0 if cold else -1, rounds):  # the first warm round fills everybody's caches and is not counted
        k = i % len(shells)
        for s in shells[k:] + shells[:k]:
            if cold:
                sp.run(["sync"], check=True)
                with open("/proc/sys/vm/drop_caches", "w") as f:
                    f.write("3\n")
                time.sleep(0.5)
            r = m.startup(s.cmd, s.env, ["600", "3"], WALL)
            if i >= 0:
                emit("cold" if cold else "startup", name=s.name, run=i, **r)
            time.sleep(0.5)


def bounds(a, b):
    """The rectangle where two captures differ."""
    from PIL import Image, ImageChops
    x, y = (Image.open(io.BytesIO(v)).convert("RGB") for v in (a, b))
    return ImageChops.difference(x, y).getbbox()


def steady_point(a, b):
    """A pixel in the middle of something flat in both captures that is not the same in one and the other."""
    from PIL import Image
    x, y = (Image.open(io.BytesIO(v)).convert("RGB") for v in (a, b))
    left, top, right, bottom = bounds(a, b)
    best = (0, None)
    for v in range(top + 3, bottom - 3):
        for u in range(left + 3, right - 3):
            p, q = x.getpixel((u, v)), y.getpixel((u, v))
            apart = sum(abs(i - j) for i, j in zip(p, q))
            if apart > best[0] and all(i.getpixel((u + du, v + dv)) == c for i, c in ((x, p), (y, q)) for du in (-2, 0, 2) for dv in (-2, 0, 2)):
                best = (apart, (int(u / SCALE), int(v / SCALE)))
    return best[1]


def seen_at(point, do, limit=3000):
    """Milliseconds from `do` until that point of the screen changes, or None."""
    now = grab(f"{point[0]},{point[1]} 1x1").split(b"\n", 3)[3][:3].hex()
    w = sp.Popen([m.PIXELWAIT, str(point[0]), str(point[1]), now, str(limit), "different"], stdout=sp.PIPE, text=True)
    if w.stdout.readline().strip() != "ready":
        w.wait()
        return None
    t0 = time.monotonic_ns()
    do()
    seen = w.stdout.readline().strip()
    w.wait()
    return (int(seen) - t0) / 1e6 if seen.isdigit() else None


class Pointer:
    def __init__(self):
        self.p = sp.Popen([os.path.join(m.ROOT, "build/bench/input")], stdin=sp.PIPE, stdout=sp.PIPE, text=True)
        self.do(f"size {W} {H}")

    def do(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()
        self.p.stdout.readline()


def chips(dots):
    """Where each button is, according to the bloodshell tree. In Quickshell they fall in the same place."""
    path = os.environ["BENCH_CHIPS"]
    if os.path.exists(path):
        return json.load(open(path))
    s = Shell("bloodshell", dots)
    s.start()
    text = sp.run([BS, "inspect"], capture_output=True, text=True).stdout
    m.stop(s.proc)
    out = {}
    for l in text[text.index("bar@"):].splitlines():
        g = re.match(r"\s+Kind\.\w+ (-?\d+),(-?\d+) (\d+)x(\d+) key=(\w+)", l)
        if g and g[5] in SHORTCUTS and g[5] not in out:
            out[g[5]] = [int(g[1]) + int(g[3]) // 2, 15]
    json.dump(out, open(path, "w"))
    return out


def opening(shell, mouse, menu, chip, point):
    """From the click (or the shortcut) to the first pixel that differs on screen."""
    if chip:
        mouse.do(f"move {chip[0]} {chip[1]}")
        time.sleep(0.15)
        return seen_at(point, lambda: mouse.do("click"))
    return seen_at(point, lambda: sp.Popen(shell.call("shell", "togglePopup", menu), stdout=sp.DEVNULL, stderr=sp.DEVNULL))


def menus(shell, mouse, where, times=1):
    out, away = [], f"move {W // 2} {H - 20}"
    for menu in SHORTCUTS:
        mouse.do(away)
        shell.close()
        clean = grab(f"0,30 {W}x{H - 30}")
        first = time.monotonic_ns()
        shell.ipc("shell", "togglePopup", menu)
        time.sleep(0.8)
        box = bounds(clean, grab(f"0,30 {W}x{H - 30}"))
        shell.close()
        if not box:
            out.append({"menu": menu, "how": "shortcut", "ms": None})
            continue
        point = (int((box[0] + box[2]) / 2 / SCALE), int(box[1] / SCALE) + 30 + 40)
        for how in ("click", "shortcut"):
            chip = where.get(menu) if how == "click" else None
            if how == "click" and not chip:
                continue
            for _ in range(times):
                ms = opening(shell, mouse, menu, chip, point)
                out.append({"menu": menu, "how": how, "ms": ms})
                time.sleep(0.45)
                mouse.do(away)
                shell.close()
    return out


def notify(i):
    sp.run(["notify-send", "-a", "Mail", f"Message {i}", f"Summary number {i} with the open items of the week and the delivery dates."], check=True)


def every(period, seconds, do):
    """Calls `do(i)` every `period` seconds."""
    start, i = time.monotonic(), 0
    while time.monotonic() - start < seconds:
        do(i)
        i += 1
        time.sleep(max(0, start + i * period - time.monotonic()))


def acting(shell, seconds, period, do, area=screen):
    """Measures while something is done over and over, and checks that the screen changed in between."""
    seen = [area()]

    def look():
        for part in (0.4, 0.13, 0.17):  # not at even times: the pointer could be where nothing reacts
            time.sleep(seconds * part)
            seen.append(area())

    eye = threading.Thread(target=look)
    eye.start()
    row = window(shell, seconds, lambda: every(period, seconds, do))
    eye.join()
    return {**row, "changed": any(s != seen[0] for s in seen)}


def reaction(shell):
    """From Hyprland reporting another workspace to the bar showing it."""
    hypr("workspace 3")
    time.sleep(0.6)
    a = bar()
    hypr("workspace 4")
    time.sleep(0.6)
    b = bar()
    point, out = steady_point(a, b), []
    for i in range(20):
        time.sleep(0.4 + i * 0.0037)  # so it does not always fall at the same moment of the frame
        out.append(seen_at(point, lambda: hypr(f"workspace {3 + i % 2}")))
    return out


def life(dots, name, idle, busy):
    where = chips(dots)
    for i in range(150):
        sp.run(["cliphist", "store"], input=f"Copied line number {i}, with enough text to fill the row".encode(), check=True)
    s = Shell(name, dots)
    s.start()
    a = bar()
    emit("idle", **window(s, idle), **m.shape(m.tree(s.proc.pid)))
    for hz in (10, 60):
        with Changes(hz) as c:
            n = c.n
            row = window(s, busy)
            row["changes_s"] = (c.n - n) / busy
        hypr("workspace 3"); time.sleep(0.4); x = bar()
        hypr("workspace 4"); time.sleep(0.4); y = bar()
        row["changed"] = x != y
        emit(f"hz{hz}", **row)
    emit("reaction", times=reaction(s))
    hypr("workspace 2")
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Playing')")
    time.sleep(1.5)
    row = window(s, busy)
    row["changed"] = a != bar()
    emit("music", **row)
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Paused')")
    time.sleep(1)
    mouse = Pointer()
    away = f"move {W // 2} {H - 20}"

    # The pointer goes back and forth along the bar, at 60 positions per second.
    def sweep(i):
        at = i * 12 % (2 * W)
        mouse.do(f"move {min(at, 2 * W - 1 - at)} 15")

    emit("hover", **acting(s, busy, 1 / 60, sweep, bar))
    mouse.do(away)

    def volume(i):
        sp.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{30 + i % 40}%"])
        sp.run(s.call("shell", "showVolumeOsd"), stdout=sp.DEVNULL, stderr=sp.DEVNULL)

    emit("volume", **acting(s, busy, 0.2, volume, lambda: grab(f"{W // 2 - 150},{H - 160} 300x80")))
    sp.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "45%"])
    time.sleep(2)

    s.close()
    clean = screen()
    s.ipc("shell", "togglePopup", "calculator")
    time.sleep(1)
    # With the pointer: in Sway, Quickshell cannot take the keyboard from a menu (it needs a protocol of Hyprland).
    if box := bounds(clean, screen()):
        left, top, right, bottom = (v / SCALE for v in box)
        row_h = (bottom - top - 140) / 5
        keys = [(0, 1), (3, 1), (1, 1), (3, 3), (0, 3), (1, 4), (3, 2), (2, 2)]  # 7 * 8 + 1 0 - 6

        def press(i):
            col, line = (0, 0) if i % 9 == 8 else keys[i % 9]  # and C, to start again
            mouse.do(f"move {left + (right - left) * (col + 0.5) / 4:.0f} {bottom - row_h * (4.5 - line) - 6:.0f}")
            mouse.do("click")

        emit("calculator", **acting(s, busy, 0.1, press))
    # Twice: Quickshell stops drawing in Sway if a menu grows while it appears for the first time.
    s.close()
    s.ipc("shell", "togglePopup", "clipboard")
    time.sleep(1)
    s.close()
    clean = screen()
    s.ipc("shell", "togglePopup", "clipboard")
    time.sleep(1)
    if box := bounds(clean, screen()):
        mouse.do(f"move {(box[0] + box[2]) / 2 / SCALE} {(box[1] + box[3]) / 2 / SCALE}")
        emit("scroll", **acting(s, busy, 0.05, lambda i: mouse.do("wheel -1" if i // 60 % 2 else "wheel 1")))
    s.close()

    # Marking a region of the whole screen: the largest surface there is, and all of it moves.
    s.ipc("shell", "toggleScreenshotMenu")
    time.sleep(1.5)
    mouse.do("key r")
    mouse.do("move 200 200")
    mouse.do("down")

    def drag(i):
        at = i * 9 % 1200
        mouse.do(f"move {250 + min(at, 1200 - at)} {250 + min(at, 1200 - at) // 2}")

    emit("region", **acting(s, busy, 1 / 60, drag))
    s.close()
    mouse.do("up")
    mouse.do(away)
    # Before the notifications: afterwards the bell's counter shifts the pills around.
    emit("menus", opens=menus(s, mouse, where), **m.memory(m.tree(s.proc.pid)))
    corner = f"{W - 420},30 420x400"
    before, seen = grab(corner), []

    def twenty():
        for i in range(20):
            notify(i + 1)
            time.sleep(0.1)
        time.sleep(0.4)
        seen.append(grab(corner))

    row = window(s, 10, twenty)
    row["changed"] = seen[0] != before
    emit("notifications", **row)
    s.alive()
    m.stop(s.proc)


def monitors(dots, name, idle, busy):
    # From the fake Hyprland, that copies where the monitors really are.
    second = next(o for o in json.loads(sp.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, check=True).stdout) if o["x"] > 0)
    other = lambda: grab(f"{second['x']},{second['y']} {second['width']}x30")
    empty = other()
    s = Shell(name, dots)
    s.start()
    if other() == empty:
        sys.exit(f"{name} did not draw on the second monitor")
    emit("two-idle", **window(s, idle))
    with Changes(10):
        emit("two-hz10", **window(s, busy))
    s.alive()
    m.stop(s.proc)


def reload(dots, name, rounds):
    """Changes the background in a copy of the config, as when editing it, and waits for it on the bar."""
    copy = f"{RUN}/dots"
    for d in ("quickshell", "bloodshell"):
        shutil.copytree(f"{dots}/{d}", f"{copy}/{d}", symlinks=True)
    s = Shell(name, copy)
    path = f"{s.conf}/theme.lua" if s.ours else f"{s.conf}/config/Theme.qml"
    s.start()
    colors = ["1d2021", "301d2b"]
    for i in range(rounds):
        old, new = colors[i % 2], colors[1 - i % 2]
        text = open(path).read().replace(old, new)
        w = sp.Popen([m.PIXELWAIT, "600", "3", new, "10000"], stdout=sp.PIPE, text=True)
        if w.stdout.readline().strip() != "ready":
            sys.exit("the bar does not have the color it should")
        t0 = time.monotonic_ns()
        with open(path, "w") as f:
            f.write(text)
        seen = w.stdout.readline().strip()
        w.wait()
        if not seen.isdigit():
            sys.exit(f"{name} did not reload")
        emit("reload", run=i, ms=(int(seen) - t0) / 1e6)
        time.sleep(3)
    s.alive()
    m.stop(s.proc)


def damage(text):
    """Commits with drawing and declared pixels, reading what WAYLAND_DEBUG prints."""
    size, held, dirty, commits, pixels = {}, {}, {}, 0, 0
    for l in text.splitlines():
        if g := re.search(r"new id wl_buffer[@#](\d+), (.*)\)", l):
            n = [int(v) for v in re.findall(r"-?\d+", g[2])]
            # wl_shm_pool has the offset first; linux-dmabuf starts with the size.
            size[g[1]] = (n[1], n[2]) if "create_buffer" in l else (n[0], n[1])
        elif g := re.search(r"wl_surface[@#](\d+)\.(attach|damage_buffer|damage|commit)\((.*)\)", l):
            s, what, args = g[1], g[2], g[3]
            if what == "attach":
                b = re.search(r"wl_buffer[@#](\d+)", args)
                held[s] = size.get(b[1]) if b else None
            elif what == "commit":
                if s in dirty and held.get(s):
                    commits += 1
                    pixels += min(dirty[s], held[s][0] * held[s][1])
                dirty.pop(s, None)
            elif held.get(s):
                x, y, w, h = map(int, re.findall(r"-?\d+", args))
                bw, bh = held[s]
                k = SCALE if what == "damage" else 1
                if w < bw * 2:
                    x, y, w, h = int(x * k), int(y * k), int(w * k), int(h * k)
                w, h = min(x + w, bw) - max(x, 0), min(y + h, bh) - max(y, 0)
                dirty[s] = dirty.get(s, 0) + max(w, 0) * max(h, 0)
    return commits, pixels


def pixels(dots, name, seconds):
    log = os.environ["BENCH_LOG"] = f"{RUN}/wayland.log"
    os.environ["WAYLAND_DEBUG"] = "client"
    s = Shell(name, dots)
    s.proc = m.start(s.cmd, s.env)
    del os.environ["WAYLAND_DEBUG"]
    time.sleep(6)

    def part(scenario):
        start = os.path.getsize(log)
        time.sleep(seconds)
        all_ = open(log, errors="replace").read()
        c0, p0 = damage(all_[:start])
        c, p = damage(all_)
        emit("pixels-" + scenario, commits_s=(c - c0) / seconds, pixels_s=(p - p0) / seconds)

    part("idle")
    with Changes(10):
        part("hz10")
    hypr("workspace 2")
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Playing')")
    time.sleep(1)
    part("music")
    s.alive()
    m.stop(s.proc)


def fds(pid):
    return len(os.listdir(f"/proc/{pid}/fd"))


def long(dots, name, minutes):
    s = Shell(name, dots)
    if name == "bloodshell-gpu":
        # Of its own, so that what it shares with another bloodshell is not split between the two.
        s.cmd[0] = shutil.copy(BS, f"{RUN}/bloodshell")
    s.start()
    pid = m.tree(s.proc.pid)[0]
    end, n = time.monotonic() + minutes * 60, 0
    emit("long", minute=0, fds=fds(pid), **m.memory(m.tree(pid)))
    minute = 1
    t0 = time.monotonic()
    while time.monotonic() < end:
        n += 1
        with Changes(10):
            time.sleep(3)
        fake(f"player.put(MP + '.Player', 'PlaybackStatus', '{'Playing' if n % 2 else 'Paused'}')")
        for i in range(3):
            notify(n * 3 + i)
        for menu in SHORTCUTS:
            s.ipc("shell", "togglePopup", menu)
            time.sleep(0.4)
            s.ipc("shell", "closePopups")
            time.sleep(0.2)
        s.alive()
        if time.monotonic() - t0 >= minute * 60:
            emit("long", minute=minute, rounds=n, fds=fds(pid), **m.memory(m.tree(pid)))
            minute += 1
    m.stop(s.proc)


if __name__ == "__main__":
    kind, dots, *rest = sys.argv[1:]
    if kind in ("startup", "cold"):
        startup(dots, int(rest[0]), rest[1:], kind == "cold")
    elif kind == "life":
        life(dots, rest[0], float(rest[1]), float(rest[2]))
    elif kind == "monitors":
        monitors(dots, rest[0], float(rest[1]), float(rest[2]))
    elif kind == "reload":
        reload(dots, rest[0], int(rest[1]))
    elif kind == "pixels":
        pixels(dots, rest[0], float(rest[1]))
    else:
        long(dots, rest[0], float(rest[1]))
