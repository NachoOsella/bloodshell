#!/usr/bin/env python3
"""Mide un programa dentro de una sesión de prueba. Lo llama bench/run; escribe una línea JSON por medición."""
import argparse, json, os, signal, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PIXELWAIT = os.path.join(ROOT, "build/bench/pixelwait")


def tree(pid):
    """El proceso y todos sus descendientes."""
    kids = {}
    for p in filter(str.isdigit, os.listdir("/proc")):
        try:
            stat = open(f"/proc/{p}/stat").read()
            kids.setdefault(int(stat[stat.rindex(")") + 2:].split()[1]), []).append(int(p))
        except OSError:
            pass
    out, todo = [], [pid]
    while todo:
        p = todo.pop()
        out.append(p)
        todo += kids.get(p, [])
    return out


def cpu_ns(pids):
    # Reloj de CPU del proceso entero: exacto al nanosegundo y cuenta hilos ya terminados.
    total = 0
    for p in pids:
        try:
            total += time.clock_gettime_ns((~p << 3) | 2)
        except OSError:
            pass
    return total


def reaped_ns(pids):
    """CPU de los hijos que ya terminaron (cutime y cstime, en tics de 10 ms)."""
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
        # Memoria de GPU: el kernel la informa por cliente, y un cliente puede tener varios descriptores.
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
    w = subprocess.Popen([PIXELWAIT, *pixel, color, "10000", *(["distinto"] if other else [])], stdout=subprocess.PIPE, text=True)
    first = w.stdout.readline().strip()
    if first != "listo":
        sys.exit(f"el píxel de control no sirve: {first}")
    t0 = time.monotonic_ns()
    proc = start(cmd, 0)
    seen = w.stdout.readline().strip()
    w.wait()
    stop(proc)
    if not seen.isdigit():
        sys.exit("la barra nunca apareció")
    return {"ms": (int(seen) - t0) / 1e6}


def steady(cmd, hz, seconds, settle):
    proc = start(cmd, hz)
    time.sleep(settle)
    if proc.poll() is not None:
        sys.exit("el programa se cerró solo")
    before = shot()
    pids, comp = tree(proc.pid), [int(os.environ["BENCH_COMP_PID"])]
    c0, s0, w0, t0 = cpu_ns(pids), cpu_ns(comp), wakeups(pids), time.monotonic_ns()
    time.sleep(seconds)
    dt = time.monotonic_ns() - t0
    c1, s1, w1 = cpu_ns(pids), cpu_ns(comp), wakeups(pids)
    out = {"cpu_pct": 100 * (c1 - c0) / dt, "compositor_pct": 100 * (s1 - s0) / dt, "wakeups_s": (w1 - w0) * 1e9 / dt}
    out.update(memory(tree(proc.pid)))
    # Con cambios activos la pantalla tiene que ser otra; en reposo, la misma.
    out["changed"] = shot() != before
    if out["changed"] != (hz > 0):
        sys.exit(f"control de capturas: se esperaba cambio={hz > 0} y dio {out['changed']}")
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
