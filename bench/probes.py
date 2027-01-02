#!/usr/bin/env python3
"""Shared telemetry probes for Bloodshell benchmarks: process, memory, GPU, power, and stats."""
import hashlib, os, platform, re, shutil, subprocess, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLK_TCK = os.sysconf("SC_CLK_TCK")


def tree(pid):
    """Return [pid] and all current descendant PIDs."""
    kids = {}
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            stat = open(f"/proc/{p}/stat").read()
            ppid = int(stat[stat.rindex(")") + 2:].split()[1])
            kids.setdefault(ppid, []).append(int(p))
        except (OSError, ValueError):
            pass
    out, stack = [], [pid]
    while stack:
        cur = stack.pop()
        out.append(cur)
        stack.extend(kids.get(cur, ()))
    return out


def cpu_ns(pids):
    """Exact process CPU clock in nanoseconds (includes exited threads)."""
    total = 0
    for p in pids:
        try:
            total += time.clock_gettime_ns((~p << 3) | 2)
        except OSError:
            pass
    return total


def stat_fields(pids):
    """Sum utime/stime/cutime/cstime (ns) and minor/major page faults across pids."""
    utime = stime = cutime = cstime = 0
    minflt = cminflt = majflt = cmajflt = 0
    for p in pids:
        try:
            raw = open(f"/proc/{p}/stat").read()
            f = raw[raw.rindex(")") + 2:].split()
            minflt += int(f[7])
            cminflt += int(f[8])
            majflt += int(f[9])
            cmajflt += int(f[10])
            utime += int(f[11])
            stime += int(f[12])
            cutime += int(f[13])
            cstime += int(f[14])
        except (OSError, ValueError, IndexError):
            pass
    ns_per_tick = 10**9 // CLK_TCK
    return {
        "utime_ns": utime * ns_per_tick,
        "stime_ns": stime * ns_per_tick,
        "reaped_ns": (cutime + cstime) * ns_per_tick,
        "minflt": minflt,
        "cminflt": cminflt,
        "majflt": majflt,
        "cmajflt": cmajflt,
    }


def memory_snapshot(pids):
    """Read smaps_rollup and status memory metrics across all pids."""
    keys = (
        "Rss", "Pss", "Pss_Dirty", "Pss_Anon", "Pss_File", "Pss_Shmem",
        "Shared_Clean", "Shared_Dirty", "Private_Clean", "Private_Dirty",
        "AnonHugePages", "ShmemPmdMapped", "FilePmdMapped", "Swap", "SwapPss",
    )
    out = {k.lower() + "_kb": 0 for k in keys}
    out["vm_hwm_kb"] = 0
    out["vm_rss_kb"] = 0
    out["threads"] = 0
    for p in pids:
        try:
            with open(f"/proc/{p}/smaps_rollup") as f:
                for line in f:
                    k, sep, v = line.partition(":")
                    if sep and k in keys:
                        out[k.lower() + "_kb"] += int(v.split()[0])
        except (OSError, ValueError):
            pass
        try:
            with open(f"/proc/{p}/status") as f:
                for line in f:
                    if line.startswith("VmHWM:"):
                        out["vm_hwm_kb"] += int(line.split()[1])
                    elif line.startswith("VmRSS:"):
                        out["vm_rss_kb"] += int(line.split()[1])
                    elif line.startswith("Threads:"):
                        out["threads"] += int(line.split()[1])
        except (OSError, ValueError):
            pass
    out["private_kb"] = out["private_clean_kb"] + out["private_dirty_kb"]
    out["thp_kb"] = out["anonhugepages_kb"] + out["shmempmdmapped_kb"] + out["filepmdmapped_kb"]
    return out


def context_switches(pids):
    """Sum voluntary and involuntary context switches across all tasks of pids."""
    vol = nonvol = tasks = 0
    for p in pids:
        try:
            for tid in os.listdir(f"/proc/{p}/task"):
                tasks += 1
                try:
                    with open(f"/proc/{p}/task/{tid}/status") as f:
                        for line in f:
                            if line.startswith("voluntary_ctxt_switches:"):
                                vol += int(line.split()[1])
                            elif line.startswith("nonvoluntary_ctxt_switches:"):
                                nonvol += int(line.split()[1])
                except (OSError, ValueError):
                    pass
        except OSError:
            pass
    return {"voluntary": vol, "nonvoluntary": nonvol, "tasks": tasks}


def io_and_sched(pids):
    """Read /proc/<p>/io (syscr/syscw/rchar/wchar) and /proc/<p>/schedstat."""
    out = {"syscr": 0, "syscw": 0, "rchar": 0, "wchar": 0, "sched_run_ns": 0, "sched_wait_ns": 0}
    for p in pids:
        try:
            with open(f"/proc/{p}/io") as f:
                for line in f:
                    k, sep, v = line.partition(":")
                    if sep and k in ("syscr", "syscw", "rchar", "wchar"):
                        out[k] += int(v.strip())
        except (OSError, ValueError):
            pass
        try:
            parts = open(f"/proc/{p}/schedstat").read().split()
            if len(parts) >= 2:
                out["sched_run_ns"] += int(parts[0])
                out["sched_wait_ns"] += int(parts[1])
        except (OSError, ValueError):
            pass
    return out


def fd_summary(pids):
    """Count open file descriptors across pids and classify by target kind."""
    kinds = {"total": 0, "socket": 0, "timerfd": 0, "eventfd": 0, "memfd": 0, "dmabuf": 0, "pipe": 0, "dri": 0, "other": 0}
    for p in pids:
        try:
            fds = os.listdir(f"/proc/{p}/fd")
        except OSError:
            continue
        for fd in fds:
            kinds["total"] += 1
            try:
                target = os.readlink(f"/proc/{p}/fd/{fd}")
            except OSError:
                kinds["other"] += 1
                continue
            if target.startswith("socket:"):
                kinds["socket"] += 1
            elif "timerfd" in target:
                kinds["timerfd"] += 1
            elif "eventfd" in target:
                kinds["eventfd"] += 1
            elif "memfd" in target:
                kinds["memfd"] += 1
            elif "dmabuf" in target:
                kinds["dmabuf"] += 1
            elif target.startswith("pipe:"):
                kinds["pipe"] += 1
            elif target.startswith("/dev/dri/"):
                kinds["dri"] += 1
            else:
                kinds["other"] += 1
    return kinds


def _parse_drm_kb(raw):
    parts = raw.strip().split()
    n = int(parts[0])
    unit = parts[1] if len(parts) > 1 else ""
    if unit == "MiB":
        return n * 1024
    if unit == "GiB":
        return n * 1024 * 1024
    if unit == "B":
        return n // 1024
    return n


def drm_fdinfo(pid):
    try:
        fds = os.listdir(f"/proc/{pid}/fdinfo")
    except OSError:
        return
    for fd in fds:
        try:
            info = {}
            with open(f"/proc/{pid}/fdinfo/{fd}") as f:
                for line in f:
                    if line.startswith("drm-") and ":" in line:
                        k, _, v = line.partition(":")
                        info[k.strip()] = v.strip()
        except OSError:
            continue
        if "drm-client-id" in info:
            yield info


def drm_clients(pids):
    return {(i.get("drm-pdev", ""), i["drm-client-id"]): i for p in pids for i in drm_fdinfo(p)}


def drm_engines(info, prefix):
    p = f"drm-{prefix}-"
    out = {}
    for k, v in info.items():
        if k.startswith(p) and not k.startswith("drm-engine-capacity-"):
            try:
                out[k[len(p):]] = int(v.split()[0])
            except ValueError:
                pass
    return out


def gpu_memory(pids):
    """Detailed DRM resident/active/shared memory breakdown by region."""
    clients = drm_clients(pids)
    out = {
        "clients": len(clients),
        "vram_kb": 0,
        "gtt_kb": 0,
        "system_kb": 0,
        "stolen_kb": 0,
        "other_kb": 0,
        "total_resident_kb": 0,
        "active_kb": 0,
        "shared_kb": 0,
        "purgeable_kb": 0,
        "driver": "",
    }
    for info in clients.values():
        if not out["driver"] and "drm-driver" in info:
            out["driver"] = info["drm-driver"]
        for k, v in info.items():
            if k.startswith("drm-resident-"):
                kb = _parse_drm_kb(v)
                out["total_resident_kb"] += kb
                reg = k[13:]
                if reg.startswith(("vram", "local")):
                    out["vram_kb"] += kb
                elif reg.startswith("gtt"):
                    out["gtt_kb"] += kb
                elif reg.startswith("system"):
                    out["system_kb"] += kb
                elif reg.startswith("stolen"):
                    out["stolen_kb"] += kb
                else:
                    out["other_kb"] += kb
            elif k.startswith("drm-active-"):
                out["active_kb"] += _parse_drm_kb(v)
            elif k.startswith("drm-shared-"):
                out["shared_kb"] += _parse_drm_kb(v)
            elif k.startswith("drm-purgeable-"):
                out["purgeable_kb"] += _parse_drm_kb(v)
    return out


class GpuSampler:
    """High-frequency DRM fdinfo sampler for GPU engine busy % and client lifecycle."""

    def __init__(self, pids, interval_s=0.05):
        self.pids = list(pids)
        self.interval_s = interval_s
        self.probes = []
        if os.path.isdir("/dev/dri"):
            for name in sorted(os.listdir("/dev/dri")):
                path = f"/dev/dri/{name}"
                if name.startswith("render") and os.access(path, os.R_OK | os.W_OK):
                    try:
                        self.probes.append(os.open(path, os.O_RDWR))
                    except OSError:
                        pass
        self.available = any(drm_engines(i, "engine") or drm_engines(i, "cycles") for i in drm_fdinfo(os.getpid()))
        self.first = {}
        self.last = {}
        self.now = {}
        self.over = threading.Event()
        self.t0 = time.monotonic_ns()
        self.clock0 = self._clocks()
        self._sample()
        self.first = dict(self.last)
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _clocks(self):
        return {i.get("drm-pdev", ""): drm_engines(i, "total-cycles") for i in drm_fdinfo(os.getpid())}

    def _sample(self):
        self.now = {k: drm_engines(i, "cycles") or drm_engines(i, "engine") for k, i in drm_clients(self.pids).items()}
        self.last = {**self.last, **self.now}

    def _run(self):
        while not self.over.wait(self.interval_s):
            self._sample()

    def finish(self, pids):
        self.over.set()
        self.thread.join()
        self.pids = list(pids)
        self._sample()
        dt = max(time.monotonic_ns() - self.t0, 1)
        clock1 = self._clocks()
        for fd in self.probes:
            try:
                os.close(fd)
            except OSError:
                pass
        self.probes.clear()
        if not self.available:
            return {"available": False, "reason": "kernel DRM fdinfo engine/cycles counters not published"}
        engines = {}
        for key, busy in self.last.items():
            for eng, val in busy.items():
                base = self.first.get(key, {}).get(eng, 0)
                total = clock1.get(key[0], {}).get(eng, 0) - self.clock0.get(key[0], {}).get(eng, 0) or dt
                if total > 0 and val >= base:
                    engines[eng] = engines.get(eng, 0.0) + 100.0 * (val - base) / total
        closed = max(0, len(self.last) - len(self.now))
        return {
            "available": True,
            "engines": {k: round(v, 4) for k, v in engines.items()},
            "busy_sum_pct": round(sum(engines.values()), 4),
            "busy_max_pct": round(max(engines.values(), default=0.0), 4),
            "closed_clients": closed,
        }


def power_probe():
    """Read RAPL microjoules if accessible, else return unavailable with reason."""
    base = "/sys/class/powercap"
    if os.path.isdir(base):
        domains = {}
        err = None
        for entry in sorted(os.listdir(base)):
            if not entry.startswith("intel-rapl:"):
                continue
            epath = os.path.join(base, entry, "energy_uj")
            if not os.path.exists(epath):
                continue
            try:
                val = int(open(epath).read().strip())
                name = open(os.path.join(base, entry, "name")).read().strip()
                mpath = os.path.join(base, entry, "max_energy_range_uj")
                max_uj = int(open(mpath).read().strip()) if os.path.exists(mpath) else 0
                domains[f"{entry}:{name}"] = {"energy_uj": val, "max_uj": max_uj}
            except OSError as e:
                err = f"{type(e).__name__}: {e.strerror} ({epath})"
        if domains:
            return {"available": True, "source": "intel-rapl", "domains": domains}
        if err:
            return {"available": False, "reason": err}
    return {"available": False, "reason": "no readable RAPL or powercap domain"}


def power_delta(before, after, dt_s):
    if not (before.get("available") and after.get("available")):
        return {"available": False, "reason": before.get("reason") or after.get("reason") or "unavailable"}
    watts = {}
    for k, b in before["domains"].items():
        if k not in after["domains"]:
            continue
        a = after["domains"][k]
        diff = a["energy_uj"] - b["energy_uj"]
        if diff < 0 and b.get("max_uj", 0) > 0:
            diff += b["max_uj"]
        watts[k] = round((diff / 1e6) / max(dt_s, 1e-6), 4)
    return {"available": True, "source": before["source"], "watts": watts}


def bloodshell_stats(binary):
    """Parse `bloodshell stats` output into structured counters."""
    try:
        text = subprocess.check_output([binary, "stats"], text=True, stderr=subprocess.DEVNULL, timeout=5)
    except Exception:
        return {}
    out = {"windows": {}, "total_frames": 0, "total_pixels": 0, "total_layouts": 0, "total_unchanged": 0}
    head = text.split("\n\n")[0].splitlines()
    for line in head[1:]:
        if line.startswith("direct:"):
            continue
        parts = line.split()
        if len(parts) >= 6 and parts[1].isdigit():
            name = parts[0]
            frames, pixels, layouts, unchanged = map(int, parts[1:5])
            out["windows"][name] = {
                "frames": frames, "pixels": pixels, "layouts": layouts, "unchanged": unchanged,
                "buf_kb": int(parts[-1]) if parts[-1].isdigit() else 0,
            }
            out["total_frames"] += frames
            out["total_pixels"] += pixels
            out["total_layouts"] += layouts
            out["total_unchanged"] += unchanged
    m = re.search(r"^drawing:\s*(.*?)(?:,\s*images\s+(\d+)\s*KB)?$", text, re.M)
    if m:
        out["drawing"] = m.group(1).strip()
        out["gpu_images_kb"] = int(m.group(2)) if m.group(2) else 0
    for label, pat in (
        ("lua_kb", r"Lua (\d+) KB"),
        ("glyphs_kb", r"glyphs and lines (\d+) KB"),
        ("images_kb", r"PSS.*, images (\d+) KB"),
    ):
        g = re.search(pat, text)
        if g:
            out[label] = int(g.group(1))
    return out


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def host_meta(binaries=None, extra=None):
    def read_first(path, default="?"):
        try:
            return open(path).read().strip().splitlines()[0]
        except OSError:
            return default

    cpu = "?"
    try:
        for line in open("/proc/cpuinfo"):
            if line.startswith("model name"):
                cpu = line.split(":", 1)[1].strip()
                break
    except OSError:
        pass
    distro = "?"
    try:
        for line in open("/etc/os-release"):
            if line.startswith("PRETTY_NAME="):
                distro = line.split("=", 1)[1].strip().strip('"')
                break
    except OSError:
        pass
    gpu = []
    try:
        out = subprocess.check_output("lspci 2>/dev/null | grep -Ei 'vga|3d|display'", shell=True, text=True)
        gpu = [l.strip() for l in out.splitlines() if l.strip()]
    except Exception:
        pass
    git_head = "?"
    git_branch = "?"
    git_dirty = False
    try:
        git_head = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True).strip()
        git_branch = subprocess.check_output(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=ROOT, text=True).strip()
        git_dirty = bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip())
    except Exception:
        pass
    bins = {}
    for label, path in (binaries or {}).items():
        ap = os.path.abspath(path)
        bins[label] = {"path": ap, "sha256": sha256_file(ap), "bytes": os.path.getsize(ap)} if os.path.exists(ap) else {"path": ap, "missing": True}
    pw = power_probe()
    return {
        "schema": 1,
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "git": {"head": git_head, "branch": git_branch, "dirty": git_dirty},
        "binaries": bins,
        "host": {
            "cpu": cpu,
            "cores": os.cpu_count(),
            "gpu": gpu,
            "kernel": platform.release(),
            "distro": distro,
            "thp": read_first("/sys/kernel/mm/transparent_hugepage/enabled"),
            "governor": read_first("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"),
            "loadavg": read_first("/proc/loadavg"),
            "perf_available": bool(shutil.which("perf")),
            "sway_available": bool(shutil.which("sway")),
            "hyprland_available": bool(shutil.which("Hyprland")),
            "power_available": pw["available"],
            "power_reason": pw.get("reason"),
            "drop_caches_writable": os.access("/proc/sys/vm/drop_caches", os.W_OK),
        },
        **(extra or {}),
    }
