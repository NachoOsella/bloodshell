#!/usr/bin/env python3
"""How long bloodshell takes to do one thing and end, without a compositor or a screen. The configs are in bench/micro.

  bench/micro.py                       build/bloodshell, 20 rounds
  bench/micro.py BEFORE AFTER          two builds, taking turns
  bench/micro.py --only large_tree     one config; it can be repeated
  bench/micro.py --rounds 50 --json

Each config is run in two ways:

  check    bloodshell check: starts, reads the Lua API and the config, builds the tree and measures it
  paint    bloodshell shot to a file: the same, and also draws it with the CPU and writes the PNG

Every process starts from nothing, so all of them have the time of `startup_check` inside: it is the floor of the other
ones. With `perf`, it also counts the instructions of the program, that hardly change from run to run.
On a processor with two kinds of cores it only uses the fast ones; --core picks one.
"""
import argparse, math, os, shutil, statistics, subprocess, sys, tempfile, time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import tables as t

FOLDER = os.path.join(t.ROOT, "bench/micro")
CONFIGS = ["startup_check", "large_tree", "text_heavy", "effects_heavy"]
WAYS = ["check", "paint"]
SIZE = "1920x1080"


def command(binary, config, way, picture):
    folder = os.path.join(FOLDER, config)
    if way == "check":
        return [binary, "check", folder]
    return [binary, "shot", "--size", SIZE, folder, picture]


def timed(cmd):
    """Milliseconds until it ends, and of CPU in all its threads."""
    nothing = [(os.POSIX_SPAWN_OPEN, fd, os.devnull, os.O_RDWR, 0) for fd in (0, 1, 2)]
    t0 = time.perf_counter_ns()
    pid = os.posix_spawn(cmd[0], cmd, os.environ, file_actions=nothing)
    _, status, used = os.wait4(pid, 0)
    ms = (time.perf_counter_ns() - t0) / 1e6
    if status:
        sys.exit(f"{' '.join(cmd)} ended with {os.waitstatus_to_exitcode(status)}")
    return ms, (used.ru_utime + used.ru_stime) * 1000


def counted(cmd, times=3):
    """Instructions and cycles of the program, without the kernel, or None if perf cannot count here."""
    if not shutil.which("perf"):
        return None
    with tempfile.NamedTemporaryFile("r") as f:
        ran = subprocess.run(["perf", "stat", "--no-big-num", "-x,", "-r", str(times), "-o", f.name, "-e", "instructions:u,cycles:u", "--", *cmd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [line.split(",") for line in f.read().splitlines()]
    out = {"instructions": 0, "cycles": 0}
    # With two kinds of cores there is a row for each: they are added, and the one that did not run says <not counted>.
    for row in rows:
        for name in out:
            if len(row) > 2 and name in row[2]:
                try:
                    out[name] += round(float(row[0]))
                except ValueError:
                    pass
    return out if ran.returncode == 0 and out["instructions"] else None


def summary(samples):
    walls, cpu = sorted(s[0] for s in samples), [s[1] for s in samples]
    at = lambda q: walls[max(math.ceil(q * len(walls)) - 1, 0)]
    return {"median_ms": statistics.median(walls), "p95_ms": at(0.95), "min_ms": walls[0], "max_ms": walls[-1], "p25_ms": at(0.25), "p75_ms": at(0.75), "cpu_ms": statistics.median(cpu)}


def cores(asked=None):
    """Where to run: the core that was asked for, or the fast ones if there are two kinds."""
    if asked is not None:
        return {asked}
    allowed = os.sched_getaffinity(0)
    try:
        text = open("/sys/devices/cpu_core/cpus").read().strip()
    except OSError:
        return allowed
    fast = set()
    for part in text.split(","):
        first, _, last = part.partition("-")
        fast |= set(range(int(first), int(last or first) + 1))
    return fast & allowed or allowed


def measure_all(paths, rounds=20, only=None, core=None):
    """One result for each binary. They take turns, and nobody always goes first."""
    paths = [os.path.abspath(p) for p in paths]
    cases = [(c, way) for c in CONFIGS if not only or c in only for way in WAYS]
    for path in paths:
        for config in dict.fromkeys(c for c, _ in cases):
            ran = subprocess.run(command(path, config, "check", None), capture_output=True, text=True)
            if ran.returncode:
                sys.exit(f"{path} check bench/micro/{config} ended with {ran.returncode}: {(ran.stdout + ran.stderr).strip()}")
    before = os.sched_getaffinity(0)
    try:
        os.sched_setaffinity(0, cores(core))
        with tempfile.TemporaryDirectory() as folder:
            picture = os.path.join(folder, "out.png")
            samples = [{case: [] for case in cases} for _ in paths]
            for i in range(-1, rounds):  # the first one fills the caches and is not counted
                order = list(range(len(paths)))
                for case in cases:
                    for k in order[i % len(order):] + order[:i % len(order)]:
                        sample = timed(command(paths[k], *case, picture))
                        if i >= 0:
                            samples[k][case].append(sample)
            out = []
            for path, mine in zip(paths, samples):
                results = {f"{c}/{way}": {**summary(s), "perf": counted(command(path, c, way, picture))} for (c, way), s in mine.items()}
                out.append({"path": path, "sha256": t.digest(path), "rounds": rounds, "size": SIZE, "cores": sorted(os.sched_getaffinity(0)), "cases": results})
            return out
    except OSError as e:
        sys.exit(f"could not measure: {e}")
    finally:
        os.sched_setaffinity(0, before)


def rows(r):
    out = {}
    for name, c in r["cases"].items():
        out.update({f"{name} median": (c["median_ms"], "ms"), f"{name} p95": (c["p95_ms"], "ms"), f"{name} min": (c["min_ms"], "ms")})
        if c["perf"]:
            out[f"{name} instructions"] = (c["perf"]["instructions"] / 1e6, "Mi")
    return out


def compare(before, after):
    """With a mark on what cannot be told apart: the middle half of the runs of one falls on that of the other."""
    out = t.compare(rows(before), rows(after))
    for name, r in out.items():
        case, _, what = name.rpartition(" ")
        a, b = before["cases"].get(case), after["cases"].get(case)
        if a and b and what != "instructions":
            r["noise"] = a["p25_ms"] <= b["p75_ms"] and b["p25_ms"] <= a["p75_ms"]
    return out


def show(results):
    if len(results) == 2:
        return t.comparison(compare(*results), "case")
    cases = results[0]["cases"]
    perf = any(c["perf"] for c in cases.values())
    head = ["case", "median ms", "p95", "min", "max", "CPU ms", *(["Minstructions", "Mcycles"] if perf else [])]
    lines = []
    for name, c in cases.items():
        line = [name, *(f"{c[k]:.2f}" for k in ("median_ms", "p95_ms", "min_ms", "max_ms", "cpu_ms"))]
        if perf:
            line += [f"{c['perf'][k] / 1e6:.2f}" if c["perf"] else "-" for k in ("instructions", "cycles")]
        lines.append(line)
    return t.table(head, lines)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("binaries", nargs="*", metavar="BINARY", help="one, or BEFORE and AFTER (build/bloodshell)")
    p.add_argument("--rounds", type=int, default=20)
    p.add_argument("--only", action="append", choices=CONFIGS)
    p.add_argument("--core", type=int, help="run everything on this core")
    p.add_argument("--json", action="store_true")
    o = p.parse_args()
    if o.rounds < 1:
        p.error("at least one round")
    if o.core is not None and o.core not in os.sched_getaffinity(0):
        p.error(f"there is no core {o.core} to use")
    builds = t.binaries(p, o.binaries)
    results = measure_all([path for _, path in builds], o.rounds, o.only, o.core)
    if o.json:
        out = {label: r for (label, _), r in zip(builds, results)}
        if len(results) == 2:
            out["comparison"] = compare(*results)
        return t.write_json(out)
    for label, path in builds:
        print(f"{label}: {path}")
    print(f"{o.rounds} rounds, {SIZE}" + ("" if any(c["perf"] for r in results for c in r["cases"].values()) else ", without perf: no instructions") + "\n")
    print(show(results))
    if len(results) == 2:
        print("\n~ less than what it changes from run to run")


if __name__ == "__main__":
    main()
