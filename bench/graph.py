"""Compare --gpu builds on a scrolling graph in an isolated compositor.

BENCH_GPU=1 bench/lib/session.sh 1.25 python3 bench/graph.py build/before build/bloodshell
"""
import json, os, subprocess, sys, time
from lib import measure as m


def stats(binary):
    out = subprocess.check_output([binary, "stats"], text=True)
    driver = next(line for line in out.splitlines() if line.startswith("drawing:"))
    if "drawing: GPU," not in driver:
        sys.exit(driver)
    row = next(line for line in out.splitlines() if line.startswith("chart@"))
    return int(row.split()[1]), driver


def run(binary):
    proc = m.start([binary, "run", "--gpu", os.path.join(m.ROOT, "bench/graph")])
    try:
        time.sleep(1)
        first, _ = stats(binary)
        pids = [proc.pid]
        card = m.Card(pids)
        start = m.cpu_ns(pids)
        time.sleep(4)
        cpu_ms = (m.cpu_ns(pids) - start) / 1e6
        gpu = card.use(pids)
        last, driver = stats(binary)
        frames = last - first
        if frames <= 0:
            sys.exit("the graph did not move")
        print(json.dumps(dict(binary=binary, frames=frames, cpu_ms_per_frame=cpu_ms / frames,
                              card=gpu, driver=driver, **m.memory(pids))), flush=True)
    finally:
        m.stop(proc)


if __name__ == "__main__":
    if "BENCH_COMP_PID" not in os.environ:
        sys.exit("run inside bench/lib/session.sh")
    builds = sys.argv[1:] or [os.path.join(m.ROOT, "build/bloodshell")]
    for i in range(5):
        for build in builds[i % len(builds):] + builds[:i % len(builds)]:
            run(build)
