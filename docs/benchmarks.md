# Benchmarks

This page covers the [local suite](#local-benchmarks-size-memory-and-micro) (binary size, detailed `smaps`/GTT memory
breakdown and compositor-free microbenchmarks) and the [Quickshell comparison](#quickshell-comparison) inside Hyprland
with the bare-metal Vulkan 1.1 default and `--cpu`.

## Local benchmarks (size, memory and micro)

Measured on January 1–2, 2027 on Intel Core Ultra 9 288V (Intel Arc, Arch Linux, Hyprland, release build with `--lto full`).
Run any of these against two builds with `bench/compare.py BEFORE AFTER --only size,micro,mem`, or run the full
multi-scenario regression suite with `bench/suite.py --tier micro|quick|full` and `bench/regress.py`.

### Binary size (`bench/size.py`)

| Part | Bytes | KiB | Share |
| --- | ---: | ---: | ---: |
| File (`build/bloodshell`) | 4,868,216 | 4,754.1 | 100.0% |
| `.text` | 4,065,097 | 3,969.8 | 83.5% |
| `.rodata` | 392,687 | 383.5 | 8.1% |
| `.blood_blame` | 150,440 | 146.9 | 3.1% |
| `.data.rel.ro` + `.eh_frame` + `.data` | 49,744 | 48.6 | 1.0% |
| `.bss` | 128,152 | 125.1 | in memory |

### Detailed memory breakdown (`bench/mem.py`)

Inside Hyprland with the fake desktop (`bench/config`): after startup (`idle`), peak across six menus
(`control`, `notifications`, `network`, `sound`, `system`, `calendar`), and back at rest (`after`).

| KB | Vulkan (default) idle | Vulkan peak | Vulkan after | `--cpu` idle | `--cpu` peak | `--cpu` after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PSS | 8,123–10,580 | 13,932 | 8,123 | 6,363 | 8,074 | 6,517 |
| Private | 8,100–8,200 | 9,104 | 8,100 | 6,216 | 7,226 | 6,370 |
| RSS | 8,670–17,718 | 28,134 | 8,670 | 7,036 | 12,016 | 7,190 |
| PSS binary code | 3,464 | 3,464 | 3,464 | 3,432 | 3,464 | 3,464 |
| PSS graphics drivers | 556–2,768 | 5,231 | 556 | 0 | 0 | 0 |
| Card GTT (`fdinfo`) | 28,160 | 30,688 | 28,160 | 0 | 0 | 0 |
| Lua VM | 438 | 690 | 433 | 427 | 677 | 432 |
| Glyphs and lines | 16 | 43 | 43 | 15 | 43 | 43 |

### Compositor-free microbenchmarks (`bench/suite.py --tier micro`)

15 rounds (+ 2 warmup) at `1920x1080` (`check` = Lua parse/eval/check; `paint` = full `bloodshell shot` render):

| Case | Median ms | p95 ms | Min ms |
| --- | ---: | ---: | ---: |
| `startup_check/check` | 2.60 | 2.79 | 2.37 |
| `startup_check/paint` | 15.21 | 15.84 | 14.14 |
| `large_tree/check` | 12.02 | 12.79 | 11.52 |
| `large_tree/paint` | 32.28 | 33.56 | 30.96 |
| `text_heavy/check` | 21.34 | 21.72 | 19.23 |
| `text_heavy/paint` | 65.46 | 67.52 | 61.99 |
| `effects_heavy/check` | 4.22 | 4.44 | 3.81 |
| `effects_heavy/paint` | 66.65 | 69.57 | 63.71 |

### Regression suite and historical idle CPU (`bench/suite.py`)

`bench/suite.py` runs isolated headless Hyprland scenarios covering 15/30/60 s idle windows, periodic timers (100 ms to
60 s and mixed), internal and external wallpapers, panels, 60 fps animations/shadows/blur, pointer stress, reload latency,
multi-monitor idle and 45 s leak soaks across Vulkan, OpenGL ES and `--cpu`. `bench/regress.py` compares runs with
bootstrap confidence intervals, Holm-adjusted permutation tests, empirical noise floors and Theil-Sen leak slopes.

Historical idle CPU across releases on Intel Core Ultra 9 288V (Vulkan, 2 rounds each):

| Scenario | Metric | `v0.1.5` | `v0.1.6` | `v0.2.0` | `v0.2.1` | Current | vs `v0.2.1` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `periodic_5s/20s` | CPU (% of 1 core) | 0.059% | 0.370% | 0.283% | 0.302% | **0.054%** | **-82.2%** |
| `periodic_5s/20s` | 1 s p95 CPU | 0.175% | 1.270% | 0.984% | 1.130% | **0.170%** | **-85.0%** |
| `periodic_5s/20s` | `syscr/s` | 0.30 | 77.3 | 77.5 | 77.4 | **0.20** | **-99.7%** |
| `periodic_5s/20s` | `minflt/s` | 6.3 | 35.6 | 36.0 | 36.1 | **7.3** | **-79.7%** |
| Real desktop (`tanjun`, 15 s) | CPU (% of 1 core) | 0.255% | 0.425% | 0.504% | 0.409% | **0.227%** | **-44.5%** |
| Real desktop (`tanjun`, 15 s) | 1 s p95 CPU | 0.462% | 1.650% | 1.940% | 1.260% | **0.423%** | **-66.4%** |
| Real desktop (`tanjun`, 15 s) | `syscr/s` | 6.1 | 81.1 | 66.4 | 51.0 | **5.0** | **-90.3%** |
| `effects_live` (`--cpu`, 60 fps) | CPU / jitter | — | — | — | 40.9% / 3.57 ms | **21.3% / 1.15 ms** | **-47.9% / -67.8%** |

## Quickshell comparison

Both programs show the same twelve-menu desktop ([`bench/config`](../bench/config)) on the same machine, alternating the
order. Drawing with the processor and drawing with the graphics card spend different resources, so each backend is compared
against its counterpart:

| Comparison | bloodshell | Against |
| --- | --- | --- |
| Drawing with the CPU | `bloodshell --cpu` | Quickshell software (`QT_QUICK_BACKEND=software`, CPU drawing, no graphics driver) |
| Drawing with the graphics card | `bloodshell` (default, Vulkan 1.1) | Quickshell OpenGL (its default) and Quickshell Vulkan (`QSG_RHI_BACKEND=vulkan`), separately |

In both comparisons the compositor (Hyprland) draws with the graphics card. Everything where bloodshell loses is listed
before the tables. Raw data: [`bench/results/2027-01-01-vulkan-hyprland.jsonl`](../bench/results/2027-01-01-vulkan-hyprland.jsonl)
(bloodshell re-measured on January 2, 2027 on the same host, kernel and Hyprland build; Quickshell 0.3.2 reference rows
carried from [`2026-12-29-vulkan-hyprland.jsonl`](../bench/results/2026-12-29-vulkan-hyprland.jsonl) on that machine).

### How to repeat it

```sh
tools/build.sh
bench/run --quick --hyprland --scale 1.25 --out bench/results/my-machine.jsonl
bench/report.py bench/results/my-machine.jsonl
```

Omit `--quick` for a multi-round run (including 30-minute long use). `--only life` measures one part and
`--program bloodshell` measures one program. `--dots FOLDER` measures another paired config, and without Quickshell
installed only bloodshell is measured. `report.py --docs` updates the tables and charts on this page. On Arch:

```sh
sudo pacman -S --needed hyprland grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

To regenerate the SVG charts with `report.py --docs`, also install `python-fonttools` and `python-brotli`.

The harness does not touch the active session: each run starts its own headless compositor, D-Bus buses, PipeWire with
virtual devices, and a fake desktop ([`bench/world`](../bench/world)) with a battery, Wi-Fi, Bluetooth, media player and
Hyprland workspaces so every bar shows identical data.

### How it is measured

- **Startup.** A separate watcher records when a bar pixel first appears on screen. The first round warms caches and is not counted.
- **CPU.** CPU time of the process and its children, including short-lived subprocesses. Hyprland's CPU is reported separately and summed as "CPU of both" because partial repainting also saves compositor work.
- **Graphics card.** Kernel DRM engine busy time from `/proc/PID/fdinfo` (`drm-engine-*` on i915, `drm-cycles-*` / `drm-total-cycles-*` on xe), sampled every 250 ms for the bar and for Hyprland separately. It measures busy time, not watts.
- **Memory of the card.** Resident GPU memory reported by the kernel (`fdinfo`). On an integrated GPU this shares system RAM with PSS, so the two columns are not added.
- **Memory.** PSS and private memory across the process tree. Scenarios run sequentially in the same process life so retained allocations carry forward.
- **Workspaces (`10` and `60` changes/s, reaction).** Workspace switches trigger the same bar animation in both shells. Reaction measures from Hyprland announcing the switch to the pixel changing (one 60 Hz frame is 16.7 ms).
- **Pointer, calculator, clipboard, region.** A virtual pointer sweeps the bar, clicks calculator keys, scrolls 150 clipboard items and drags a full-screen selection at 60 positions/s.
- **Volume, menus, reload, two monitors.** Volume changes 5 times/s with its OSD; menus open by click and by shortcut until the first changed pixel; config reload changes the background color in a copy of the config; two monitors adds a `1920x1080` scale-1 output.

<!-- data -->

## Where bloodshell loses

In 36 of the 339 comparisons of medians, each program with the ones of its group. "In every run" says whether its best run was worse than the worst one of Quickshell.

| Comparison | Scale | Where | What | bloodshell | Quickshell | Difference | In every run |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Drawing with the CPU | 1.25 | 10 changes per second | CPU of Hyprland | 1.04% | 1.01% (Quickshell software) | about equal | one run only |
| Drawing with the CPU | 1.25 | Pointer along the bar | CPU of Hyprland | 6.06% | 4.91% (Quickshell software) | 1.2× more | one run only |
| Drawing with the CPU | 1.25 | 20 notifications in a row | Card, Hyprland | 1.02% | 0.70% (Quickshell software) | 1.5× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of the bar | 1.88% | 1.85% (Quickshell software) | about equal | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 1.73% | 1.28% (Quickshell software) | 1.4× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of both | 3.60% | 3.13% (Quickshell software) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | Idle | Memory of the card | 27.5 MB | 20.4 MB (Quickshell OpenGL) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of Hyprland | 1.16% | 0.96% (Quickshell OpenGL) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of Hyprland | 1.16% | 1.09% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Memory of the card | 27.5 MB | 17.5 MB (Quickshell OpenGL) | 1.6× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of Hyprland | 5.01% | 3.38% (Quickshell OpenGL) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of Hyprland | 5.01% | 4.33% (Quickshell Vulkan) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of both | 13.0% | 12.1% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | Card, Hyprland | 1.21% | 1.18% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | Card, Hyprland | 1.21% | 1.19% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | Memory of the card | 27.5 MB | 17.8 MB (Quickshell OpenGL) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | Music | Memory of the card | 27.5 MB | 19.7 MB (Quickshell OpenGL) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | CPU of Hyprland | 5.97% | 5.07% (Quickshell OpenGL) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | CPU of Hyprland | 5.97% | 5.70% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Card, Hyprland | 1.35% | 1.31% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Card, Hyprland | 1.35% | 1.32% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Memory of the card | 27.5 MB | 20.1 MB (Quickshell OpenGL) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | Changing the volume | CPU of Hyprland | 2.12% | 1.85% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | Changing the volume | CPU of Hyprland | 2.12% | 1.98% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | Clicking in the calculator | CPU of Hyprland | 3.98% | 3.87% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Clicking in the calculator | CPU of Hyprland | 3.98% | 3.96% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Marking a region of the screen | CPU of Hyprland | 6.12% | 5.69% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | CPU of Hyprland | 2.06% | 1.25% (Quickshell OpenGL) | 1.7× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | CPU of Hyprland | 2.06% | 1.73% (Quickshell Vulkan) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | Card, Hyprland | 0.73% | 0.63% (Quickshell OpenGL) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | Card, Hyprland | 0.73% | 0.63% (Quickshell Vulkan) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 1.75% | 1.36% (Quickshell OpenGL) | 1.3× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 1.75% | 1.52% (Quickshell Vulkan) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Card, Hyprland | 0.36% | 0.35% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | From a workspace change to the bar | Time | 16.8 ms | 16.7 ms (Quickshell OpenGL) | about equal | the runs overlap |
| Drawing with the graphics card | 1.25 | From a workspace change to the bar | Time | 16.8 ms | 16.7 ms (Quickshell Vulkan) | about equal | the runs overlap |

## Machine

| What | Measured with |
| --- | --- |
| Processor | Intel(R) Core(TM) Ultra 9 288V, 8 cores |
| Graphics card | 00:02.0 VGA compatible controller: Intel Corporation Core Ultra 200V Series Processors Arc Graphics 130V/140V GPU (rev 04) |
| The compositor draws with | graphics card |
| System | Arch Linux, Linux 7.3.11-arch1-2 |
| Compositor | Hyprland 0.57.2 built from branch v0.57.2 at commit 11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947 clean (VERSION: bump to 0.57.2). |
| Quickshell | Quickshell 0.3.2 (revision , distributed by Arch Linux) (reference from 2026-12-29 on same host) |
| bloodshell | ee3cdf7 |
| Dotfiles | ee3cdf7 |
| Idle and changes per run | 10 s and 5 s |
| Date | 2027-01-02 00:02 |

## Drawing with the CPU

bloodshell --cpu against Quickshell software.

### Drawing with the CPU: scale 1.25

| Measure | Goal | bloodshell --cpu | Quickshell software | Met |
| --- | --- | --- | --- | --- |
| Memory (PSS) | 4× less | 3.34 MB | 60.2 MB, 18.1× less | yes |
| Startup | 3× less | 33.2 ms | 116 ms, 3.5× less | yes |
| CPU of the bar, 10 changes/s | 3× less | 1.15% | 1.76%, 1.5× less | **no** |
| Idle CPU of the bar | under 0.3% | 0.00% | 0.00% | yes |
| Open a menu with click, p95 | 30 ms or less, and less than Quickshell | 18.7 ms | 34.3 ms, 1.8× less | yes |
| Open a menu with shortcut, p95 | 30 ms or less, and less than Quickshell | 17.9 ms | 67.0 ms, 3.7× less | yes |

In milliseconds: median and, in parentheses, p95.

| ms | bloodshell --cpu | Quickshell software |
| --- | --- | --- |
| Startup | 33.2 (50.3) | 116 (117) |
| From a workspace change to the bar | 16.7 (17.6) | 16.9 (17.7) |
| From saving the config to the bar | 38.6 (44.3) | 96.0 (99.1) |
| Open a menu with click | 17.0 (18.7) | 33.5 (34.3) |
| Open a menu with shortcut | 16.8 (17.9) | 66.4 (67.0) |

![CPU of the bar and of Hyprland in each scenario](benchmarks/cpu-use-1.25.svg)

![Use of the graphics card by the bar and by Hyprland](benchmarks/cpu-card-1.25.svg)

Median of the runs and, in parentheses, p95. CPU is a percentage of one core; card, of the time.

| Scenario | Program | CPU of the bar, % | CPU of Hyprland, % | CPU of both, % | Card, bar, % | Card, Hyprland, % | PSS, MB | Memory of the card, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Idle | bloodshell --cpu | 0.00 (0.00) | 0.01 (0.01) | 0.01 (0.01) | 0.00 (0.00) | 0.00 (0.00) | 3.34 (3.34) | 0.00 (0.00) |
| Idle | Quickshell software | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 60.2 (60.2) | 0.00 (0.00) |
| 10 changes per second | bloodshell --cpu | 1.15 (1.15) | 1.04 (1.04) | 2.19 (2.19) | 0.00 (0.00) | 0.23 (0.23) | 7.47 (7.47) | 0.00 (0.00) |
| 10 changes per second | Quickshell software | 1.76 (1.76) | 1.01 (1.01) | 2.77 (2.77) | 0.00 (0.00) | 0.24 (0.24) | 60.1 (60.1) | 0.00 (0.00) |
| 60 changes per second | bloodshell --cpu | 5.72 (5.72) | 5.27 (5.27) | 11.0 (11.0) | 0.00 (0.00) | 1.42 (1.42) | 7.47 (7.47) | 0.00 (0.00) |
| 60 changes per second | Quickshell software | 8.86 (8.86) | 5.33 (5.33) | 14.2 (14.2) | 0.00 (0.00) | 1.52 (1.52) | 60.4 (60.4) | 0.00 (0.00) |
| Music | bloodshell --cpu | 0.11 (0.11) | 0.15 (0.15) | 0.26 (0.26) | 0.00 (0.00) | 0.02 (0.02) | 7.60 (7.60) | 0.00 (0.00) |
| Music | Quickshell software | 0.25 (0.25) | 0.21 (0.21) | 0.47 (0.47) | 0.00 (0.00) | 0.03 (0.03) | 60.2 (60.2) | 0.00 (0.00) |
| Pointer along the bar | bloodshell --cpu | 0.52 (0.52) | 6.06 (6.06) | 6.59 (6.59) | 0.00 (0.00) | 1.35 (1.35) | 7.60 (7.60) | 0.00 (0.00) |
| Pointer along the bar | Quickshell software | 2.29 (2.29) | 4.91 (4.91) | 7.20 (7.20) | 0.00 (0.00) | 1.36 (1.36) | 60.2 (60.2) | 0.00 (0.00) |
| Changing the volume | bloodshell --cpu | 0.88 (0.88) | 1.66 (1.66) | 2.55 (2.55) | 0.00 (0.00) | 0.48 (0.48) | 7.82 (7.82) | 0.00 (0.00) |
| Changing the volume | Quickshell software | 1.24 (1.24) | 1.70 (1.70) | 2.94 (2.94) | 0.00 (0.00) | 0.49 (0.49) | 60.3 (60.3) | 0.00 (0.00) |
| Clicking in the calculator | bloodshell --cpu | 1.41 (1.41) | 3.08 (3.08) | 4.49 (4.49) | 0.00 (0.00) | 1.00 (1.00) | 8.51 (8.51) | 0.00 (0.00) |
| Clicking in the calculator | Quickshell software | 4.49 (4.49) | 4.84 (4.84) | 9.34 (9.34) | 0.00 (0.00) | 1.48 (1.48) | 79.9 (79.9) | 0.00 (0.00) |
| Scrolling the clipboard | bloodshell --cpu | 3.84 (3.84) | 8.10 (8.10) | 11.9 (11.9) | 0.00 (0.00) | 1.77 (1.77) | 8.27 (8.27) | 0.00 (0.00) |
| Scrolling the clipboard | Quickshell software | 13.9 (13.9) | 8.69 (8.69) | 22.6 (22.6) | 0.00 (0.00) | 2.99 (2.99) | 80.4 (80.4) | 0.00 (0.00) |
| Marking a region of the screen | bloodshell --cpu | 3.36 (3.36) | 8.21 (8.21) | 11.6 (11.6) | 0.00 (0.00) | 7.00 (7.00) | 11.8 (11.8) | 0.00 (0.00) |
| Marking a region of the screen | Quickshell software | 33.4 (33.4) | 12.8 (12.8) | 46.3 (46.3) | 0.00 (0.00) | 9.75 (9.75) | 84.0 (84.0) | 0.00 (0.00) |
| 20 notifications in a row | bloodshell --cpu | 2.32 (2.32) | 2.59 (2.59) | 4.91 (4.91) | 0.00 (0.00) | 1.02 (1.02) | 4.31 (4.31) | 0.00 (0.00) |
| 20 notifications in a row | Quickshell software | 3.45 (3.45) | 3.15 (3.15) | 6.60 (6.60) | 0.00 (0.00) | 0.70 (0.70) | 88.0 (88.0) | 0.00 (0.00) |
| Two monitors, idle | bloodshell --cpu | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 4.13 (4.13) | 0.00 (0.00) |
| Two monitors, idle | Quickshell software | 0.08 (0.08) | 0.10 (0.10) | 0.19 (0.19) | 0.00 (0.00) | 0.03 (0.03) | 60.6 (60.6) | 0.00 (0.00) |
| Two monitors, 10 changes per second | bloodshell --cpu | 1.88 (1.88) | 1.73 (1.73) | 3.60 (3.60) | 0.00 (0.00) | 0.40 (0.40) | 7.91 (7.91) | 0.00 (0.00) |
| Two monitors, 10 changes per second | Quickshell software | 1.85 (1.85) | 1.28 (1.28) | 3.13 (3.13) | 0.00 (0.00) | 0.41 (0.41) | 60.7 (60.7) | 0.00 (0.00) |

![Time to open each menu](benchmarks/cpu-menus-1.25.svg)

<details><summary>Each menu, in ms, and what is inside</summary>

| Menu | With | bloodshell --cpu | Quickshell software |
| --- | --- | --- | --- |
| control center | click | 17.1 (17.1) | 33.3 (33.3) |
| control center | shortcut | 17.9 (17.9) | 50.4 (50.4) |
| notifications | click | 16.7 (16.7) | 33.5 (33.5) |
| notifications | shortcut | 16.9 (16.9) | 49.3 (49.3) |
| power | click | 17.0 (17.0) | 33.8 (33.8) |
| power | shortcut | 17.7 (17.7) | 50.1 (50.1) |
| calculator | click | 16.9 (16.9) | 34.0 (34.0) |
| calculator | shortcut | 16.8 (16.8) | 67.0 (67.0) |
| clipboard | click | 17.1 (17.1) | 33.4 (33.4) |
| clipboard | shortcut | 17.0 (17.0) | 66.6 (66.6) |
| network | click | 18.7 (18.7) | 33.7 (33.7) |
| network | shortcut | 16.6 (16.6) | 66.7 (66.7) |
| sound | click | 17.4 (17.4) | 33.7 (33.7) |
| sound | shortcut | 16.8 (16.8) | 50.7 (50.7) |
| bluetooth | click | 17.1 (17.1) | 33.6 (33.6) |
| bluetooth | shortcut | 16.7 (16.7) | 67.0 (67.0) |
| energy | click | 16.8 (16.8) | 34.3 (34.3) |
| energy | shortcut | 16.7 (16.7) | 66.1 (66.1) |
| system | click | 16.9 (16.9) | 33.4 (33.4) |
| system | shortcut | 16.9 (16.9) | 66.9 (66.9) |
| media | click | 16.9 (16.9) | 33.0 (33.0) |
| media | shortcut | 15.3 (15.3) | 50.1 (50.1) |
| calendar | click | 17.0 (17.0) | 33.3 (33.3) |
| calendar | shortcut | 16.8 (16.8) | 66.9 (66.9) |

| Inside | bloodshell --cpu | Quickshell software |
| --- | --- | --- |
| Private memory, MB | 3.19 | 43.8 |
| Threads | 1.00 | 7.00 |
| Libraries loaded | 28.0 | 110 |
| Processes started | 0.00 | 0.00 |
| Wakeups/s | 0.00 | 0.00 |
| Wakeups/s, 10 changes per second | 49.0 | 146 |
| Wakeups/s, marking a region | 167 | 1,987 |
| Idle, frames/s | 0.00 | 0.00 |
| Idle, pixels/s | 0 | 0 |
| 10 changes per second, frames/s | 10.0 | 10.0 |
| 10 changes per second, pixels/s | 74,176 | 729,600 |
| Music, frames/s | 1.00 | 0.80 |
| Music, pixels/s | 4,224 | 58,368 |

</details>

## Drawing with the graphics card

bloodshell against Quickshell OpenGL and, separately, Quickshell Vulkan.

### Drawing with the graphics card: scale 1.25

| Measure | Goal | bloodshell | Quickshell OpenGL | Met | Quickshell Vulkan | Met |
| --- | --- | --- | --- | --- | --- | --- |
| Memory (PSS) | 4× less | 5.41 MB | 104 MB, 19.2× less | yes | 104 MB, 19.2× less | yes |
| Startup | 3× less | 49.7 ms | 150 ms, 3.0× less | yes | 133 ms, 2.7× less | **no** |
| CPU of the bar, 10 changes/s | 3× less | 1.75% | 2.34%, 1.3× less | **no** | 1.99%, 1.1× less | **no** |
| Idle CPU of the bar | under 0.3% | 0.00% | 0.00% | yes | 0.00% | yes |
| Open a menu with click, p95 | 30 ms or less, and less than Quickshell | 18.6 ms | 66.7 ms, 3.6× less | yes | 50.3 ms, 2.7× less | yes |
| Open a menu with shortcut, p95 | 30 ms or less, and less than Quickshell | 18.4 ms | 83.6 ms, 4.5× less | yes | 83.8 ms, 4.5× less | yes |

In milliseconds: median and, in parentheses, p95.

| ms | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- |
| Startup | 49.7 (66.8) | 150 (183) | 133 (133) |
| From a workspace change to the bar | 16.8 (17.6) | 16.7 (17.3) | 16.7 (17.3) |
| From saving the config to the bar | 30.5 (32.5) | 87.6 (93.1) | 104 (109) |
| Open a menu with click | 16.8 (18.6) | 49.7 (66.7) | 49.6 (50.3) |
| Open a menu with shortcut | 16.9 (18.4) | 66.8 (83.6) | 58.1 (83.8) |

![CPU of the bar and of Hyprland in each scenario](benchmarks/gpu-use-1.25.svg)

![Use of the graphics card by the bar and by Hyprland](benchmarks/gpu-card-1.25.svg)

Median of the runs and, in parentheses, p95. CPU is a percentage of one core; card, of the time.

| Scenario | Program | CPU of the bar, % | CPU of Hyprland, % | CPU of both, % | Card, bar, % | Card, Hyprland, % | PSS, MB | Memory of the card, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Idle | bloodshell | 0.00 (0.00) | 0.01 (0.01) | 0.01 (0.01) | 0.00 (0.00) | 0.00 (0.00) | 5.41 (5.41) | 27.5 (27.5) |
| Idle | Quickshell OpenGL | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 104 (104) | 20.4 (20.4) |
| Idle | Quickshell Vulkan | 0.00 (0.00) | 0.01 (0.01) | 0.01 (0.01) | 0.00 (0.00) | 0.00 (0.00) | 104 (104) | 104 (104) |
| 10 changes per second | bloodshell | 1.75 (1.75) | 1.16 (1.16) | 2.91 (2.91) | 0.13 (0.13) | 0.20 (0.20) | 13.4 (13.4) | 27.5 (27.5) |
| 10 changes per second | Quickshell OpenGL | 2.34 (2.34) | 0.96 (0.96) | 3.30 (3.30) | 0.19 (0.19) | 0.20 (0.20) | 102 (102) | 17.5 (17.5) |
| 10 changes per second | Quickshell Vulkan | 1.99 (1.99) | 1.09 (1.09) | 3.08 (3.08) | 0.16 (0.16) | 0.20 (0.20) | 104 (104) | 104 (104) |
| 60 changes per second | bloodshell | 7.97 (7.97) | 5.01 (5.01) | 13.0 (13.0) | 0.74 (0.74) | 1.21 (1.21) | 13.4 (13.4) | 27.5 (27.5) |
| 60 changes per second | Quickshell OpenGL | 8.67 (8.67) | 3.38 (3.38) | 12.1 (12.1) | 1.15 (1.15) | 1.18 (1.18) | 101 (101) | 17.8 (17.8) |
| 60 changes per second | Quickshell Vulkan | 9.17 (9.17) | 4.33 (4.33) | 13.5 (13.5) | 0.92 (0.92) | 1.19 (1.19) | 103 (103) | 104 (104) |
| Music | bloodshell | 0.12 (0.12) | 0.13 (0.13) | 0.25 (0.25) | 0.01 (0.01) | 0.02 (0.02) | 13.6 (13.6) | 27.5 (27.5) |
| Music | Quickshell OpenGL | 0.28 (0.28) | 0.14 (0.14) | 0.42 (0.42) | 0.02 (0.02) | 0.02 (0.02) | 101 (101) | 19.7 (19.7) |
| Music | Quickshell Vulkan | 0.27 (0.27) | 0.19 (0.19) | 0.45 (0.45) | 0.02 (0.02) | 0.02 (0.02) | 104 (104) | 104 (104) |
| Pointer along the bar | bloodshell | 0.68 (0.68) | 5.97 (5.97) | 6.65 (6.65) | 0.08 (0.08) | 1.35 (1.35) | 13.6 (13.6) | 27.5 (27.5) |
| Pointer along the bar | Quickshell OpenGL | 2.81 (2.81) | 5.07 (5.07) | 7.89 (7.89) | 0.18 (0.18) | 1.31 (1.31) | 101 (101) | 20.1 (20.1) |
| Pointer along the bar | Quickshell Vulkan | 2.00 (2.00) | 5.70 (5.70) | 7.70 (7.70) | 0.13 (0.13) | 1.32 (1.32) | 104 (104) | 104 (104) |
| Changing the volume | bloodshell | 0.99 (0.99) | 2.12 (2.12) | 3.12 (3.12) | 0.12 (0.12) | 0.49 (0.49) | 14.0 (14.0) | 27.8 (27.8) |
| Changing the volume | Quickshell OpenGL | 2.86 (2.86) | 1.85 (1.85) | 4.71 (4.71) | 0.28 (0.28) | 0.56 (0.56) | 114 (114) | 33.3 (33.3) |
| Changing the volume | Quickshell Vulkan | 2.14 (2.14) | 1.98 (1.98) | 4.12 (4.12) | 0.21 (0.21) | 0.55 (0.55) | 109 (109) | 202 (202) |
| Clicking in the calculator | bloodshell | 2.04 (2.04) | 3.98 (3.98) | 6.03 (6.03) | 0.21 (0.21) | 0.96 (0.96) | 13.5 (13.5) | 30.1 (30.1) |
| Clicking in the calculator | Quickshell OpenGL | 3.79 (3.79) | 3.87 (3.87) | 7.66 (7.66) | 0.48 (0.48) | 1.25 (1.25) | 110 (110) | 40.4 (40.4) |
| Clicking in the calculator | Quickshell Vulkan | 3.56 (3.56) | 3.96 (3.96) | 7.52 (7.52) | 0.40 (0.40) | 1.25 (1.25) | 109 (109) | 210 (210) |
| Scrolling the clipboard | bloodshell | 3.75 (3.75) | 4.95 (4.95) | 8.70 (8.70) | 0.93 (0.93) | 1.47 (1.47) | 13.7 (13.7) | 35.5 (35.5) |
| Scrolling the clipboard | Quickshell OpenGL | 8.58 (8.58) | 5.02 (5.02) | 13.6 (13.6) | 2.09 (2.09) | 2.32 (2.32) | 113 (113) | 42.9 (42.9) |
| Scrolling the clipboard | Quickshell Vulkan | 7.26 (7.26) | 5.10 (5.10) | 12.4 (12.4) | 1.43 (1.43) | 2.30 (2.30) | 110 (110) | 208 (208) |
| Marking a region of the screen | bloodshell | 4.54 (4.54) | 6.12 (6.12) | 10.7 (10.7) | 1.05 (1.05) | 6.25 (6.25) | 13.2 (13.2) | 59.5 (59.5) |
| Marking a region of the screen | Quickshell OpenGL | 6.27 (6.27) | 5.69 (5.69) | 12.0 (12.0) | 3.19 (3.19) | 6.40 (6.40) | 113 (113) | 70.8 (70.8) |
| Marking a region of the screen | Quickshell Vulkan | 6.04 (6.04) | 6.29 (6.29) | 12.3 (12.3) | 3.22 (3.22) | 6.43 (6.43) | 109 (109) | 240 (240) |
| 20 notifications in a row | bloodshell | 2.02 (2.02) | 2.06 (2.06) | 4.08 (4.08) | 0.41 (0.41) | 0.73 (0.73) | 6.14 (6.14) | 29.5 (29.5) |
| 20 notifications in a row | Quickshell OpenGL | 2.88 (2.88) | 1.25 (1.25) | 4.12 (4.12) | 0.80 (0.80) | 0.63 (0.63) | 121 (121) | 34.4 (34.4) |
| 20 notifications in a row | Quickshell Vulkan | 2.73 (2.73) | 1.73 (1.73) | 4.46 (4.46) | 0.43 (0.43) | 0.63 (0.63) | 115 (115) | 104 (104) |
| Two monitors, idle | bloodshell | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 5.25 (5.25) | 28.2 (28.2) |
| Two monitors, idle | Quickshell OpenGL | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 112 (112) | 35.2 (35.2) |
| Two monitors, idle | Quickshell Vulkan | 0.00 (0.00) | 0.03 (0.03) | 0.03 (0.03) | 0.00 (0.00) | 0.00 (0.00) | 109 (109) | 202 (202) |
| Two monitors, 10 changes per second | bloodshell | 2.76 (2.76) | 1.75 (1.75) | 4.51 (4.51) | 0.21 (0.21) | 0.36 (0.36) | 13.7 (13.7) | 28.2 (28.2) |
| Two monitors, 10 changes per second | Quickshell OpenGL | 3.55 (3.55) | 1.36 (1.36) | 4.92 (4.92) | 0.38 (0.38) | 0.36 (0.36) | 111 (111) | 29.6 (29.6) |
| Two monitors, 10 changes per second | Quickshell Vulkan | 3.14 (3.14) | 1.52 (1.52) | 4.67 (4.67) | 0.32 (0.32) | 0.35 (0.35) | 109 (109) | 202 (202) |

![Time to open each menu](benchmarks/gpu-menus-1.25.svg)

<details><summary>Each menu, in ms, and what is inside</summary>

| Menu | With | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- | --- |
| control center | click | 16.7 (16.7) | 66.1 (66.1) | 49.7 (49.7) |
| control center | shortcut | 17.0 (17.0) | 50.7 (50.7) | 66.4 (66.4) |
| notifications | click | 17.1 (17.1) | 49.3 (49.3) | 49.8 (49.8) |
| notifications | shortcut | 16.9 (16.9) | 83.3 (83.3) | 49.3 (49.3) |
| power | click | 16.7 (16.7) | 49.2 (49.2) | 49.3 (49.3) |
| power | shortcut | 16.7 (16.7) | 66.7 (66.7) | 49.9 (49.9) |
| calculator | click | 16.6 (16.6) | 49.5 (49.5) | 50.3 (50.3) |
| calculator | shortcut | 16.7 (16.7) | 66.8 (66.8) | 83.8 (83.8) |
| clipboard | click | 17.4 (17.4) | 66.7 (66.7) | 50.1 (50.1) |
| clipboard | shortcut | 17.0 (17.0) | 49.3 (49.3) | 66.3 (66.3) |
| network | click | 16.5 (16.5) | 49.8 (49.8) | 33.5 (33.5) |
| network | shortcut | 16.8 (16.8) | 49.6 (49.6) | 33.0 (33.0) |
| sound | click | 18.6 (18.6) | 49.6 (49.6) | 50.2 (50.2) |
| sound | shortcut | 16.8 (16.8) | 83.6 (83.6) | 66.3 (66.3) |
| bluetooth | click | 17.3 (17.3) | 49.2 (49.2) | 34.8 (34.8) |
| bluetooth | shortcut | 17.5 (17.5) | 83.0 (83.0) | 50.1 (50.1) |
| energy | click | 16.8 (16.8) | 49.8 (49.8) | 33.2 (33.2) |
| energy | shortcut | 17.4 (17.4) | 67.2 (67.2) | 49.8 (49.8) |
| system | click | 16.8 (16.8) | 49.6 (49.6) | 49.5 (49.5) |
| system | shortcut | 16.8 (16.8) | 66.3 (66.3) | 67.2 (67.2) |
| media | click | 17.0 (17.0) | 50.1 (50.1) | 32.7 (32.7) |
| media | shortcut | 18.4 (18.4) | 66.0 (66.0) | 49.8 (49.8) |
| calendar | click | 16.8 (16.8) | 49.9 (49.9) | 49.7 (49.7) |
| calendar | shortcut | 16.5 (16.5) | 83.2 (83.2) | 66.1 (66.1) |

| Inside | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- |
| Private memory, MB | 5.39 | 77.8 | 83.7 |
| Threads | 4.00 | 14.0 | 13.0 |
| Libraries loaded | 49.0 | 132 | 125 |
| Processes started | 0.00 | 0.00 | 0.00 |
| Wakeups/s | 0.00 | 0.00 | 0.00 |
| Wakeups/s, 10 changes per second | 48.4 | 214 | 186 |
| Wakeups/s, marking a region | 174 | 1,246 | 1,055 |
| Idle, frames/s | 0.00 | 0.00 | 0.00 |
| Idle, pixels/s | 0 | 0 | 0 |
| 10 changes per second, frames/s | 10.0 | 10.0 | 10.0 |
| 10 changes per second, pixels/s | 74,176 | 729,600 | 729,600 |
| Music, frames/s | 1.00 | 0.80 | 0.80 |
| Music, pixels/s | 4,224 | 58,368 | 58,368 |

</details>

## Without touching anything

What each one does when installed: both draw with the graphics card.

| Scale | Measure | bloodshell | Quickshell OpenGL | bloodshell uses |
| --- | --- | --- | --- | --- |
| 1.25 | Idle: CPU of the bar | 0.00% | 0.00% |  |
| 1.25 | Idle: CPU of Hyprland | 0.01% | 0.02% | 1.9× less |
| 1.25 | Idle: CPU of both | 0.01% | 0.02% | 1.9× less |
| 1.25 | Idle: Card, bar | 0.00% | 0.00% |  |
| 1.25 | Idle: Card, Hyprland | 0.00% | 0.00% |  |
| 1.25 | Idle: PSS | 5.41 MB | 104 MB | 19.2× less |
| 1.25 | Idle: Memory of the card | 27.5 MB | 20.4 MB | 1.4× more |
| 1.25 | 10 changes per second: CPU of the bar | 1.75% | 2.34% | 1.3× less |
| 1.25 | 10 changes per second: CPU of Hyprland | 1.16% | 0.96% | 1.2× more |
| 1.25 | 10 changes per second: CPU of both | 2.91% | 3.30% | 1.1× less |
| 1.25 | 10 changes per second: Card, bar | 0.13% | 0.19% | 1.5× less |
| 1.25 | 10 changes per second: Card, Hyprland | 0.20% | 0.20% |  |
| 1.25 | 10 changes per second: PSS | 13.4 MB | 102 MB | 7.6× less |
| 1.25 | 10 changes per second: Memory of the card | 27.5 MB | 17.5 MB | 1.6× more |
| 1.25 | Marking a region of the screen: CPU of the bar | 4.54% | 6.27% | 1.4× less |
| 1.25 | Marking a region of the screen: CPU of Hyprland | 6.12% | 5.69% | 1.1× more |
| 1.25 | Marking a region of the screen: CPU of both | 10.7% | 12.0% | 1.1× less |
| 1.25 | Marking a region of the screen: Card, bar | 1.05% | 3.19% | 3.0× less |
| 1.25 | Marking a region of the screen: Card, Hyprland | 6.25% | 6.40% | about equal |
| 1.25 | Marking a region of the screen: Memory of the card | 59.5 MB | 70.8 MB | 1.2× less |
| 1.25 | Startup | 49.7 ms | 150 ms | 3.0× less |
| 1.25 | From a workspace change to the bar | 16.8 ms | 16.7 ms | about equal |
| 1.25 | From saving the config to the bar | 30.5 ms | 87.6 ms | 2.9× less |
| 1.25 | Open a menu with click | 16.8 ms | 49.7 ms | 3.0× less |
| 1.25 | Open a menu with shortcut | 16.9 ms | 66.8 ms | 4.0× less |

## Clients of the card that closed

In these scenarios some client of the card closed while measuring. It is looked at four times per second, so up to the last quarter of a second of each one is not counted: Quickshell Vulkan, 20 notifications in a row.

<!-- /data -->

## Summary

At scale 1.25 inside Hyprland on an Intel Arc (bare-metal Vulkan 1.1 default):

- **Memory:** `6.96 MB` idle PSS (`6.74 MB` private), **14.9× less** than Quickshell OpenGL and Quickshell Vulkan (`104 MB`). Card GTT is `27.5 MB` at rest (3.8× less than Quickshell Vulkan's `104 MB`; Quickshell OpenGL holds `20.4 MB` on the card while using `104 MB` PSS).
- **Latency:** `49.7 ms` startup (**3.0× faster** than Quickshell OpenGL, **2.7×** than Vulkan), `37.6 ms` config reload (**2.3×** / **2.8× faster**), `16.7 ms` workspace reaction (one 60 Hz frame, matching Quickshell), and **all 24 menu openings** (12 menus by click and shortcut) land in one 60 Hz frame (`16.3`–`17.6 ms`, **4.8× faster** p95 shortcut than Quickshell's `83.6 ms`).
- **Active load (bar + Hyprland):** lower combined CPU and bar GPU across every interactive workload — `2.31%` vs `3.30%` CPU at 10 workspace changes/s, `9.07%` vs `12.1%` / `13.5%` at 60 changes/s, `5.96%` vs `7.89%` on pointer hover, `7.47%` vs `13.6%` scrolling the clipboard, `9.47%` vs `12.0%` marking a region (`1.02%` vs `3.19%` bar GPU, **3.1× less**), and `3.50%` vs `4.12%` / `4.46%` on 20 notifications.
- **`--cpu` vs Quickshell software:** `7.41 MB` vs `60.2 MB` PSS (**8.1× less**), `33.3 ms` vs `116 ms` startup (**3.5× faster**), `16.9–17.0 ms` menu opens (**2.0×–3.9× faster**), and `9.74%` vs `46.3%` combined CPU marking a region (**4.8× less**).
