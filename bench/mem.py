#!/usr/bin/env python3
"""What bloodshell takes of memory, and what for: the desktop of bench/config at rest, with menus, and at rest again.

  bench/mem.py                       build/bloodshell, drawing as it picks by itself
  bench/mem.py BEFORE AFTER          two builds, one after the other
  bench/mem.py --cpu --gpu           each way of drawing
  bench/mem.py --rounds 3 --json     the median of three lives

Each life has its own compositor (bench/lib/session.sh) and the fake computer of bench/world, so the menus always show
the same. Without `python3-dbus` and `python3-gi`, or with --no-world, they show the real one. The compositor is Sway,
or Hyprland if Sway is missing, or what BENCH_COMPOSITOR says. Hyprland opens an empty window while it lasts.

  idle    after the engine gives back what it does not use (2 s after the last large thing)
  peak    of six menus opened one after the other, the one with the largest PSS
  after   with the menus closed, and at rest again

PSS shares each page among the programs that have it, so it depends on what else is open; `private` does not. The
memory of the card is what the driver says of its clients, and a buffer that is also mapped counts in both places.
Of what has no name, only the .bss of the program is told apart: that of the libraries is in `anonymous`.
"""
import argparse, json, os, re, shutil, statistics, subprocess, sys, time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import tables as t

MENUS = ["control", "notifications", "network", "sound", "system", "calendar"]
PHASES = ["idle", "peak", "after"]
CONFIG = os.path.join(t.ROOT, "bench/config/bloodshell/.config/bloodshell")
FLAGS = {"default": [], "cpu": ["--cpu"], "gpu": ["--gpu"]}
CATEGORIES = ["binary code", "binary rodata", "binary data", "heap", "stack", "anonymous", "fonts", "graphics drivers", "shared buffers", "other libraries", "other files"]
DRIVERS = re.compile(r"/(libvulkan|libEGL|libGL|libgallium|libLLVM|libgbm|libdrm|libnvidia|libSPIRV|libglapi|dri_|[\w-]+_dri\.so|gbm/)|/dri/|/dev/nvidia|mesa|shader_cache")
FONTS = re.compile(r"fontconfig/|/fonts?/|\.(ttf|otf|ttc|otc|pfb|pcf(\.gz)?|woff2?)$")
FIELDS = {"Pss": "pss_kb", "Rss": "rss_kb", "Private_Clean": "private_kb", "Private_Dirty": "private_kb", "Swap": "swap_kb"}


# What follows runs inside the session.

def category(name, perms, binary):
    if name == binary:
        return "binary code" if "x" in perms else "binary data" if "w" in perms else "binary rodata"
    if name == "[heap]" or name.startswith("[stack"):
        return name.strip("[]").split(":")[0]
    if not name or name.startswith("[anon"):
        return "anonymous"
    # The buffers of the windows are a memfd, that udmabuf lends to the card.
    if name.startswith(("/memfd:", "/dmabuf", "anon_inode:dmabuf", "/dev/udmabuf", "/dev/shm/", "/SYSV")):
        return "shared buffers"
    if DRIVERS.search(name):
        return "graphics drivers"
    if FONTS.search(name) and not re.search(r"\.so(\.|$)", name):
        return "fonts"
    return "other libraries" if re.search(r"\.so(\.|$)", name) else "other files"


def smaps(pid, binary):
    """The memory of each category, from the detail of each mapping."""
    out = {c: {"pss_kb": 0, "rss_kb": 0, "private_kb": 0, "swap_kb": 0} for c in CATEGORIES}
    where, end, last = None, None, None
    with open(f"/proc/{pid}/smaps") as f:
        for line in f:
            head = re.match(r"([0-9a-f]+)-([0-9a-f]+) (\S+) \S+ \S+ \d+\s*(.*)", line)
            if head:
                name = head[4].removesuffix(" (deleted)")
                kind = category(name, head[3], binary)
                # The .bss has no name, but it goes right after the data of the program.
                if not name and last == "binary data" and head[1] == end:
                    kind = last
                where, end, last = out[kind], head[2], kind
                continue
            key, _, value = line.partition(":")
            if key in FIELDS:
                where[FIELDS[key]] += int(value.split()[0])
    return out


def add(total, one):
    for key, value in one.items():
        if isinstance(value, dict):
            add(total.setdefault(key, {}), value)
        else:
            total[key] = total.get(key, 0) + value


def kilobytes(text):
    """The kernel writes bytes, KiB or MiB, whichever is exact."""
    number, _, unit = text.strip().partition(" ")
    return int(number) * {"": 1, "KiB": 1024, "MiB": 1024 ** 2, "GiB": 1024 ** 3}[unit] // 1024


def card(measure, pids):
    """What the card keeps for these processes, in memory of its own (vram) and of the computer (gtt)."""
    out = {"gtt_kb": 0, "vram_kb": 0, "clients": 0}
    for info in measure.clients(pids).values():
        out["clients"] += 1
        for key, value in info.items():
            if key.startswith("drm-resident-"):
                # i915 calls `local` what the others call `vram`.
                out["vram_kb" if key[13:].startswith(("vram", "local")) else "gtt_kb"] += kilobytes(value)
    return out


def stats(binary):
    text = subprocess.run([binary, "stats"], capture_output=True, text=True, check=True).stdout
    inside = lambda what: next((int(m[1]) for m in [re.search(what + r" (\d+) KB", text)] if m), None)
    drawing = re.search(r"^drawing: (.*?)(?:, images (\d+) KB)?$", text, re.M)
    windows = [line for line in text.split("\n\n")[0].splitlines()[1:] if not line.startswith("direct:")]
    return {"lua_kb": inside("Lua"), "glyphs_kb": inside("glyphs and lines"), "images_kb": inside(r"PSS.*, images"), "gpu_images_kb": int(drawing[2] or 0) if drawing else 0,
            "windows_kb": sum(int(w.split()[-1]) for w in windows), "windows": [w.split()[0] for w in windows], "drawing": drawing[1] if drawing else "?"}


def snapshot(measure, proc, binary):
    """First the memory and then `stats`: the program that asks also shares pages with the one that is measured."""
    pids, out = measure.tree(proc.pid), {"categories": {}, "rollup": {}}
    for pid in pids:
        try:
            add(out["categories"], smaps(pid, binary))
            with open(f"/proc/{pid}/smaps_rollup") as f:
                lines = [line.split() for line in list(f)[1:]]
            add(out["rollup"], {k[0][:-1].lower() + "_kb": int(k[1]) for k in lines if k[0] in ("Rss:", "Pss:", "Private_Dirty:", "Private_Clean:", "Swap:")})
        except OSError:  # a child that ended in the meantime
            if pid == proc.pid:
                sys.exit(f"{binary} closed by itself")
    out["card"], out["processes"] = card(measure, pids), len(pids)
    out["stats"] = stats(binary)
    return out


def inside(binary, mode, rest, world):
    import measure
    binary = os.path.realpath(binary)
    call = lambda *args: subprocess.run([binary, "ipc", "call", "shell", *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    proc = measure.start([binary, "run", *FLAGS[mode], CONFIG])
    try:
        until = time.monotonic() + 10
        while not call("closePopups"):
            if proc.poll() is not None or time.monotonic() > until:
                sys.exit(f"{binary} run {' '.join(FLAGS[mode])} does not answer")
            time.sleep(0.05)
        time.sleep(rest)
        out = {"idle": snapshot(measure, proc, binary)}
        if mode == "gpu" and not out["idle"]["stats"]["drawing"].startswith("GPU"):
            sys.exit(f"{binary} --gpu could not use the card")
        for menu in MENUS:
            if not call("togglePopup", menu):
                sys.exit(f"{binary} did not open the menu {menu}")
            time.sleep(0.6)
            now = {**snapshot(measure, proc, binary), "menu": menu}
            if not any(w.startswith("menu@") for w in now["stats"]["windows"]):
                sys.exit(f"{binary}: the menu {menu} is not open")
            if "peak" not in out or now["rollup"]["pss_kb"] > out["peak"]["rollup"]["pss_kb"]:
                out["peak"] = now
        call("closePopups")
        time.sleep(rest)
        out["after"] = snapshot(measure, proc, binary)
        if any(w.startswith("menu@") for w in out["after"]["stats"]["windows"]):
            sys.exit(f"{binary}: the menus did not close")
        # The most it ever had, also between two looks.
        with open(f"/proc/{proc.pid}/status") as f:
            out["rss_highest_kb"] = next(int(line.split()[1]) for line in f if line.startswith("VmHWM"))
    finally:
        measure.stop(proc)
    print("RESULT " + json.dumps({"mode": mode, "world": world, **out}), flush=True)


# And this, outside.

def compositor():
    asked = os.environ.get("BENCH_COMPOSITOR")
    if asked:
        return asked
    if shutil.which(os.environ.get("SWAY_BIN", "sway")):
        return "sway"
    if shutil.which("Hyprland"):
        return "hyprland"
    sys.exit("neither Sway nor Hyprland is installed: one of them is needed to measure memory")


def has_world():
    return subprocess.run(["/usr/bin/python3", "-c", "import dbus, gi"], stderr=subprocess.DEVNULL).returncode == 0


def session(args, env):
    return ["timeout", "-k", "5", "120", os.path.join(t.ROOT, "bench/lib/session.sh"), os.environ.get("BENCH_SCALE", "1.25"), *args], {**os.environ, **env}


def life(binary, mode, rest, world, env):
    script = [sys.executable, os.path.abspath(__file__), "--inside", mode, "--rest", str(rest), binary, *([] if world else ["--no-world"])]
    cmd, env = session([*([os.path.join(t.ROOT, "bench/world/run.sh")] if world else []), *script], env)
    ran = subprocess.run(cmd, env=env, capture_output=True, text=True)
    found = [line[7:] for line in ran.stdout.splitlines() if line.startswith("RESULT ")]
    if ran.returncode or not found:
        # The services of the fake computer also write here.
        why = [line for line in ran.stderr.splitlines() if "dbus-daemon" not in line and "mod.rt" not in line]
        sys.exit(f"could not measure {binary} ({mode}), exited with {ran.returncode}:\n" + "\n".join(why[-8:]))
    return json.loads(found[0])


def middle(lives):
    """The median of each number. What is not a number is the one of the first life."""
    first = lives[0]
    if isinstance(first, dict):
        return {k: middle([life[k] for life in lives if k in life]) for k in first}
    if isinstance(first, (int, float)) and not isinstance(first, bool):
        return round(statistics.median(lives))
    return first


def measure_all(paths, modes=("default",), rounds=1, rest=3.5, world=True):
    """One result for each binary. One life at a time: two at once would share pages, and each would seem smaller."""
    world = world and has_world()
    env, outside = {"BENCH_COMPOSITOR": compositor()}, None
    lives = [{mode: [] for mode in modes} for _ in paths]
    try:
        if env["BENCH_COMPOSITOR"] == "hyprland" and len(paths) * len(modes) * rounds > 1 and "BENCH_HOST" not in os.environ:
            # As in bench/run: the window of each Hyprland opens inside this other one, and not in the open session.
            cmd, all_ = session(["sh", "-c", 'echo "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"; read -r _'], env)
            cmd[3] = "7200"
            outside = subprocess.Popen(cmd, env=all_, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            env["BENCH_HOST"] = outside.stdout.readline().strip()
            if not env["BENCH_HOST"]:
                sys.exit("could not start Hyprland")
        for i in range(rounds):
            for mode in modes:
                order = list(range(len(paths)))
                for k in order[i % len(order):] + order[:i % len(order)]:
                    print(f"{paths[k]}, {mode}, round {i + 1} of {rounds}", file=sys.stderr, flush=True)
                    lives[k][mode].append(life(os.path.abspath(paths[k]), mode, rest, world, env))
    finally:
        if outside:
            outside.communicate()  # closes its input, and with that it ends
    return [{"path": os.path.abspath(p), "sha256": t.digest(p), "rounds": rounds, "rest_s": rest, "compositor": env["BENCH_COMPOSITOR"], "world": world,
             "modes": {mode: middle(all_) for mode, all_ in mine.items()}} for p, mine in zip(paths, lives)]


def phase_rows(phase):
    """The numbers of one phase. Empty categories stay, so that two builds have the same rows."""
    r, s, c = phase["rollup"], phase["stats"], phase["card"]
    out = {"PSS": r["pss_kb"], "private dirty": r["private_dirty_kb"], "private clean": r["private_clean_kb"], "RSS": r["rss_kb"], "swap": r.get("swap_kb", 0)}
    out.update({f"PSS {name}": phase["categories"][name]["pss_kb"] for name in CATEGORIES})
    out.update({"card gtt": c["gtt_kb"], "card vram": c["vram_kb"], "Lua": s["lua_kb"], "glyphs and lines": s["glyphs_kb"], "images": s["images_kb"], "GPU images": s["gpu_images_kb"], "window buffers": s["windows_kb"]})
    return out


def rows(r):
    """Everything in KB, by mode if there are several and by phase."""
    out = {}
    for mode, m in r["modes"].items():
        before = f"{mode} " if len(r["modes"]) > 1 else ""
        for phase in PHASES:
            out.update({f"{before}{phase} {name}": (v, "KB") for name, v in phase_rows(m[phase]).items()})
        out[f"{before}highest RSS"] = (m["rss_highest_kb"], "KB")
    return out


def compare(before, after):
    """Without the rows that are zero in both."""
    return {k: v for k, v in t.compare(rows(before), rows(after)).items() if v["before"] or v["after"]}


def show(results):
    if len(results) == 2:
        drew = "".join(f"\n{mode}, {label}: {r['modes'][mode]['peak']['stats']['drawing']}" for mode in results[0]["modes"] for label, r in zip(("before", "after"), results))
        return t.comparison(compare(*results)) + "\n" + drew
    out = []
    for mode, m in results[0]["modes"].items():
        columns = [phase_rows(m[p]) for p in PHASES]
        lines = [[name, *(t.number(c[name], "") for c in columns)] for name in columns[0] if any(c[name] for c in columns)]
        out.append(f"{mode}: {m['peak']['stats']['drawing']}. The peak was with {m['peak']['menu']}, and the highest RSS {m['rss_highest_kb']:,} KB\n\n" + t.table(["KB", *PHASES], lines))
    return "\n\n".join(out)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("binaries", nargs="*", metavar="BINARY", help="one, or BEFORE and AFTER (build/bloodshell)")
    p.add_argument("--cpu", action="store_true", help="draw with the CPU")
    p.add_argument("--gpu", action="store_true", help="draw with the graphics card")
    p.add_argument("--rounds", type=int, default=1)
    p.add_argument("--rest", type=float, default=3.5, metavar="SECONDS", help="how long to wait before `idle` and `after` (3.5)")
    p.add_argument("--no-world", action="store_true", help="without the fake computer")
    p.add_argument("--json", action="store_true")
    p.add_argument("--inside", choices=list(FLAGS), help=argparse.SUPPRESS)
    o = p.parse_args()
    if o.inside:
        return inside(o.binaries[0], o.inside, o.rest, not o.no_world)
    if o.rounds < 1 or o.rest < 2.5:
        p.error("at least one round, and 2.5 seconds of rest")
    builds = t.binaries(p, o.binaries)
    modes = [m for m in ("cpu", "gpu") if getattr(o, m)] or ["default"]
    results = measure_all([path for _, path in builds], modes, o.rounds, o.rest, not o.no_world)
    if o.json:
        out = {label: r for (label, _), r in zip(builds, results)}
        if len(results) == 2:
            out["comparison"] = compare(*results)
        return t.write_json(out)
    for label, path in builds:
        print(f"{label}: {path}")
    r = results[0]
    print(f"{r['compositor']}, {'fake' if r['world'] else 'real'} computer, {r['rounds']} rounds\n\n" + show(results))


if __name__ == "__main__":
    main()
