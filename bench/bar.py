"""Compare two bloodshell builds on the everyday bar. Run bench/lib/build.sh first.

BENCH_GPU=1 bench/lib/session.sh 1.25 bench/world/run.sh python3 bench/bar.py DOTFILES BEFORE AFTER
"""
import argparse, hashlib, os, subprocess, sys, time

if not (os.environ.get("BENCH_COMP_PID") and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") == "fake"):
    sys.exit("run inside bench/lib/session.sh and bench/world/run.sh")
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import full as f
import measure as m


def counters():
    text = subprocess.check_output([f.BS, "stats"], text=True)
    line = next(row for row in text.splitlines() if row.startswith("bar@"))
    return dict(zip(("frames", "pixels", "layouts", "unchanged"), map(int, line.split()[1:5])))


def run(args, mouse, name, build, binary, index):
    f.BS = os.path.abspath(binary)
    shell = f.Shell(name, args.dots)
    if args.core is not None:
        shell.cmd = ["taskset", "-c", str(args.core), *shell.cmd]
    seconds = args.seconds

    def changing(changes):
        count = changes.n
        row = f.window(shell, seconds)
        return dict(row, changes_s=(changes.n - count) / seconds)

    def sample(scenario, measure):
        start = counters()
        row = measure()
        row.update({k: v - start[k] for k, v in counters().items()})
        if scenario != "idle" and (not row["frames"] or not row["pixels"] or not row.get("changed", True)):
            sys.exit(f"{name} {build}: no visible activity during {scenario}")
        f.emit(scenario, name=name, build=build, run=index, seconds=seconds, driver=driver, **row)

    def sweep(i):
        at = i * 12 % (2 * f.W)
        mouse.do(f"move {min(at, 2 * f.W - 1 - at)} 15")

    f.hypr("workspace 2")
    try:
        shell.start()
        stats = subprocess.check_output([f.BS, "stats"], text=True)
        driver = next(line for line in stats.splitlines() if line.startswith("drawing:")).split(", images")[0]
        if name == "bloodshell-gpu" and any(sw in driver.lower() for sw in ("llvmpipe", "softpipe", "swrast", "swiftshader")):
            sys.exit(driver)
        sample("idle", lambda: f.window(shell, seconds))
        sample("hover", lambda: f.acting(shell, seconds, 1 / 60, sweep, f.bar))
        mouse.do(f"move {f.W // 2} {f.H - 20}")
        time.sleep(0.5)
        f.fake("player.put(MP + '.Player', 'PlaybackStatus', 'Playing')")
        time.sleep(1.5)
        sample("music", lambda: f.window(shell, seconds))
        f.fake("player.put(MP + '.Player', 'PlaybackStatus', 'Paused')")
        time.sleep(1)
        for hz in (10, 60):
            with f.Changes(hz) as changes:
                sample(f"hz{hz}", lambda: changing(changes))
    finally:
        if hasattr(shell, "proc"):
            m.stop(shell.proc)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dots")
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--seconds", type=float, default=4)
    parser.add_argument("--core", type=int, help="pin the shell and its children to this CPU")
    args = parser.parse_args()
    if args.seconds < 2 or args.rounds < 1:
        parser.error("use at least two seconds and one round")
    builds = [("before", args.before), ("after", args.after)]
    digests = {}
    for label, binary in builds:
        with open(binary, "rb") as src:
            digests[label] = hashlib.file_digest(src, "sha256").hexdigest()
    f.emit("bar", binaries=digests, scale=f.SCALE, mode=[f.MODE_W, f.MODE_H], rounds=args.rounds,
           compositor=os.environ.get("BENCH_COMPOSITOR", "sway"), core=args.core)
    mouse = f.Pointer()
    try:
        for i in range(args.rounds):
            for name in ("bloodshell-gpu", "bloodshell"):
                for label, binary in (builds[::-1] if i % 2 else builds):
                    run(args, mouse, name, label, binary, i)
    finally:
        mouse.p.stdin.close()
        mouse.p.wait()


if __name__ == "__main__":
    main()
