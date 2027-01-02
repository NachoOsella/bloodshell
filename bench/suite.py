#!/usr/bin/env python3
"""Permanent, reproducible benchmark suite for Bloodshell.

Measures CPU (nanosecond clock), RAM (RSS/PSS/Private/Swap/VmHWM/THP/faults),
GPU (VRAM/GTT/system/stolen/busy%), startup & first-frame, input latency,
FPS/frametimes/frame pacing, wakeups/threads/syscalls/fds/power, and leak slopes.

Examples:
  bench/suite.py --tier micro --rounds 15 --out artifacts/bench-micro
  bench/suite.py --tier idle --binary v0.1.5=/tmp/bs-hist/bins/bloodshell-v0.1.5 \\
                 --binary v0.2.1=build/bloodshell --rounds 3 --out artifacts/bench-idle
  bench/suite.py --tier full --backend vulkan --rounds 3 --out artifacts/bench-full
  bench/suite.py --scenario periodic_2s --backend vulkan,opengl,cpu --rounds 3
  bench/suite.py --config ~/.config/bloodshell --scenario idle_windows --rounds 3
"""
import argparse, json, math, os, re, shutil, signal, statistics, struct, subprocess, sys, tempfile, threading, time, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "bench"))
import probes
import regress

PIXELWAIT = os.path.join(ROOT, "build/bench/pixelwait")
INPUT_BIN = os.path.join(ROOT, "build/bench/input")
SESSION_SH = os.path.join(ROOT, "bench/lib/session.sh")
WORLD_SH = os.path.join(ROOT, "bench/world/run.sh")
SCENARIOS_DIR = os.path.join(ROOT, "bench/scenarios")
MICRO_DIR = os.path.join(ROOT, "bench/micro")
WALL_COLOR = "504945"


def make_test_wallpaper(path, w=1920, h=1200):
    """Generate a deterministic 1920x1200 RGB PNG without external dependencies."""
    if os.path.exists(path):
        return path
    raw = bytearray()
    for y in range(h):
        raw.append(0)  # filter None
        r_base = (y * 180) // h
        row = bytearray(w * 3)
        for x in range(w):
            i = x * 3
            row[i] = (r_base + (x >> 4)) & 255
            row[i + 1] = ((x * 200) // w) & 255
            row[i + 2] = (60 + ((x ^ y) & 63)) & 255
        raw.extend(row)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 1)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)
    return path


def detect_compositor():
    asked = os.environ.get("BENCH_COMPOSITOR")
    if asked:
        return asked
    if shutil.which("sway"):
        return "sway"
    if shutil.which("Hyprland"):
        return "hyprland"
    return None


def backend_args_and_env(backend):
    if backend == "cpu":
        return ["--cpu"], {}
    if backend == "opengl":
        # Hide Vulkan ICDs so bare-metal Vulkan falls back cleanly to OpenGL ES 3.
        return ["--gpu"], {"VK_ICD_FILENAMES": "/nonexistent", "VK_DRIVER_FILES": "/nonexistent"}
    if backend == "vulkan":
        return [], {}
    if backend == "gpu":
        return ["--gpu"], {}
    return [], {}


def start_proc(cmd, env=None, stderr_path=None):
    merged = {**os.environ, **(env or {})}
    if stderr_path:
        errf = open(stderr_path, "wb")
        proc = subprocess.Popen(cmd, env=merged, stdout=subprocess.DEVNULL, stderr=errf, start_new_session=True)
        proc._errf = errf
        return proc
    return subprocess.Popen(cmd, env=merged, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def stop_proc(proc):
    if proc is None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=5)
    except (ProcessLookupError, subprocess.TimeoutExpired):
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            proc.wait(timeout=2)
        except Exception:
            pass
    if hasattr(proc, "_errf"):
        try:
            proc._errf.close()
        except Exception:
            pass


def wait_ipc(binary, timeout_s=10.0):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        r = subprocess.run([binary, "stats"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if r.returncode == 0:
            return True
        time.sleep(0.02)
    return False


def fast_cores():
    allowed = os.sched_getaffinity(0)
    try:
        text = open("/sys/devices/cpu_core/cpus").read().strip()
        out = set()
        for part in text.split(","):
            lo, _, hi = part.partition("-")
            out |= set(range(int(lo), int(hi or lo) + 1))
        return (out & allowed) or allowed
    except OSError:
        return allowed


# ---------------------------------------------------------------------------
# Micro (compositor-free) benchmarks — fast, deterministic, CI-friendly
# ---------------------------------------------------------------------------

def run_micro_one(binary, config_dir, mode, png_path):
    cmd = [binary, "check", config_dir] if mode == "check" else [binary, "shot", "--size", "1920x1080", config_dir, png_path]
    nothing = [(os.POSIX_SPAWN_OPEN, fd, os.devnull, os.O_RDWR, 0) for fd in (0, 1, 2)]
    t0 = time.perf_counter_ns()
    pid = os.posix_spawn(cmd[0], cmd, os.environ, file_actions=nothing)
    _, status, ru = os.wait4(pid, 0)
    wall_ms = (time.perf_counter_ns() - t0) / 1e6
    if status != 0:
        raise RuntimeError(f"{cmd} exited with {os.waitstatus_to_exitcode(status)}")
    return {
        "wall_ms": wall_ms,
        "cpu_ms": (ru.ru_utime + ru.ru_stime) * 1000.0,
        "maxrss_kb": float(ru.ru_maxrss),
        "minflt": float(ru.ru_minflt),
    }


def bench_micro(binaries, rounds, warmup, extra_configs=None):
    cases = []
    for name in ("startup_check", "large_tree", "text_heavy", "effects_heavy"):
        d = os.path.join(MICRO_DIR, name)
        if os.path.isdir(d):
            cases.append((f"micro/{name}/check", d, "check"))
            cases.append((f"micro/{name}/paint", d, "paint"))
    for label, d in (extra_configs or []):
        if os.path.isdir(d):
            if all(subprocess.run([b, "check", d], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0 for b in binaries.values()):
                cases.append((f"micro/{label}/check", d, "check"))
            else:
                print(f"[suite] skipping micro/{label}/check (incompatible with one or more compared binaries)", file=sys.stderr)
    labels = list(binaries.keys())
    before_aff = os.sched_getaffinity(0)
    records = []
    try:
        os.sched_setaffinity(0, fast_cores())
        with tempfile.TemporaryDirectory() as tmp:
            png = os.path.join(tmp, "out.png")
            for r in range(-warmup, rounds):
                order = labels[r % len(labels):] + labels[:r % len(labels)]
                for cname, cdir, mode in cases:
                    for lbl in order:
                        m = run_micro_one(binaries[lbl], cdir, mode, png)
                        if r >= 0:
                            records.append({
                                "scenario": cname, "label": lbl, "backend": "cpu", "round": r,
                                "metrics": {
                                    "wall_ms": (m["wall_ms"], "ms"),
                                    "cpu_ms": (m["cpu_ms"], "ms"),
                                    "maxrss_kb": (m["maxrss_kb"], "KB"),
                                    "minflt": (m["minflt"], ""),
                                },
                            })
    finally:
        os.sched_setaffinity(0, before_aff)
    return records


# ---------------------------------------------------------------------------
# Inside-compositor runner (invoked inside bench/lib/session.sh)
# ---------------------------------------------------------------------------

def measure_idle_windows(binary, config_dir, backend, windows_s, settle_s=4.5, env_extra=None):
    """Run one life and measure continuous 15/30/60s idle windows without restarting."""
    b_args, b_env = backend_args_and_env(backend)
    env = {**b_env, **(env_extra or {})}
    proc = start_proc([binary, "run", *b_args, config_dir], env=env)
    results = {}
    try:
        if not wait_ipc(binary, 12.0):
            raise RuntimeError(f"{binary} did not become ready on {config_dir}")
        time.sleep(settle_s)
        comp_pid = int(os.environ.get("BENCH_COMP_PID", "0"))
        pids0 = probes.tree(proc.pid)
        cpu0 = probes.cpu_ns(pids0)
        st0 = probes.stat_fields(pids0)
        cs0 = probes.context_switches(pids0)
        io0 = probes.io_and_sched(pids0)
        comp0 = probes.cpu_ns([comp_pid]) if comp_pid else 0
        pw0 = probes.power_probe()
        gpu_sampler = probes.GpuSampler(pids0, interval_s=0.1)
        stats0 = probes.bloodshell_stats(binary)
        t0 = time.monotonic_ns()
        max_w = max(windows_s)
        sorted_w = sorted(windows_s)
        per_sec_cpu = []
        last_sec_t = t0
        last_sec_cpu = cpu0
        next_idx = 0
        while next_idx < len(sorted_w):
            time.sleep(1.0)
            now_t = time.monotonic_ns()
            pids = probes.tree(proc.pid)
            cur_cpu = probes.cpu_ns(pids)
            sec_dt = max(now_t - last_sec_t, 1)
            per_sec_cpu.append(100.0 * (cur_cpu - last_sec_cpu) / sec_dt)
            last_sec_t, last_sec_cpu = now_t, cur_cpu
            elapsed = (now_t - t0) / 1e9
            if proc.poll() is not None:
                raise RuntimeError(f"{binary} exited prematurely during idle")
            while next_idx < len(sorted_w) and elapsed >= sorted_w[next_idx] - 0.05:
                w = sorted_w[next_idx]
                st1 = probes.stat_fields(pids)
                cs1 = probes.context_switches(pids)
                io1 = probes.io_and_sched(pids)
                mem = probes.memory_snapshot(pids)
                gmem = probes.gpu_memory(pids)
                fds = probes.fd_summary(pids)
                comp1 = probes.cpu_ns([comp_pid]) if comp_pid else 0
                pw1 = probes.power_probe()
                stats1 = probes.bloodshell_stats(binary)
                dt = max(now_t - t0, 1)
                dt_s = dt / 1e9
                total_cpu = (cur_cpu - cpu0) + max(0, st1["reaped_ns"] - st0["reaped_ns"])
                results[f"{w}s"] = {
                    "cpu_pct": (100.0 * total_cpu / dt, "%"),
                    "cpu_ms": (total_cpu / 1e6, "ms"),
                    "cpu_1s_p95_pct": (regress.quantile(per_sec_cpu, 0.95), "%"),
                    "compositor_cpu_pct": (100.0 * max(0, comp1 - comp0) / dt, "%"),
                    "wakeups_vol_s": ((cs1["voluntary"] - cs0["voluntary"]) / dt_s, "/s"),
                    "wakeups_invol_s": ((cs1["nonvoluntary"] - cs0["nonvoluntary"]) / dt_s, "/s"),
                    "minflt_s": (((st1["minflt"] + st1["cminflt"]) - (st0["minflt"] + st0["cminflt"])) / dt_s, "/s"),
                    "majflt": (float((st1["majflt"] + st1["cmajflt"]) - (st0["majflt"] + st0["cmajflt"])), ""),
                    "syscr_s": ((io1["syscr"] - io0["syscr"]) / dt_s, "/s"),
                    "syscw_s": ((io1["syscw"] - io0["syscw"]) / dt_s, "/s"),
                    "pss_kb": (float(mem["pss_kb"]), "KB"),
                    "rss_kb": (float(mem["rss_kb"]), "KB"),
                    "private_dirty_kb": (float(mem["private_dirty_kb"]), "KB"),
                    "private_clean_kb": (float(mem["private_clean_kb"]), "KB"),
                    "vm_hwm_kb": (float(mem["vm_hwm_kb"]), "KB"),
                    "thp_kb": (float(mem["thp_kb"]), "KB"),
                    "gpu_resident_kb": (float(gmem["total_resident_kb"]), "KB"),
                    "gpu_gtt_kb": (float(gmem["gtt_kb"]), "KB"),
                    "gpu_vram_kb": (float(gmem["vram_kb"]), "KB"),
                    "gpu_system_kb": (float(gmem["system_kb"]), "KB"),
                    "threads": (float(mem["threads"]), ""),
                    "fds": (float(fds["total"]), ""),
                    "frames_s": ((stats1.get("total_frames", 0) - stats0.get("total_frames", 0)) / dt_s, "/s"),
                    "layouts_s": ((stats1.get("total_layouts", 0) - stats0.get("total_layouts", 0)) / dt_s, "/s"),
                    "drawing": stats1.get("drawing", "?"),
                    "power": probes.power_delta(pw0, pw1, dt_s),
                }
                next_idx += 1
        gpu_busy = gpu_sampler.finish(probes.tree(proc.pid))
        if gpu_busy.get("available"):
            last_key = f"{sorted_w[-1]}s"
            results[last_key]["gpu_busy_sum_pct"] = (gpu_busy["busy_sum_pct"], "%")
            results[last_key]["gpu_busy_max_pct"] = (gpu_busy["busy_max_pct"], "%")
    finally:
        stop_proc(proc)
    return results


def measure_startup(binary, config_dir, backend, env_extra=None):
    """Measure spawn -> IPC ready and spawn -> first presented pixel."""
    b_args, b_env = backend_args_and_env(backend)
    env = {**b_env, **(env_extra or {})}
    w = subprocess.Popen([PIXELWAIT, "100", "10", WALL_COLOR, "15000", "different"], stdout=subprocess.PIPE, text=True)
    first = w.stdout.readline().strip()
    if first != "ready":
        w.kill()
        raise RuntimeError(f"pixelwait failed: {first}")
    t0 = time.monotonic_ns()
    proc = start_proc([binary, "run", *b_args, config_dir], env=env)
    ipc_ms = None
    def probe_ipc():
        nonlocal ipc_ms
        if wait_ipc(binary, 10.0):
            ipc_ms = (time.monotonic_ns() - t0) / 1e6
    th = threading.Thread(target=probe_ipc, daemon=True)
    th.start()
    seen = w.stdout.readline().strip()
    w.wait()
    th.join(timeout=2.0)
    first_frame_ms = (int(seen) - t0) / 1e6 if seen.isdigit() else None
    stats = probes.bloodshell_stats(binary)
    mem = probes.memory_snapshot(probes.tree(proc.pid))
    stop_proc(proc)
    if first_frame_ms is None:
        raise RuntimeError(f"first frame never appeared for {binary} on {config_dir}")
    out = {
        "first_frame_ms": (first_frame_ms, "ms"),
        "startup_rss_kb": (float(mem["rss_kb"]), "KB"),
        "startup_pss_kb": (float(mem["pss_kb"]), "KB"),
        "drawing": stats.get("drawing", "?"),
    }
    if ipc_ms is not None:
        out["ipc_ready_ms"] = (ipc_ms, "ms")
    return out


def measure_effects_pacing(binary, config_dir, backend, duration_s=8.0, env_extra=None):
    """Run live animation/effects config and capture commit frametimes (FPS, p50/p95/p99), CPU, GPU."""
    b_args, b_env = backend_args_and_env(backend)
    env = {**b_env, **(env_extra or {}), "WAYLAND_DEBUG": "client"}
    proc = subprocess.Popen([binary, "run", *b_args, config_dir], env={**os.environ, **env},
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, start_new_session=True)
    commit_ts = []
    collecting = threading.Event()
    def reader():
        for line in proc.stderr:
            if collecting.is_set() and ".commit(" in line:
                commit_ts.append(time.monotonic_ns())
    th = threading.Thread(target=reader, daemon=True)
    th.start()
    try:
        if not wait_ipc(binary, 10.0):
            raise RuntimeError(f"{binary} not ready for effects")
        time.sleep(1.5)
        pids0 = probes.tree(proc.pid)
        cpu0 = probes.cpu_ns(pids0)
        cs0 = probes.context_switches(pids0)
        st0 = probes.stat_fields(pids0)
        gpu = probes.GpuSampler(pids0, interval_s=0.05)
        stats0 = probes.bloodshell_stats(binary)
        collecting.set()
        t0 = time.monotonic_ns()
        time.sleep(duration_s)
        dt = max(time.monotonic_ns() - t0, 1)
        collecting.clear()
        pids1 = probes.tree(proc.pid)
        cpu1 = probes.cpu_ns(pids1)
        cs1 = probes.context_switches(pids1)
        st1 = probes.stat_fields(pids1)
        mem = probes.memory_snapshot(pids1)
        gmem = probes.gpu_memory(pids1)
        gbusy = gpu.finish(pids1)
        stats1 = probes.bloodshell_stats(binary)
        intervals_ms = [(commit_ts[i] - commit_ts[i - 1]) / 1e6 for i in range(1, len(commit_ts))]
        dt_s = dt / 1e9
        out = {
            "cpu_pct": (100.0 * (cpu1 - cpu0) / dt, "%"),
            "wakeups_vol_s": ((cs1["voluntary"] - cs0["voluntary"]) / dt_s, "/s"),
            "minflt_s": (((st1["minflt"] + st1["cminflt"]) - (st0["minflt"] + st0["cminflt"])) / dt_s, "/s"),
            "pss_kb": (float(mem["pss_kb"]), "KB"),
            "rss_kb": (float(mem["rss_kb"]), "KB"),
            "gpu_resident_kb": (float(gmem["total_resident_kb"]), "KB"),
            "fps": ((stats1.get("total_frames", 0) - stats0.get("total_frames", 0)) / dt_s, "fps"),
            "drawing": stats1.get("drawing", "?"),
        }
        if len(intervals_ms) >= 5:
            out["frametime_p50_ms"] = (regress.quantile(intervals_ms, 0.50), "ms")
            out["frametime_p95_ms"] = (regress.quantile(intervals_ms, 0.95), "ms")
            out["frametime_p99_ms"] = (regress.quantile(intervals_ms, 0.99), "ms")
            out["frametime_jitter_ms"] = (regress.quantile(intervals_ms, 0.95) - regress.quantile(intervals_ms, 0.50), "ms")
        if gbusy.get("available"):
            out["gpu_busy_sum_pct"] = (gbusy["busy_sum_pct"], "%")
        return out
    finally:
        stop_proc(proc)
        th.join(timeout=2.0)


def measure_interactive(binary, config_dir, backend, duration_s=5.0, env_extra=None):
    """Measure intensive pointer sweep, click latency, workspace switching, and config reload."""
    b_args, b_env = backend_args_and_env(backend)
    with tempfile.TemporaryDirectory() as tmp:
        copy_dir = os.path.join(tmp, "cfg")
        shutil.copytree(config_dir, copy_dir)
        env = {**b_env, **(env_extra or {})}
        proc = start_proc([binary, "run", *b_args, copy_dir], env=env)
        mouse = None
        try:
            if not wait_ipc(binary, 10.0):
                raise RuntimeError("interactive config not ready")
            time.sleep(2.5)
            scale = float(os.environ.get("BENCH_SCALE", "1.25"))
            mw, mh = map(int, os.environ.get("BENCH_MODE", "1920x1200").split("x"))
            w, h = round(mw / scale), round(mh / scale)
            mouse = subprocess.Popen([INPUT_BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
            def mdo(cmd):
                mouse.stdin.write(cmd + "\n")
                mouse.stdin.flush()
                mouse.stdout.readline()
            mdo(f"size {w} {h}")

            # 1) Intensive pointer sweep across bar (120 steps/sec target)
            pids0 = probes.tree(proc.pid)
            c0, cs0, st0 = probes.cpu_ns(pids0), probes.context_switches(pids0), probes.stat_fields(pids0)
            gpu = probes.GpuSampler(pids0, interval_s=0.05)
            t0 = time.monotonic_ns()
            end_t = time.monotonic() + duration_s
            step = 0
            while time.monotonic() < end_t:
                x = 20 + (step * 17) % (w - 40)
                mdo(f"move {x} 15")
                step += 1
                time.sleep(0.008)
            dt = max(time.monotonic_ns() - t0, 1)
            pids1 = probes.tree(proc.pid)
            c1, cs1, st1 = probes.cpu_ns(pids1), probes.context_switches(pids1), probes.stat_fields(pids1)
            gbusy = gpu.finish(pids1)
            pointer_cpu_pct = 100.0 * (c1 - c0) / dt
            pointer_wake_s = (cs1["voluntary"] - cs0["voluntary"]) / (dt / 1e9)

            # 2) Input click latency (15 repeated clicks on the target pill at right side of bar)
            tx = w - 48
            mdo(f"move {tx} 15")
            time.sleep(0.2)
            click_lat = []
            for _ in range(15):
                # Read current pixel via pixelwait different against grim? Simpler: click toggles between #b8bb26 and #fb4934
                rgb = subprocess.check_output(["grim", "-g", f"{tx},15 1x1", "-t", "ppm", "-"]).split(b"\n", 3)[3][:3].hex()
                pw = subprocess.Popen([PIXELWAIT, str(tx), "15", rgb, "3000", "different"], stdout=subprocess.PIPE, text=True)
                if pw.stdout.readline().strip() == "ready":
                    tc0 = time.monotonic_ns()
                    mdo("click")
                    seen = pw.stdout.readline().strip()
                    pw.wait()
                    if seen.isdigit():
                        click_lat.append((int(seen) - tc0) / 1e6)
                else:
                    pw.wait()
                time.sleep(0.08)

            # 3) Config hot reload latency (5 edits)
            reload_ms = []
            cfg_file = os.path.join(copy_dir, "init.lua")
            colors = ["1d2021", "301d2b"]
            for i in range(5):
                old_c, new_c = colors[i % 2], colors[1 - i % 2]
                txt = open(cfg_file).read().replace(f"#{old_c}", f"#{new_c}", 1)
                pw = subprocess.Popen([PIXELWAIT, "5", "5", new_c, "5000"], stdout=subprocess.PIPE, text=True)
                if pw.stdout.readline().strip() == "ready":
                    tr0 = time.monotonic_ns()
                    with open(cfg_file, "w") as f:
                        f.write(txt)
                    seen = pw.stdout.readline().strip()
                    pw.wait()
                    if seen.isdigit():
                        reload_ms.append((int(seen) - tr0) / 1e6)
                else:
                    pw.wait()
                time.sleep(0.4)

            mem = probes.memory_snapshot(probes.tree(proc.pid))
            gmem = probes.gpu_memory(probes.tree(proc.pid))
            out = {
                "pointer_cpu_pct": (pointer_cpu_pct, "%"),
                "pointer_wakeups_s": (pointer_wake_s, "/s"),
                "pss_kb": (float(mem["pss_kb"]), "KB"),
                "gpu_resident_kb": (float(gmem["total_resident_kb"]), "KB"),
            }
            if click_lat:
                out["click_latency_p50_ms"] = (regress.quantile(click_lat, 0.50), "ms")
                out["click_latency_p95_ms"] = (regress.quantile(click_lat, 0.95), "ms")
            if reload_ms:
                out["reload_p50_ms"] = (regress.quantile(reload_ms, 0.50), "ms")
                out["reload_p95_ms"] = (regress.quantile(reload_ms, 0.95), "ms")
            if gbusy.get("available"):
                out["pointer_gpu_busy_pct"] = (gbusy["busy_sum_pct"], "%")
            return out
        finally:
            if mouse:
                try:
                    mouse.stdin.close()
                    mouse.wait(timeout=2)
                except Exception:
                    mouse.kill()
            stop_proc(proc)


def measure_soak(binary, config_dir, backend, duration_s=60.0, env_extra=None):
    """Prolonged load soak cycling panels/toasts to detect memory, GPU, and fd leaks via Theil-Sen slope."""
    b_args, b_env = backend_args_and_env(backend)
    env = {**b_env, **(env_extra or {})}
    proc = start_proc([binary, "run", *b_args, config_dir], env=env)
    try:
        if not wait_ipc(binary, 10.0):
            raise RuntimeError("soak config not ready")
        time.sleep(3.0)
        xs, pss_s, priv_s, rss_s, gpu_s, fd_s = [], [], [], [], [], []
        t0 = time.monotonic()
        i = 0
        while time.monotonic() - t0 < duration_s:
            panel = f"panel{(i % 3) + 1}"
            subprocess.run([binary, "ipc", "call", "bench", "toggle", panel], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run([binary, "ipc", "call", "bench", "toast"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(0.25)
            subprocess.run([binary, "ipc", "call", "bench", "close"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(0.75)
            if i % 3 == 2:
                pids = probes.tree(proc.pid)
                mem = probes.memory_snapshot(pids)
                gmem = probes.gpu_memory(pids)
                fds = probes.fd_summary(pids)
                xs.append(time.monotonic() - t0)
                pss_s.append(float(mem["pss_kb"]))
                priv_s.append(float(mem["private_dirty_kb"]))
                rss_s.append(float(mem["rss_kb"]))
                gpu_s.append(float(gmem["total_resident_kb"]))
                fd_s.append(float(fds["total"]))
            i += 1
        # Wait one rest interval at end for post-load reclaim measurement
        time.sleep(3.5)
        pids = probes.tree(proc.pid)
        mem_end = probes.memory_snapshot(pids)
        gmem_end = probes.gpu_memory(pids)
        fds_end = probes.fd_summary(pids)
        pss_leak = regress.leak_check(xs, pss_s)
        priv_leak = regress.leak_check(xs, priv_s)
        gpu_leak = regress.leak_check(xs, gpu_s)
        fd_leak = regress.leak_check(xs, fd_s)
        return {
            "soak_pss_slope_kb_s": (pss_leak["slope"], "KB/s"),
            "soak_priv_slope_kb_s": (priv_leak["slope"], "KB/s"),
            "soak_gpu_slope_kb_s": (gpu_leak["slope"], "KB/s"),
            "soak_fd_slope_s": (fd_leak["slope"], "/s"),
            "soak_end_pss_kb": (float(mem_end["pss_kb"]), "KB"),
            "soak_end_priv_dirty_kb": (float(mem_end["private_dirty_kb"]), "KB"),
            "soak_end_gpu_kb": (float(gmem_end["total_resident_kb"]), "KB"),
            "soak_end_fds": (float(fds_end["total"]), ""),
            "leak_flags": {
                "pss": pss_leak["status"], "priv": priv_leak["status"],
                "gpu": gpu_leak["status"], "fds": fd_leak["status"],
            },
        }
    finally:
        stop_proc(proc)


def run_inside(args):
    """Entrypoint invoked inside bench/lib/session.sh."""
    spec = json.loads(args.inside_json)
    kind = spec["kind"]
    binary = spec["binary"]
    config = spec["config"]
    backend = spec["backend"]
    env_extra = spec.get("env") or {}
    if kind == "idle":
        out = measure_idle_windows(binary, config, backend, spec["windows"], spec.get("settle_s", 4.5), env_extra)
    elif kind == "startup":
        out = measure_startup(binary, config, backend, env_extra)
    elif kind == "effects":
        out = measure_effects_pacing(binary, config, backend, spec.get("duration_s", 8.0), env_extra)
    elif kind == "interactive":
        out = measure_interactive(binary, config, backend, spec.get("duration_s", 5.0), env_extra)
    elif kind == "soak":
        out = measure_soak(binary, config, backend, spec.get("duration_s", 60.0), env_extra)
    else:
        raise SystemExit(f"unknown inside kind: {kind}")
    print("SUITE_RESULT " + json.dumps(out), flush=True)


def run_in_session(spec, scale="1.25", outputs=1, use_world=False, compositor=None, host_sock=None, timeout_s=240):
    comp = compositor or detect_compositor()
    if not comp:
        raise RuntimeError("neither sway nor Hyprland is installed")
    env = {**os.environ, "BENCH_COMPOSITOR": comp, "BENCH_OUTPUTS": str(outputs)}
    if host_sock:
        env["BENCH_HOST"] = host_sock
    inner = [sys.executable, os.path.abspath(__file__), "--inside-json", json.dumps(spec)]
    if use_world:
        inner = [WORLD_SH, *inner]
    cmd = ["timeout", "-k", "5", str(timeout_s), SESSION_SH, str(scale), *inner]
    r = subprocess.run(cmd, env=env, capture_output=True, text=True)
    found = [l[13:] for l in r.stdout.splitlines() if l.startswith("SUITE_RESULT ")]
    if r.returncode != 0 or not found:
        tail = "\n".join(l for l in r.stderr.splitlines()[-12:] if "dbus-daemon" not in l)
        raise RuntimeError(f"session failed (rc={r.returncode}) for {spec.get('name', spec['kind'])}:\n{tail}")
    return json.loads(found[-1])


# ---------------------------------------------------------------------------
# Scenario catalogue & orchestration
# ---------------------------------------------------------------------------

def build_scenarios(args, wp_path):
    """Build list of runnable compositor scenarios for requested tier/scenarios."""
    windows = [int(x) for x in args.idle_windows.split(",") if x.strip()]
    catalog = {
        "startup_minimal": {"kind": "startup", "config": os.path.join(SCENARIOS_DIR, "minimal"), "scale": args.scale, "outputs": 1},
        "idle_minimal": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "minimal"), "windows": windows, "scale": args.scale, "outputs": 1},
        "periodic_100ms": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_PERIOD_MS": "100", "BS_TEXT_MODE": "num"}, "scale": args.scale, "outputs": 1},
        "periodic_500ms": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_PERIOD_MS": "500", "BS_TEXT_MODE": "unit"}, "scale": args.scale, "outputs": 1},
        "periodic_1s": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_PERIOD_MS": "1000", "BS_TEXT_MODE": "num"}, "scale": args.scale, "outputs": 1},
        "periodic_2s_unit": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": windows, "env": {"BS_PERIOD_MS": "2000", "BS_TEXT_MODE": "unit"}, "scale": args.scale, "outputs": 1},
        "periodic_2s_text": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_PERIOD_MS": "2000", "BS_TEXT_MODE": "text"}, "scale": args.scale, "outputs": 1},
        "periodic_5s": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [20], "env": {"BS_PERIOD_MS": "5000", "BS_TEXT_MODE": "unit"}, "scale": args.scale, "outputs": 1},
        "periodic_12s": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [30], "env": {"BS_PERIOD_MS": "12000", "BS_TEXT_MODE": "unit"}, "scale": args.scale, "outputs": 1},
        "periodic_60s": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [60], "env": {"BS_PERIOD_MS": "60000", "BS_TEXT_MODE": "text"}, "scale": args.scale, "outputs": 1},
        "periodic_mixed": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_TEXT_MODE": "mixed"}, "scale": args.scale, "outputs": 1},
        "wallpaper_internal": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "wallpaper"), "windows": [15], "env": {"BS_WALLPAPER_PATH": wp_path}, "scale": args.scale, "outputs": 1},
        "wallpaper_external_blur": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "wallpaper"), "windows": [15], "env": {"BS_WALLPAPER_PATH": "", "BS_BLUR": "1"}, "scale": args.scale, "outputs": 1},
        "complex_panels": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "complex_panels"), "windows": [15], "scale": args.scale, "outputs": 1},
        "effects_live": {"kind": "effects", "config": os.path.join(SCENARIOS_DIR, "effects_live"), "duration_s": 6.0, "scale": args.scale, "outputs": 1},
        "interactive": {"kind": "interactive", "config": os.path.join(SCENARIOS_DIR, "interactive"), "duration_s": 4.0, "scale": args.scale, "outputs": 1},
        "multimon_idle": {"kind": "idle", "config": os.path.join(SCENARIOS_DIR, "periodic"), "windows": [15], "env": {"BS_PERIOD_MS": "2000", "BS_TEXT_MODE": "unit"}, "scale": args.scale, "outputs": 2},
        "soak_panels": {"kind": "soak", "config": os.path.join(SCENARIOS_DIR, "complex_panels"), "duration_s": float(args.soak_s), "scale": args.scale, "outputs": 1},
    }
    bench_cfg = os.path.join(ROOT, "bench/config/bloodshell/.config/bloodshell")
    if os.path.isdir(bench_cfg):
        catalog["real_bench_config"] = {"kind": "idle", "config": bench_cfg, "windows": windows, "scale": args.scale, "outputs": 1, "world": True}
    user_cfg = os.path.expanduser("~/.config/bloodshell")
    if os.path.isdir(user_cfg):
        catalog["real_user_config"] = {"kind": "idle", "config": user_cfg, "windows": windows, "scale": args.scale, "outputs": 1, "world": True}
    tanjun_cfg = "/tmp/tanjun-desktop"
    if os.path.isdir(tanjun_cfg):
        catalog["real_tanjun_config"] = {"kind": "idle", "config": tanjun_cfg, "windows": windows, "scale": args.scale, "outputs": 1, "world": True}
    if args.config:
        catalog["custom_config"] = {"kind": "idle", "config": os.path.abspath(args.config), "windows": windows, "scale": args.scale, "outputs": 1, "world": True}

    tiers = {
        "micro": [],
        "quick": ["startup_minimal", "idle_minimal", "periodic_2s_unit", "periodic_2s_text", "wallpaper_internal", "effects_live", "interactive"],
        "idle": ["idle_minimal", "periodic_100ms", "periodic_500ms", "periodic_1s", "periodic_2s_unit", "periodic_2s_text", "periodic_5s", "periodic_12s", "periodic_60s", "periodic_mixed"],
        "real": [k for k in ("real_bench_config", "real_user_config", "real_tanjun_config") if k in catalog],
        "soak": ["soak_panels"],
        "full": [
            "startup_minimal", "idle_minimal",
            "periodic_100ms", "periodic_500ms", "periodic_1s", "periodic_2s_unit", "periodic_2s_text", "periodic_5s", "periodic_12s", "periodic_mixed",
            "wallpaper_internal", "wallpaper_external_blur", "complex_panels",
            "effects_live", "interactive", "multimon_idle", "soak_panels",
            *[k for k in ("real_bench_config", "real_user_config", "real_tanjun_config") if k in catalog],
        ],
    }
    if args.scenario:
        chosen = []
        for s in args.scenario:
            if s not in catalog:
                raise SystemExit(f"unknown scenario {s}; available: {', '.join(sorted(catalog))}")
            chosen.append(s)
        return [(s, catalog[s]) for s in chosen]
    return [(s, catalog[s]) for s in tiers[args.tier] if s in catalog]


def aggregate_records(records):
    """Build {by_label: {scenario: {metric: {samples, unit, ...summary}}}}."""
    by_label = {}
    for rec in records:
        lbl = f"{rec['label']}[{rec['backend']}]"
        scen = rec["scenario"]
        for mname, val in rec["metrics"].items():
            if not isinstance(val, (tuple, list)) or len(val) != 2:
                continue
            num, unit = val
            if not isinstance(num, (int, float)) or not math.isfinite(num):
                continue
            slot = by_label.setdefault(lbl, {}).setdefault(scen, {}).setdefault(mname, {"samples": [], "unit": unit})
            slot["samples"].append(float(num))
    for lbl, scens in by_label.items():
        for scen, metrics in scens.items():
            for mname, slot in metrics.items():
                slot.update(regress.summarize(slot["samples"]))
    return {"by_label": by_label}


def render_summary_md(summary, meta):
    lines = [
        "# Bloodshell Benchmark Suite Summary",
        "",
        f"- Date: `{meta['timestamp']}` | Git: `{meta['git']['branch']}@{meta['git']['head']}` (dirty={meta['git']['dirty']})",
        f"- Host: `{meta['host']['cpu']}` ({meta['host']['cores']} cores) | Kernel: `{meta['host']['kernel']}` | THP: `{meta['host']['thp']}`",
        f"- GPU: `{', '.join(meta['host']['gpu']) or 'none'}` | Power: `{meta['host']['power_available']}` ({meta['host']['power_reason'] or 'ok'})",
        "",
    ]
    labels = sorted(summary["by_label"].keys())
    all_keys = sorted({(s, m) for lbl in labels for s, ms in summary["by_label"][lbl].items() for m in ms})
    header = ["Scenario", "Metric", *labels]
    lines.append("| " + " | ".join(header) + " |")
    lines.append("| " + " | ".join(["---", "---", *(["---:"] * len(labels))]) + " |")
    for scen, mname in all_keys:
        row = [f"`{scen}`", f"`{mname}`"]
        for lbl in labels:
            slot = summary["by_label"][lbl].get(scen, {}).get(mname)
            if slot:
                u = f" {slot['unit']}" if slot.get("unit") else ""
                row.append(f"{slot['median']:.3g}{u} (IQR {slot['iqr']:.2g}, n={slot['n']})")
            else:
                row.append("-")
        lines.append("| " + " | ".join(row) + " |")
    return "\n".join(lines) + "\n"


def parse_binaries(items):
    if not items:
        return {"current": os.path.join(ROOT, "build/bloodshell")}
    out = {}
    for item in items:
        if "=" in item:
            lbl, path = item.split("=", 1)
        else:
            lbl, path = os.path.basename(item), item
        out[lbl] = os.path.abspath(path)
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--tier", choices=["micro", "quick", "idle", "real", "soak", "full"], default="quick")
    p.add_argument("--scenario", action="append", help="Run specific scenario(s)")
    p.add_argument("--binary", action="append", help="LABEL=PATH or PATH (repeatable)")
    p.add_argument("--backend", default="vulkan", help="Comma-separated: vulkan,opengl,cpu,default")
    p.add_argument("--config", help="Additional real-world config directory")
    p.add_argument("--rounds", type=int, default=3)
    p.add_argument("--warmup", type=int, default=1)
    p.add_argument("--idle-windows", default="15,30,60", help="Comma-separated idle window seconds")
    p.add_argument("--soak-s", type=int, default=45, help="Soak duration in seconds")
    p.add_argument("--scale", default="1.25")
    p.add_argument("--out", help="Output directory for meta.json, samples.jsonl, summary.json, report.md")
    p.add_argument("--include-micro", action="store_true", help="Also run microbenchmarks with compositor tiers")
    p.add_argument("--inside-json", help=argparse.SUPPRESS)
    args = p.parse_args()

    if args.inside_json:
        return run_inside(args)

    binaries = parse_binaries(args.binary)
    backends = [b.strip() for b in args.backend.split(",") if b.strip()]
    out_dir = os.path.abspath(args.out or os.path.join(ROOT, "bench/results", f"suite-{time.strftime('%Y%m%d-%H%M%S')}"))
    os.makedirs(out_dir, exist_ok=True)
    meta = probes.host_meta(binaries, {"tier": args.tier, "backends": backends, "rounds": args.rounds, "warmup": args.warmup, "scale": args.scale})
    with open(os.path.join(out_dir, "meta.json"), "w") as f:
        json.dump(meta, f, indent=2)

    records = []
    if args.tier == "micro" or args.include_micro:
        extra = []
        for lbl, d in (("user_config", os.path.expanduser("~/.config/bloodshell")), ("tanjun_config", "/tmp/tanjun-desktop")):
            if os.path.isdir(d):
                extra.append((lbl, d))
        print(f"[suite] running microbenchmarks ({args.rounds} rounds, {args.warmup} warmup)...", file=sys.stderr, flush=True)
        records.extend(bench_micro(binaries, args.rounds, args.warmup, extra))

    wp_path = make_test_wallpaper(os.path.join(tempfile.gettempdir(), "bs-bench-wallpaper-1920x1200.png"))
    scenarios = build_scenarios(args, wp_path)
    if scenarios:
        comp = detect_compositor()
        outside = None
        host_sock = None
        try:
            if comp == "hyprland" and "BENCH_HOST" not in os.environ:
                cmd = ["timeout", "7200", SESSION_SH, "1", "sh", "-c", 'echo "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"; read -r _']
                outside = subprocess.Popen(cmd, env={**os.environ, "BENCH_COMPOSITOR": "hyprland"},
                                           stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
                host_sock = outside.stdout.readline().strip()
                if not host_sock:
                    raise RuntimeError("could not start outer nested Hyprland host")
            labels = list(binaries.keys())
            for r in range(args.rounds):
                order = labels[r % len(labels):] + labels[:r % len(labels)]
                for sname, sdef in scenarios:
                    for backend in backends:
                        for lbl in order:
                            print(f"[suite] round {r+1}/{args.rounds} | {sname} | {lbl}[{backend}]", file=sys.stderr, flush=True)
                            spec = {**sdef, "name": sname, "binary": binaries[lbl], "backend": backend}
                            res = run_in_session(
                                spec,
                                scale=sdef.get("scale", args.scale),
                                outputs=sdef.get("outputs", 1),
                                use_world=sdef.get("world", False),
                                compositor=comp,
                                host_sock=host_sock,
                                timeout_s=max(180, int(max(sdef.get("windows", [60])) * 2 + 60)),
                            )
                            if sdef["kind"] == "idle":
                                for wkey, wmetrics in res.items():
                                    records.append({"scenario": f"{sname}/{wkey}", "label": lbl, "backend": backend, "round": r, "metrics": wmetrics})
                            else:
                                records.append({"scenario": sname, "label": lbl, "backend": backend, "round": r, "metrics": res})
        finally:
            if outside:
                try:
                    outside.communicate(timeout=5)
                except Exception:
                    outside.kill()

    with open(os.path.join(out_dir, "samples.jsonl"), "w") as f:
        for rec in records:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
    summary = aggregate_records(records)
    summary["meta"] = meta
    with open(os.path.join(out_dir, "summary.json"), "w") as f:
        json.dump(summary, f, indent=2)
    md = render_summary_md(summary, meta)
    with open(os.path.join(out_dir, "report.md"), "w") as f:
        f.write(md)
    print(md)
    print(f"[suite] wrote results to {out_dir}", file=sys.stderr)


if __name__ == "__main__":
    main()
