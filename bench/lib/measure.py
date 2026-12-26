#!/usr/bin/env python3
"""What bench/lib/full.py measures of a process and its children: CPU, memory, wakeups and the time until it shows."""
import os, signal, subprocess, sys, time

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


def shape(pids):
    """How many threads there are, and how many libraries they loaded."""
    threads, libs = 0, set()
    for p in pids:
        try:
            threads += len(os.listdir(f"/proc/{p}/task"))
            libs |= {l.split(maxsplit=5)[5].strip() for l in open(f"/proc/{p}/maps") if ".so" in l}
        except OSError:
            pass
    return {"threads": threads, "libraries": len(libs)}


def start(cmd, env={}):
    log = open(os.environ.get("BENCH_LOG", "/dev/null"), "a")
    return subprocess.Popen(cmd, env={**os.environ, **env}, stdout=log, stderr=log, start_new_session=True)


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


def startup(cmd, env, pixel, color):
    w = subprocess.Popen([PIXELWAIT, *pixel, color, "30000", "different"], stdout=subprocess.PIPE, text=True)
    first = w.stdout.readline().strip()
    if first != "ready":
        sys.exit(f"the control pixel is not usable: {first}")
    t0 = time.monotonic_ns()
    proc = start(cmd, env)
    seen = w.stdout.readline().strip()
    w.wait()
    stop(proc)
    if not seen.isdigit():
        sys.exit("the bar never appeared")
    return {"ms": (int(seen) - t0) / 1e6}
