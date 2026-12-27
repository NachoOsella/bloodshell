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


def direct_bar(stats):
    return any(line.startswith("direct: bar@") for line in stats.splitlines())


def startup(args, build, binary, index):
    f.BS = os.path.abspath(binary)
    shell = f.Shell("bloodshell-default", args.dots)
    f.emit("startup", name=shell.name, build=build, run=index, **m.startup(shell.cmd, shell.env, ["600", "3"], f.WALL))
    time.sleep(0.5)


def instructions(shell, seconds):
    """Count user instructions in the shell, including its rendering threads."""
    stat = subprocess.run(["perf", "stat", "--no-big-num", "-x,", "-p", str(shell.proc.pid),
                           "-e", "instructions:u", "--", "sleep", str(seconds)],
                          stderr=subprocess.PIPE, text=True)
    # Hybrid CPUs report a row per PMU. Only the one running the pinned process counts.
    counts = [int(line.split(",")[0]) for line in stat.stderr.splitlines()
              if "instructions" in line and line.split(",")[0].isdigit()]
    if stat.returncode or not sum(counts):
        sys.exit(f"perf could not count instructions: {stat.stderr}")
    return {"instructions": sum(counts)}


def run(args, mouse, name, build, binary, index):
    f.BS = os.path.abspath(binary)
    shell = f.Shell(name, args.dots)
    if args.core is not None:
        shell.cmd = ["taskset", "-c", str(args.core), *shell.cmd]
    seconds = args.seconds

    def changing(changes):
        count = changes.n
        row = instructions(shell, seconds) if args.workspace_perf else f.window(shell, seconds)
        return dict(row, changes_s=(changes.n - count) / seconds)

    def sample(scenario, measure):
        start = counters()
        row = measure()
        row.update({k: v - start[k] for k, v in counters().items()})
        if scenario != "idle" and (not row["frames"] or not row["pixels"] or not row.get("changed", True)):
            sys.exit(f"{name} {build}: no visible activity during {scenario}")
        if args.gpu_only or args.defaults:
            row["direct"] = direct_bar(stats)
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
        if not args.workspace_perf:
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
        if args.workspace_perf and index == 0:
            f.emit("reaction", name=name, build=build, run=index, driver=driver, ms=f.reaction(shell))
        if name == "bloodshell-gpu":
            end = subprocess.check_output([f.BS, "stats"], text=True)
            if "drawing: GPU" not in end or direct_bar(end) != direct_bar(stats):
                sys.exit(f"{build} changed drawing paths during the run")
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
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--gpu-only", action="store_true", help="measure the bar and compositor together under --gpu")
    mode.add_argument("--defaults", action="store_true",
                      help="run each build without drawing options, and also measure startup")
    parser.add_argument("--reference", help="include an older binary in the --gpu-only rotation")
    mode.add_argument("--workspace-perf", action="store_true",
                        help="only measure GPU workspace instruction counts and first visible change (needs perf)")
    args = parser.parse_args()
    if args.seconds < 2 or args.rounds < 1:
        parser.error("use at least two seconds and one round")
    builds = [("before", args.before), ("after", args.after)]
    if args.reference:
        if not args.gpu_only:
            parser.error("--reference requires --gpu-only")
        builds.insert(0, ("reference", args.reference))
    digests = {}
    for label, binary in builds:
        with open(binary, "rb") as src:
            digests[label] = hashlib.file_digest(src, "sha256").hexdigest()
    suite = "workspaces" if args.workspace_perf else "gpu-bar" if args.gpu_only else "defaults" if args.defaults else "bar"
    f.emit(suite, binaries=digests, scale=f.SCALE, mode=[f.MODE_W, f.MODE_H], rounds=args.rounds,
           compositor=os.environ.get("BENCH_COMPOSITOR", "sway"), core=args.core)
    names = {"bar": ["bloodshell-gpu", "bloodshell"], "defaults": ["bloodshell-default"]}.get(suite, ["bloodshell-gpu"])
    if args.defaults:
        for i in range(-1, 10):  # the first round fills the caches and is not reported
            for label, binary in builds[i % 2:] + builds[:i % 2]:
                startup(args, label, binary, i)
    mouse = f.Pointer()
    try:
        for i in range(args.rounds):
            for name in names:
                start = i % len(builds)
                for label, binary in builds[start:] + builds[:start]:
                    run(args, mouse, name, label, binary, i)
    finally:
        mouse.p.stdin.close()
        mouse.p.wait()


if __name__ == "__main__":
    main()
