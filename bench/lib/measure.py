#!/usr/bin/env python3
"""Measures a program inside a test session. bench/run calls it; it writes one JSON line per measurement."""
import argparse, json, os, signal, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PIXELWAIT = os.path.join(ROOT, "build/bench/pixelwait")


def tree(pid):
    """The process and all its descendants."""
    kids = {}
    for p in filter(str.isdigit, os.listdir("/proc")):
        try:
            stat = open(f"/proc/{p}/stat").read()
            kids.setdefault(int(stat[stat.rindex(")") + 2:].split()[1]), []).append(int(p))
        except OSError:
            pass
    out, queue = [], [pid]
    while queue:
        p = queue.pop()
        out.append(p)
        queue += kids.get(p, [])
    return out


def cpu_ns(pids):
    # CPU clock of the whole process: exact to the nanosecond, and it counts threads that already ended.
    total = 0
    for p in pids:
        try:
            total += time.clock_gettime_ns((~p << 3) | 2)
        except OSError:
            pass
    return total


def reaped_ns(pids):
    """CPU of the children that already ended (cutime and cstime, in ticks of 10 ms)."""
    total = 0
    for p in pids:
        try:
            stat = open(f"/proc/{p}/stat").read()
            f = stat[stat.rindex(")") + 2:].split()
            total += (int(f[13]) + int(f[14])) * 10**9 // os.sysconf("SC_CLK_TCK")
        except OSError:
            pass
    return total


def memory(pids):
    out = {"pss_kb": 0, "private_kb": 0}
    gpu = {}
    for p in pids:
        try:
            for line in open(f"/proc/{p}/smaps_rollup"):
                k, _, v = line.partition(":")
                if k == "Pss":
                    out["pss_kb"] += int(v.split()[0])
                elif k in ("Private_Clean", "Private_Dirty"):
                    out["private_kb"] += int(v.split()[0])
        except OSError:
            pass
        # GPU memory: the kernel reports it per client, and a client can have several descriptors.
        try:
            for fd in os.listdir(f"/proc/{p}/fdinfo"):
                info = dict(l.split(":", 1) for l in open(f"/proc/{p}/fdinfo/{fd}") if l.startswith("drm-") and ":" in l)
                if "drm-client-id" in info:
                    gpu[info["drm-client-id"]] = sum(int(v.split()[0]) for k, v in info.items() if k.startswith("drm-resident-"))
        except (OSError, ValueError):
            pass
    if gpu:
        out["gpu_kb"] = sum(gpu.values())
    return out


def wakeups(pids):
    n = 0
    for p in pids:
        try:
            for t in os.listdir(f"/proc/{p}/task"):
                for line in open(f"/proc/{p}/task/{t}/status"):
                    if line.startswith("voluntary_ctxt"):
                        n += int(line.split()[1])
        except OSError:
            pass
    return n


def start(cmd, hz):
    env = dict(os.environ, BENCH_HZ=str(hz))
    log = open(os.environ.get("BENCH_LOG", "/dev/null"), "a")
    return subprocess.Popen(cmd, env=env, stdout=log, stderr=log, start_new_session=True)


def stop(proc):
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(5)
    except (ProcessLookupError, subprocess.TimeoutExpired):
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()


def shot():
    return subprocess.run(["grim", "-g", os.environ.get("BENCH_STRIP", "0,0 1500x30"), "-t", "ppm", "-"], capture_output=True, check=True).stdout


def startup(cmd, pixel, color, other=False):
    w = subprocess.Popen([PIXELWAIT, *pixel, color, "10000", *(["different"] if other else [])], stdout=subprocess.PIPE, text=True)
    first = w.stdout.readline().strip()
    if first != "ready":
        sys.exit(f"the control pixel is not usable: {first}")
    t0 = time.monotonic_ns()
    proc = start(cmd, 0)
    seen = w.stdout.readline().strip()
    w.wait()
    stop(proc)
    if not seen.isdigit():
        sys.exit("the bar never appeared")
    return {"ms": (int(seen) - t0) / 1e6}


def steady(cmd, hz, seconds, settle):
    proc = start(cmd, hz)
    time.sleep(settle)
    if proc.poll() is not None:
        sys.exit("the program closed by itself")
    before = shot()
    pids, comp = tree(proc.pid), [int(os.environ["BENCH_COMP_PID"])]
    c0, s0, w0, t0 = cpu_ns(pids), cpu_ns(comp), wakeups(pids), time.monotonic_ns()
    time.sleep(seconds)
    dt = time.monotonic_ns() - t0
    c1, s1, w1 = cpu_ns(pids), cpu_ns(comp), wakeups(pids)
    out = {"cpu_pct": 100 * (c1 - c0) / dt, "compositor_pct": 100 * (s1 - s0) / dt, "wakeups_s": (w1 - w0) * 1e9 / dt}
    out.update(memory(tree(proc.pid)))
    # With changes running, the screen must be different; at rest, it must be the same.
    out["changed"] = shot() != before
    if out["changed"] != (hz > 0):
        sys.exit(f"screenshot control: expected changed={hz > 0} and got {out['changed']}")
    stop(proc)
    return out


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("scenario", choices=["startup", "steady"])
    a.add_argument("name")
    a.add_argument("--hz", type=int, default=0)
    a.add_argument("--seconds", type=float, default=10)
    a.add_argument("--settle", type=float, default=2)
    a.add_argument("--pixel", default="600,3")
    a.add_argument("--color", default="1d2021")
    a.add_argument("cmd", nargs="+")
    o = a.parse_args()
    r = startup(o.cmd, o.pixel.split(","), o.color) if o.scenario == "startup" else steady(o.cmd, o.hz, o.seconds, o.settle)
    print(json.dumps({"name": o.name, "scenario": o.scenario, "hz": o.hz, **r}), flush=True)
