#!/usr/bin/env python3
"""What bench/lib/full.py measures of a process and its children: CPU, graphics card, memory, wakeups and the time until it shows."""
import os, signal, subprocess, sys, threading, time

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


def fdinfo(pid):
    """What the kernel publishes of each descriptor of the card that the process has open."""
    try:
        fds = os.listdir(f"/proc/{pid}/fdinfo")
    except OSError:
        return
    for fd in fds:
        try:
            info = dict(l.strip().split(":", 1) for l in open(f"/proc/{pid}/fdinfo/{fd}") if l.startswith("drm-") and ":" in l)
        except OSError:  # it was closed in the meantime
            continue
        if "drm-client-id" in info:
            yield info


def clients(pids):
    """The clients of the card, once each: a client can have several descriptors, also in several processes."""
    return {(i.get("drm-pdev", "").strip(), i["drm-client-id"].strip()): i for p in pids for i in fdinfo(p)}


def mem_kb(raw):
    parts = raw.split()
    n = int(parts[0])
    unit = parts[1] if len(parts) > 1 else ""
    if unit == "MiB":
        return n * 1024
    if unit == "GiB":
        return n * 1024 * 1024
    if unit == "B":
        return n // 1024
    return n


def engines(info, prefix):
    """The values of `drm-PREFIX-ENGINE`, by engine."""
    return {k[len(prefix) + 5:]: int(v.split()[0]) for k, v in info.items() if k.startswith(f"drm-{prefix}-") and not k.startswith("drm-engine-capacity-")}


# A client of our own for each card, that never draws. It tells whether this kernel publishes the time and, with xe,
# it is the clock everything else is divided by.
PROBES = [os.open(f"/dev/dri/{n}", os.O_RDWR) for n in sorted(os.listdir("/dev/dri") if os.path.isdir("/dev/dri") else []) if n.startswith("render") and os.access(f"/dev/dri/{n}", os.R_OK | os.W_OK)]


def published():
    return any(engines(i, "engine") or engines(i, "cycles") for i in fdinfo(os.getpid()))


class Card:
    """How long these processes keep each engine of the card busy, from here until `use`.

    With i915 the kernel gives nanoseconds (drm-engine-*); with xe, cycles and how many there were (drm-cycles-* and
    drm-total-cycles-*). With Vulkan, Quickshell has a client for each window, and a notification is born and dies in
    between: that is why it also looks every quarter of a second. What a client used after the last look is lost."""

    def __init__(self, pids):
        self.pids, self.known, self.over = pids, published(), threading.Event()
        self.first = self.last = {}
        self.ns, self.clock = time.monotonic_ns(), self.clocks()
        self.look()
        self.first = dict(self.last)
        self.eye = threading.Thread(target=self.watch, daemon=True)
        self.eye.start()

    def clocks(self):
        return {i.get("drm-pdev", "").strip(): engines(i, "total-cycles") for i in fdinfo(os.getpid())}

    def look(self):
        self.now = {k: engines(i, "cycles") or engines(i, "engine") for k, i in clients(self.pids).items()}
        self.known = self.known and all(self.now.values())
        self.last = {**self.last, **self.now}

    def watch(self):
        while not self.over.wait(0.25):
            self.look()

    def use(self, pids):
        """Percentage of the time, by engine, or None if the kernel does not say. `closed`: how many clients closed."""
        self.over.set()
        self.eye.join()
        self.pids = pids
        self.look()
        ns, clock = time.monotonic_ns() - self.ns, self.clocks()
        if not self.known:
            return None
        out = {"closed": len(self.last) - len(self.now)}
        for key, busy in self.last.items():
            for engine, v in busy.items():
                there_were = clock.get(key[0], {}).get(engine, 0) - self.clock.get(key[0], {}).get(engine, 0) or ns
                out[engine] = out.get(engine, 0) + 100 * (v - self.first.get(key, {}).get(engine, 0)) / there_were
        return out


def memory(pids):
    out = {"pss_kb": 0, "private_kb": 0}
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
    if published():
        out["gpu_kb"] = sum(mem_kb(v) for i in clients(pids).values() for k, v in i.items() if k.startswith("drm-resident-"))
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
