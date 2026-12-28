# Benchmarks

This page covers the [local suite](#local-benchmarks-size-memory-and-micro) (binary size, detailed `smaps`/GTT memory
breakdown and compositor-free microbenchmarks), the [everyday bar](#everyday-bar) A/B history, and the
[Quickshell comparison](#quickshell-comparison) inside Hyprland with the bare-metal Vulkan 1.1 default.

## Local benchmarks (size, memory and micro)

Measured on December 28, 2026 on Intel Core Ultra 9 288V (Intel Arc, Arch Linux, Hyprland, release build with `--lto full`).
Run any of these against two builds with `bench/compare.py BEFORE AFTER --only size,micro,mem`.

### Binary size (`bench/size.py`)

| Part | Bytes | KiB | Share |
| --- | ---: | ---: | ---: |
| File (`build/bloodshell`) | 4,728,432 | 4,617.6 | 100.0% |
| `.text` | 3,669,209 | 3,583.2 | 77.6% |
| `.rodata` | 845,700 | 825.9 | 17.9% |
| `.blood_blame` | 135,313 | 132.1 | 2.9% |
| `.data.rel.ro` + `.eh_frame` + `.data` | 52,988 | 51.7 | 1.1% |
| `.bss` | 214,168 | 209.1 | in memory |

### Detailed memory breakdown (`bench/mem.py`)

Median of two rounds inside Hyprland with the fake desktop (`bench/config`): idle after `rest()`, peak across six menus
(`control`, `notifications`, `network`, `sound`, `system`, `calendar`), and back at rest (`after`).

| KB | Vulkan (default) idle | Vulkan peak | Vulkan after | `--cpu` idle | `--cpu` peak | `--cpu` after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PSS | 7,475 | 27,320 | 7,536 | 7,648 | 9,263 | 7,778 |
| Private dirty | 4,498 | 5,408 | 4,630 | 2,392 | 3,304 | 2,522 |
| PSS binary code + rodata + data | 2,786 | 4,270 | 2,746 | 4,362 | 4,362 | 4,362 |
| PSS heap | 2,390 | 3,232 | 2,502 | 1,456 | 2,304 | 1,550 |
| PSS graphics drivers | 568 | 17,386 | 568 | 0 | 0 | 0 |
| Card GTT (`fdinfo`) | 38,408 | 40,936 | 38,408 | 0 | 0 | 0 |
| Lua VM | 462 | 716 | 468 | 462 | 716 | 468 |
| Glyphs and lines | 10 | 37 | 37 | 9 | 37 | 37 |

### Compositor-free microbenchmarks (`bench/micro.py`)

20 rounds at `1920x1080` (`check` = Lua parse/eval/check; `paint` = full `bloodshell shot` render):

| Case | Median ms | p95 ms | Min ms | Max ms | CPU ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| `startup_check/check` | 2.62 | 2.73 | 2.54 | 2.74 | 2.39 |
| `startup_check/paint` | 13.39 | 14.46 | 12.92 | 14.68 | 13.13 |
| `large_tree/check` | 12.28 | 15.50 | 11.85 | 15.99 | 12.05 |
| `large_tree/paint` | 32.26 | 33.84 | 30.96 | 33.93 | 31.91 |
| `text_heavy/check` | 20.04 | 20.64 | 19.37 | 20.69 | 19.75 |
| `text_heavy/paint` | 63.44 | 64.78 | 61.08 | 65.64 | 63.04 |
| `effects_heavy/check` | 4.29 | 4.38 | 4.06 | 4.38 | 4.09 |
| `effects_heavy/paint` | 72.08 | 73.85 | 69.71 | 74.55 | 71.58 |

## Everyday bar

### Memory without the driver

On December 26, 2026 we compared `bloodshell run` without options at `aaa04f3` and after making it
[load the graphics driver only when a window needs it](decisions.md#the-graphics-driver-is-loaded-only-when-a-window-needs-it).
Three alternating rounds of four seconds in headless Sway at scale 1.25, on the machine of the next sections but without
pinning the process to a core. The [raw samples](../bench/results/bar/2026-12-26-memory.jsonl) also have ten startups per build.

Each cell shows before → after. All loads are percentages.

| Activity | Bar GPU | Compositor GPU | Combined GPU | Bar CPU | Combined CPU | Frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle | 0.000 → 0.000 | 0.000 → 0.000 | 0.000 → 0.000 | 0.033 → 0.064 | 0.033 → 0.064 | 0 → 0 |
| Pointer | 0.000 → 0.000 | 0.525 → 0.535 | 0.525 → 0.535 | 1.028 → 1.014 | 4.035 → 4.356 | 110 → 110 |
| Music | 0.000 → 0.000 | 0.019 → 0.019 | 0.019 → 0.019 | 0.176 → 0.124 | 0.309 → 0.245 | 6 → 6 |
| 10 changes/s | 0.000 → 0.000 | 0.742 → 0.750 | 0.742 → 0.750 | 2.267 → 2.511 | 4.756 → 5.267 | 248 → 248 |
| 60 changes/s | 0.000 → 0.000 | 0.726 → 0.731 | 0.726 → 0.731 | 6.890 → 6.233 | 9.416 → 8.467 | 248 → 248 |

| Measure | Before | After |
| --- | ---: | ---: |
| Startup, ms | 63.9 | 48.8 |
| Idle PSS, MB | 53.2 | 8.8 |
| Idle GPU memory, MB | 5.4 | 0.0 |

**Idle memory fell 83% and startup 24%.** GPU load stayed within 2%. The bar's CPU went up in one activity and down in others by
similar amounts, which is how much it varies between rounds without pinning. The buffers of the bar, 0.6 MB, used to belong
to the driver and did not appear in the PSS. Now they do.

### The new default

On December 26, 2026 we compared what `bloodshell run` does without options, before and after making the graphics card
the default. Before is `38393b3`, which drew with the CPU into shared memory. After paints the bar on the CPU into
buffers that the compositor's GPU reads directly. The method, machine and columns are those of the
[next section](#gpu-load-of-the-bar-and-compositor): three alternating rounds of three seconds.
The [raw samples](../bench/results/bar/2026-12-26-default.jsonl) also have ten startups per build.

Each cell shows before → after. All loads are percentages.

| Activity | Bar GPU | Compositor GPU | Combined GPU | Bar CPU | Combined CPU | Frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle | 0.000 → 0.000 | 0.000 → 0.000 | 0.000 → 0.000 | 0.039 → 0.025 | 0.039 → 0.025 | 0 → 0 |
| Pointer | 0.000 → 0.000 | 0.991 → 0.675 | 0.991 → 0.675 | 1.472 → 1.821 | 5.820 → 5.659 | 108 → 106 |
| Music | 0.000 → 0.000 | 0.027 → 0.016 | 0.027 → 0.016 | 0.151 → 0.130 | 0.280 → 0.222 | 4 → 4 |
| 10 changes/s | 0.000 → 0.000 | 1.378 → 0.728 | 1.378 → 0.728 | 2.669 → 2.848 | 6.331 → 6.263 | 186 → 185 |
| 60 changes/s | 0.000 → 0.000 | 1.387 → 0.720 | 1.387 → 0.720 | 6.973 → 6.198 | 9.852 → 8.495 | 186 → 187 |

| Measure | Before | After |
| --- | ---: | ---: |
| Startup, ms | 48.4 | 68.6 |
| Idle PSS, MB | 18.0 | 52.3 |
| Idle GPU memory, MB | 0.0 | 5.4 |

**Combined GPU load fell 32% with the pointer, 41% with music and 47 to 48% with workspace changes.** The bar did no GPU
work in either build. The saving is in Sway, which no longer copies shared memory to the card. Combined CPU was lower in
the median of every activity. At 10 changes/s the difference was 1%, and the bar alone used more CPU there and with the pointer.

**The cost is memory and startup.** Loading the driver takes the bar from 18.0 to 52.3 MB of PSS and adds 20 ms to the
startup. `bloodshell run --cpu` keeps the earlier behavior. That cost has since [gone away](#memory-without-the-driver).

### GPU load of the bar and compositor

On December 26, 2026 we rotated three `--gpu` builds through the same five activities.
The reference is `a412145`, the previous build is `cf451e9` and the new renderer is `cd7a291`.
Each binary ran once in each position. The [raw samples](../bench/results/bar/2026-12-26-direct.jsonl)
include the driver, buffer path, memory, frame counts and DRM counters for both processes.

The new build [paints the bar on the CPU](decisions.md#thin-bars-can-share-linear-gpu-buffers-with-the-compositor)
and shares linear dma-bufs with Sway. This avoids submitting a separate GL job for each small update.
The GPU still composites the bar. The combined columns sum the two readings **within each sample**
before taking the median. GPU figures sum DRM engine busy percentages, a measure of work attributed
to these clients. They do not measure watts or whole-device utilization. CPU is a percentage of one core.

Each cell shows reference → before → after. All loads are percentages.

| Activity | Bar GPU | Compositor GPU | Combined GPU | Bar CPU | Combined CPU | Frames |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle | 0.000 → 0.000 → 0.000 | 0.000 → 0.000 → 0.000 | 0.000 → 0.000 → 0.000 | 0.041 → 0.051 → 0.031 | 0.041 → 0.051 → 0.031 | 0 → 0 → 0 |
| Pointer | 0.412 → 0.426 → 0.000 | 0.656 → 0.668 → 0.678 | 1.068 → 1.094 → 0.678 | 2.053 → 2.281 → 1.668 | 6.304 → 6.579 → 5.487 | 109 → 107 → 107 |
| Music | 0.016 → 0.016 → 0.000 | 0.015 → 0.016 → 0.020 | 0.030 → 0.032 → 0.020 | 0.180 → 0.171 → 0.160 | 0.271 → 0.256 → 0.277 | 4 → 4 → 5 |
| 10 changes/s | 0.747 → 0.761 → 0.000 | 0.682 → 0.712 → 0.726 | 1.430 → 1.473 → 0.726 | 4.838 → 3.322 → 2.819 | 7.087 → 6.169 → 6.352 | 187 → 186 → 184 |
| 60 changes/s | 0.768 → 0.755 → 0.000 | 0.686 → 0.690 → 0.709 | 1.454 → 1.444 → 0.709 | 9.803 → 6.649 → 7.339 | 11.417 → 8.851 → 10.101 | 188 → 188 → 186 |

**Combined GPU load fell in all four active scenarios** against both earlier versions. Compared with
`cf451e9`, the median fell by about 51% at both workspace rates and 38% for pointer movement and music.
The absolute difference during playback was small (0.012 percentage points). All builds stayed idle
without repainting. The new renderer used direct buffers in all 15 samples.

The tradeoff was higher CPU use in some scenarios. At 60 workspace changes/s the bar and compositor
together rose from 8.85% to 10.10% of one core. At 10 changes/s they rose from 6.17% to 6.35%.
The new build submitted two fewer frames in three seconds at both rates. The frame scheduler and
animation durations are unchanged. The pointer test used less CPU and submitted the same number of frames.

Each sample lasted three seconds after warmup. The shell and its children ran on core 2 of an Intel Core
Ultra 9 288V with Intel Arc graphics. Headless Sway 1.12 used GLES2 at 1920×1200 and scale 1.25.
DotFiles-V4 at `929caf7` ran against [simulated services and workspace events](../bench/world).
These results apply to the bar. Windows that still use GL and other drivers can behave differently.

### Workspace changes with GPU drawing

On December 26, 2026 we compared `a412145` → `4eac8e6` on an Intel Core Ultra 9 288V with Intel Arc graphics.
The bar ran the full DotFiles-V4 config at `929caf7` under headless Sway 1.12, GLES2, 1920×1200, scale 1.25.
The [test desktop](../bench/world) simulated Hyprland workspace events, devices and playback.
These figures measure changes in the bar, excluding window movement and desktop effects.

**With `--gpu`, workspace changes used 12% less CPU at 10 changes/s and 16% less at 60 changes/s.**
Both builds submitted a median of 188 frames in three seconds at each rate. Including Sway, median CPU use
went from 4.40% to 4.08% of one core at 10 changes/s and from 9.05% to 8.11% at 60.
GPU busy time fell by 0.018 percentage points at 60 changes/s but rose by 0.025 at 10 and 0.029 during
pointer movement. CPU drawing also used less CPU for both workspace rates, slightly more for pointer and music.
Short samples of light activity are sensitive to service updates and clock ticks.

Each cell shows the median **before → after** over three alternating rounds of three seconds after warmup.
CPU includes the shell and its children pinned to core 2. GPU busy time comes from the shell's DRM clients.
The [raw samples](../bench/results/bar/2026-12-26-workspaces.jsonl) include Sway separately. Frames count
Wayland submissions. Pixels include repairs to older GPU buffers. The pointer moved 60 times per second.

**GPU drawing**

| Activity | CPU, % of one core | GPU busy, % | Layouts | Frames | Pixels repainted |
| --- | ---: | ---: | ---: | ---: | ---: |
| Idle | 0.052 → 0.033 | 0.000 → 0.000 | 1 → 0 | 0 → 0 | 0 → 0 |
| Pointer | 1.413 → 1.180 | 0.408 → 0.437 | 0 → 0 | 106 → 108 | 586,520 → 590,116 |
| Music | 0.178 → 0.167 | 0.016 → 0.016 | 3 → 3 | 4 → 4 | 3,080 → 3,080 |
| 10 changes/s | 2.876 → 2.528 | 0.759 → 0.784 | 33 → 33 | 188 → 188 | 573,604 → 569,572 |
| 60 changes/s | 7.417 → 6.248 | 0.776 → 0.758 | 186 → 185 | 188 → 188 | 697,490 → 699,814 |

**CPU drawing**

| Activity | CPU, % of one core | Layouts | Frames | Pixels repainted |
| --- | ---: | ---: | ---: | ---: |
| Idle | 0.024 → 0.023 | 0 → 0 | 0 → 0 | 0 → 0 |
| Pointer | 0.862 → 0.892 | 1 → 0 | 107 → 107 | 382,624 → 382,624 |
| Music | 0.114 → 0.130 | 3 → 3 | 4 → 6 | 560 → 560 |
| 10 changes/s | 2.377 → 2.036 | 33 → 31 | 189 → 188 | 504,520 → 501,324 |
| 60 changes/s | 6.463 → 5.787 | 185 → 187 | 188 → 189 | 484,386 → 487,582 |

A [separate run](../bench/results/bar/2026-12-26-perf.jsonl) counted user-space CPU instructions with
`perf stat` on the shell and its threads. The first two rows give the median count per submitted frame
over three rounds. The last row measures the time from a simulated workspace switch to the first visible
pixel change in the indicator, including compositor scheduling and capture. It uses 20 isolated switches per
build in the first round. It does not time the full animation. Frame counters bracket the `perf` process,
so launching and stopping it can add a frame to the denominator. The new build used about 18% fewer
instructions per frame at both rates. The indicator still took about 33 ms to change.

| GPU drawing | Before | After |
| --- | ---: | ---: |
| 10 changes/s | 618,197 instructions/frame | 507,761 instructions/frame |
| 60 changes/s | 3,084,827 instructions/frame | 2,514,344 instructions/frame |
| Visible change | 32.60 ms | 32.55 ms |

### Earlier bar comparison

On December 26, 2026 we compared `830db31` → `6f99b9f` with the full Lua configuration from DotFiles-V4 at `929caf7`.
Both ran on the same Intel Core Ultra 9 288V with Intel Arc graphics. Headless Sway 1.12 used GLES2 at 1920×1200,
scale 1.25. The [test desktop](../bench/world) provided the same devices, player and simulated Hyprland workspaces.

**Playback showed the clearest improvement.** CPU time fell 55% with GPU drawing and 62% with CPU drawing.
With `--gpu`, the bar woke about 5 times a second instead of 16 while playing. Both builds submitted four frames
in the median sample. Idle samples had no repaints.

**The gains depend on the workload.** During pointer movement the CPU renderer used 21% less CPU. The GPU renderer
avoided 72 layouts but repainted more pixels, with little change in CPU or GPU time. At 10 workspace changes per
second with `--gpu`, median CPU use rose from 3.53% to 3.81% of a core. Individual samples overlapped. At 60 changes
per second, GPU busy time fell by about 5%.

Each cell shows the median **before → after**, three runs per build, alternating the order. Each sample lasted three
seconds after warmup. CPU includes the shell and its children on core 2. GPU busy time comes from the shell's DRM
clients. The [raw data](../bench/results/bar/2026-12-26-arc-sway.jsonl) also include the compositor separately.
Frames count submissions to Wayland. Pixels count what the renderer repainted, including repairs to older GPU buffers.
The pointer traverses the bar at 60 positions per second. The last two rows stress workspace changes.

**GPU drawing**

| Activity | CPU, % of one core | GPU busy, % | Layouts | Frames | Pixels repainted |
| --- | ---: | ---: | ---: | ---: | ---: |
| Idle | 0.038 → 0.027 | 0.000 → 0.000 | 0 → 1 | 0 → 0 | 0 → 0 |
| Pointer | 1.944 → 1.962 | 0.417 → 0.415 | 72 → 0 | 108 → 109 | 450,960 → 596,524 |
| Music | 0.406 → 0.181 | 0.016 → 0.016 | 46 → 3 | 4 → 4 | 10,472 → 3,080 |
| 10 changes/s | 3.525 → 3.811 | 0.775 → 0.754 | 33 → 32 | 187 → 188 | 571,028 → 571,548 |
| 60 changes/s | 7.723 → 7.642 | 0.812 → 0.771 | 183 → 185 | 188 → 187 | 711,590 → 687,334 |

**CPU drawing**

| Activity | CPU, % of one core | Layouts | Frames | Pixels repainted |
| --- | ---: | ---: | ---: | ---: |
| Idle | 0.029 → 0.022 | 0 → 0 | 0 → 0 | 0 → 0 |
| Pointer | 1.600 → 1.262 | 71 → 1 | 106 → 107 | 379,964 → 386,460 |
| Music | 0.336 → 0.128 | 47 → 3 | 4 → 5 | 10,472 → 560 |
| 10 changes/s | 2.627 → 2.407 | 33 → 33 | 186 → 187 | 500,236 → 501,916 |
| 60 changes/s | 6.653 → 6.158 | 186 → 187 | 189 → 189 | 489,060 → 492,420 |

The pointer sample starts with the first sweep after launch. In a [follow-up](../bench/results/bar/2026-12-26-hover.csv)
we kept the GPU bar open for three sweeps per launch, moving the pointer away for half a second between sweeps.
The extra pixels occurred on the first sweep. The next two repainted 447,020–452,932 pixels on the new build
and 451,616–456,344 on the old one. Before the first sweep the new build had submitted two frames and the old
one 13–14. These counters include buffer repairs. A clock tick or a service update can dominate a short idle sample.

For a separate test of large scrolling graphs, see [graph rendering](decisions.md#graphs-with---gpu).

### Repeat the bar comparison

Save a release build of the earlier revision as `build/before`. From the newer revision run the following with
the dependencies below, Sway and Python 3.11 or later. Omit `--core 2` to let the scheduler choose the CPU.

```sh
tools/build.sh
bench/lib/build.sh
BENCH_GPU=1 bench/lib/session.sh 1.25 bench/world/run.sh python3 bench/bar.py \
  ~/DotFiles-V4 build/before build/bloodshell --core 2 --seconds 3 > build/bar.jsonl
python3 bench/bar_report.py build/bar.jsonl
```

To compare what each build does without options, with startup and memory, add `--defaults`:

```sh
BENCH_GPU=1 bench/lib/session.sh 1.25 bench/world/run.sh python3 bench/bar.py \
  ~/DotFiles-V4 build/before build/bloodshell --core 2 --seconds 3 --defaults > build/defaults.jsonl
python3 bench/bar_report.py build/defaults.jsonl
```

To include compositor GPU load, run the GPU mode on its own. Omit `--reference build/reference`
for a two-build comparison. Check the `direct` field in the JSON to see which path the bar used.

```sh
BENCH_GPU=1 bench/lib/session.sh 1.25 bench/world/run.sh python3 bench/bar.py \
  ~/DotFiles-V4 build/before build/bloodshell --reference build/reference --gpu-only --core 2 --seconds 3 > build/direct.jsonl
python3 bench/bar_report.py build/direct.jsonl
```

To collect the separate workspace measurements, install `perf` and Pillow and use a CPU on which the
current user can count instructions. The same report command accepts all four output formats.

```sh
BENCH_GPU=1 bench/lib/session.sh 1.25 bench/world/run.sh python3 bench/bar.py \
  ~/DotFiles-V4 build/before build/bloodshell --core 2 --seconds 3 --workspace-perf > build/perf.jsonl
python3 bench/bar_report.py build/perf.jsonl
```

## Quickshell comparison

### Current default against Quickshell

On December 26, 2026 we compared both as they come: bloodshell at `00d6014`, which now draws with the graphics card, and
Quickshell 0.3.2 with OpenGL, its default. Same DotFiles-V4 at `929caf7`, same Intel Arc, in headless Sway 1.12 with GLES2,
1920×1200, scale 1.25. Three rounds alternating the order, with 5 startups and one run of each scenario per round.
Idle lasted 10 seconds and the rest 5. These are medians. CPU and GPU add the bar and the compositor.

| | bloodshell | Quickshell | bloodshell uses |
| --- | ---: | ---: | ---: |
| Memory at rest (PSS) | 55.0 MB | 165 MB | 3.0× less |
| Startup | 65.1 ms | 239 ms | 3.7× less |
| From a workspace change to the bar | 33.3 ms | 41.4 ms | 1.2× less |
| Open a menu with click | 17.1 ms | 65.7 ms | 3.8× less |
| Open the control center with click | 83.9 ms | 70.2 ms | **1.2× more** |

| Scenario | CPU, bloodshell | CPU, Quickshell | GPU, bloodshell | GPU, Quickshell |
| --- | ---: | ---: | ---: | ---: |
| Idle | 0.05% | 0.81% | 0.00% | 0.10% |
| 10 changes per second | 5.85% | 10.9% | 0.73% | 2.50% |
| 60 changes per second | 10.3% | 13.7% | 0.73% | 2.33% |
| Music | 0.32% | 7.58% | 0.02% | 2.69% |
| Pointer along the bar | 3.93% | 9.31% | 0.52% | 1.94% |
| Changing the volume | 4.44% | 8.09% | 0.40% | 1.89% |
| Clicking in the calculator | 6.46% | 13.7% | 1.74% | 3.45% |
| Scrolling the clipboard | 5.06% | 12.3% | 1.25% | 3.82% |
| Marking a region of the screen | 9.30% | 14.3% | 2.10% | 10.16% |
| 20 notifications in a row | 4.69% | 11.1% | 1.26% | 2.13% |

**Quickshell opened the control center sooner,** with a click and with a shortcut, although the runs overlap. Most of that was
a [slow disk sensor](decisions.md#a-slow-sensor-does-not-hold-up-the-drawing), and then
[Lua and what ran around it](decisions.md#opening-the-control-center-in-one-frame), both fixed after this run.
Now twelve openings of each with a shortcut, alternating both programs, give a median of 17.1 ms against 68.8, and at worst
33.0 against 97.5. The memory and the startup of bloodshell went down later to [8.8 MB and 48.8 ms](#memory-without-the-driver). Sway alone also used a little more CPU with bloodshell in four scenarios, at most 1.3× at 10 changes per second. The sum with the bar was
lower with bloodshell in every scenario. Quickshell Vulkan, two monitors, long use and a real Hyprland were not measured here.
The GPU columns add the medians of each process.

The [raw data](../bench/results/2026-12-26-default-sway.jsonl) produce the full tables with
`python3 bench/report.py bench/results/2026-12-26-default-sway.jsonl`. To repeat a round:

```sh
bench/run --dots ~/DotFiles-V4 --quick --card --scale 1.25 --only startup --only life \
  --program bloodshell-gpu --program quickshell-gl --out build/round.jsonl
```

### Earlier comparison, inside Hyprland

These measurements use bloodshell at `f708f1f`, before thin bars shared GPU buffers, when it drew with the CPU by default.

Both programs show the same content on the same machine, alternating the order. Each drawing backend has its own comparison.

<!-- summary -->
> [!IMPORTANT]
> **Where bloodshell loses**, at scale 1.25, on an Intel Arc and inside Hyprland. These are the ones that repeat in every run
> or that matter for use; [the complete list](#where-bloodshell-loses) is before the tables.
>
> - **Drawing with the CPU: opening two menus with a shortcut.** System takes 83.7 ms against 66.3 of Quickshell software, in
>   every run. The control center, 83.6 against 67.0, although the runs overlap. The other menus open sooner than in Quickshell.
> - **Drawing with the CPU: 20 notifications in a row.** Hyprland uses the card more: 1.85% of the time against 1.38%.
> - **Drawing with the card: 60 changes per second.** The bar uses 10.6% of a core against 9.21% of Quickshell Vulkan. The runs
>   overlap, and against OpenGL it wins.
> - **Drawing with the card: 20 notifications in a row.** Hyprland uses the card 1.52% of the time against 1.17% of both
>   Quickshells, and bloodshell has more memory of the card than Quickshell OpenGL, 37.4 MB against 30.0.
>
> **The run was cut short.** At scale 1.25 there are 20 startups and 5 runs of each scenario. At scale 1 there are only the
> startup and the repainted pixels. **Not measured:** the use and the menus at scale 1, two monitors, reloading, long use, and the
> startup with an empty disk cache, that needs root.
<!-- /summary -->

## How to repeat it

```sh
tools/build.sh
bench/run --hyprland --out bench/results/my-machine.jsonl
bench/report.py bench/results/my-machine.jsonl
```

It measures [bench/config](../bench/config): a desktop of twelve menus written twice, for bloodshell and for Quickshell, that
looks the same in both. The numbers of this page come from another one, the everyday config of the maintainer, that is not in
this repository: they do not compare with yours. `--dots FOLDER` measures any other pair laid out in the same way, and without
Quickshell installed only bloodshell is measured. `report.py --docs` writes the results in this page.

It takes between five and six hours. If it stops, the same command picks up where it left off. `--quick` gives an idea in
half an hour, `--only life` measures one part and `--program bloodshell` one program. On Arch you need:

```sh
sudo pacman -S --needed hyprland grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

To have `report.py --docs` also regenerate the charts: `python-fonttools python-brotli`.

It does not touch the open session or the Quickshell in use: each run starts its own headless compositor, its own D-Bus
buses, its own PipeWire and a fake computer ([bench/world](../bench/world)) with a battery, Wi-Fi, Bluetooth, a media
player and Hyprland workspaces. That way every bar shows the same thing in every run. Its PipeWire only has invented
devices: it never opens the sound card of the machine.

`--hyprland` measures inside a real Hyprland, with its animations off, and needs an open Wayland session with
`xdg_wm_base` 6, such as Hyprland itself. Hyprland does not start without a window, so there is one in the session, empty,
from beginning to end; the monitor that is measured has no screen. The workspaces and the windows that the bars show are
still the invented ones. Without `--hyprland` it uses Sway (`sway` is needed), which draws in software unless `--card` is given.

`--card` and `--hyprland` are about how the **compositor** draws. They are not the `--gpu` and `--cpu` of `bloodshell run`, which are
about how bloodshell draws.

## What is compared

The same everyday configuration, complete: the Quickshell one from the dotfiles, unchanged, and its port to Lua. Drawing with
the processor and drawing with the graphics card spend different things, so each program is only compared with the ones that
draw in the same way:

| Comparison | bloodshell | Against |
| --- | --- | --- |
| Drawing with the CPU | `bloodshell --cpu` | Quickshell software: `QT_QUICK_BACKEND=software`, Qt draws with the CPU and does not load the graphics driver |
| Drawing with the graphics card | `bloodshell` (default, Vulkan 1.1) | Quickshell OpenGL, its default, and Quickshell Vulkan (`QSG_RHI_BACKEND=vulkan`), each one separately |

Each comparison has its own goals, tables and charts, and the scales 1.25 and 1 go apart. There is no overall winner.
At the end there is a short table with what each one does when installed at `f708f1f`, bloodshell with the CPU against Quickshell with
OpenGL: it mixes the two ways of drawing, and that is why it is apart.

In all of them the compositor draws with the graphics card. Before the tables goes everything where bloodshell loses.

## How it is measured

- **Startup.** A separate program watches one pixel of the screen and records when it changes. It does not depend on
  what the bar says. The first round fills everybody's caches and is not counted. With an empty disk cache, the kernel
  forgets before each startup everything it had read.
- **CPU.** CPU time of the process and its children, including the ones that start and exit in the meantime.
- **CPU of the compositor.** Separately, because a program can leave it part of its work: what the bar does not repaint, the
  compositor does not have to compose. The sum is what the machine spends.
- **Use of the graphics card.** The kernel publishes in `/proc/PID/fdinfo` how long each client has kept each engine of the
  card busy: `drm-engine-*` with i915, `drm-cycles-*` and `drm-total-cycles-*` with xe. Each `drm-client-id` is counted
  once, and the engines are added up. It is read every quarter of a second, because with Vulkan each window of
  Quickshell is a client, and the one of a notification is born and dies in between. It is measured for the bar with its children and, apart, for the compositor. It is
  **time busy, not energy**: with little to do the card lowers its clock and the same work takes longer. And it is never
  added to the CPU, because they are different things. Against the clocks of the card itself, that Mesa reads with
  `INTEL_MEASURE`, the kernel gives more: it also counts entering and leaving each batch, 0.1 to 0.3 ms. That weighs more on
  who sends many small batches. What was not measured is a dash and not a zero.
- **Memory of the card.** What the kernel says that its clients have resident. In an integrated card it is the same RAM as the
  PSS and part of it **can be counted in both**, so the two columns are not to be added.
- **Memory.** PSS and private, adding up the children. The scenarios are measured in a row, in the same life: what a menu
  leaves in memory is seen in the next one.
- **10 and 60 changes per second.** The workspace changes, which in both triggers the same animation.
- **From a workspace change to the bar.** From Hyprland announcing it to the pixel changing. On a 60 Hz screen, up to
  16 ms is waiting for the frame, and it is also the smallest step that can be seen.
- **Pointer, calculator, clipboard, region.** A virtual pointer goes back and forth along the bar, clicks the keys of the
  calculator, scrolls 150 copied texts and marks a region of the whole screen, 60 positions per second.
- **Changing the volume.** Five times per second, with its indicator on screen.
- **Menus.** The pointer clicks the pill, or the same command that a shortcut runs is executed. Time is counted until the
  first different pixel.
- **From saving the config to the bar.** The background color changes in a copy of the config.
- **Two monitors.** The second one is 1920x1080 at scale 1, with its own bar.
- **Long use.** Thirty minutes in rounds. They run two at a time, because what is watched is the memory.
- **Control.** In each run with changes, screenshots are compared: if the screen did not change, it is noted.

<!-- data -->

## Where bloodshell loses

In 69 of the 339 comparisons of medians, each program with the ones of its group. "In every run" says whether its best run was worse than the worst one of Quickshell.

| Comparison | Scale | Where | What | bloodshell | Quickshell | Difference | In every run |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Drawing with the CPU | 1.25 | Idle | CPU of Hyprland | 0.02% | 0.01% (Quickshell software) | about equal | one run only |
| Drawing with the CPU | 1.25 | Idle | CPU of both | 0.02% | 0.01% (Quickshell software) | about equal | one run only |
| Drawing with the CPU | 1.25 | 10 changes per second | CPU of Hyprland | 1.78% | 1.13% (Quickshell software) | 1.6× more | one run only |
| Drawing with the CPU | 1.25 | 10 changes per second | CPU of both | 3.42% | 2.87% (Quickshell software) | 1.2× more | one run only |
| Drawing with the CPU | 1.25 | 10 changes per second | Card, Hyprland | 0.46% | 0.25% (Quickshell software) | 1.8× more | one run only |
| Drawing with the CPU | 1.25 | 20 notifications in a row | Card, Hyprland | 1.25% | 0.74% (Quickshell software) | 1.7× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, idle | CPU of the bar | 0.16% | 0.00% (Quickshell software) |  | one run only |
| Drawing with the CPU | 1.25 | Two monitors, idle | CPU of Hyprland | 0.10% | 0.03% (Quickshell software) | 3.6× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, idle | CPU of both | 0.26% | 0.03% (Quickshell software) | 9.1× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, idle | Card, Hyprland | 0.04% | 0.00% (Quickshell software) |  | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of the bar | 2.51% | 2.11% (Quickshell software) | 1.2× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 2.35% | 1.57% (Quickshell software) | 1.5× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | CPU of both | 4.86% | 3.68% (Quickshell software) | 1.3× more | one run only |
| Drawing with the CPU | 1.25 | Two monitors, 10 changes per second | Card, Hyprland | 0.77% | 0.42% (Quickshell software) | 1.8× more | one run only |
| Drawing with the CPU | 1.25 | From a workspace change to the bar | Time | 24.9 ms | 16.7 ms (Quickshell software) | 1.5× more | the runs overlap |
| Drawing with the CPU | 1.25 | From saving the config to the bar | Time | 81.0 ms | 79.6 ms (Quickshell software) | about equal | the runs overlap |
| Drawing with the graphics card | 1.25 | Idle | Memory of the card | 37.5 MB | 20.4 MB (Quickshell OpenGL) | 1.8× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of the bar | 2.13% | 2.00% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of the bar | 2.13% | 1.88% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of Hyprland | 1.86% | 0.82% (Quickshell OpenGL) | 2.3× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of Hyprland | 1.86% | 0.99% (Quickshell Vulkan) | 1.9× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of both | 3.99% | 2.82% (Quickshell OpenGL) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | CPU of both | 3.99% | 2.88% (Quickshell Vulkan) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Card, bar | 0.25% | 0.19% (Quickshell OpenGL) | 1.3× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Card, bar | 0.25% | 0.16% (Quickshell Vulkan) | 1.6× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Card, Hyprland | 0.39% | 0.20% (Quickshell OpenGL) | 2.0× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Card, Hyprland | 0.39% | 0.20% (Quickshell Vulkan) | 2.0× more | one run only |
| Drawing with the graphics card | 1.25 | 10 changes per second | Memory of the card | 37.5 MB | 17.5 MB (Quickshell OpenGL) | 2.1× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of the bar | 8.93% | 8.83% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of the bar | 8.93% | 8.16% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of Hyprland | 4.88% | 3.45% (Quickshell OpenGL) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of Hyprland | 4.88% | 3.95% (Quickshell Vulkan) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of both | 13.8% | 12.3% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | CPU of both | 13.8% | 12.1% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | Card, Hyprland | 1.19% | 1.18% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | 60 changes per second | Memory of the card | 37.5 MB | 17.7 MB (Quickshell OpenGL) | 2.1× more | one run only |
| Drawing with the graphics card | 1.25 | Music | CPU of the bar | 0.22% | 0.16% (Quickshell Vulkan) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | Music | CPU of Hyprland | 0.16% | 0.12% (Quickshell Vulkan) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | Music | CPU of both | 0.38% | 0.28% (Quickshell Vulkan) | 1.4× more | one run only |
| Drawing with the graphics card | 1.25 | Music | Memory of the card | 37.5 MB | 19.9 MB (Quickshell OpenGL) | 1.9× more | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | CPU of Hyprland | 5.68% | 5.61% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Card, Hyprland | 1.33% | 1.31% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Card, Hyprland | 1.33% | 1.32% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Pointer along the bar | Memory of the card | 37.5 MB | 20.2 MB (Quickshell OpenGL) | 1.9× more | one run only |
| Drawing with the graphics card | 1.25 | Changing the volume | CPU of Hyprland | 1.79% | 1.76% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Changing the volume | CPU of Hyprland | 1.79% | 1.75% (Quickshell Vulkan) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Changing the volume | Memory of the card | 37.8 MB | 30.9 MB (Quickshell OpenGL) | 1.2× more | one run only |
| Drawing with the graphics card | 1.25 | Marking a region of the screen | CPU of Hyprland | 5.76% | 5.59% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | CPU of Hyprland | 2.39% | 1.56% (Quickshell OpenGL) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | CPU of Hyprland | 2.39% | 1.55% (Quickshell Vulkan) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | CPU of both | 4.70% | 4.15% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | Card, Hyprland | 1.07% | 0.63% (Quickshell OpenGL) | 1.7× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | Card, Hyprland | 1.07% | 0.63% (Quickshell Vulkan) | 1.7× more | one run only |
| Drawing with the graphics card | 1.25 | 20 notifications in a row | Memory of the card | 35.5 MB | 34.4 MB (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, idle | CPU of Hyprland | 0.03% | 0.02% (Quickshell Vulkan) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, idle | CPU of both | 0.03% | 0.02% (Quickshell Vulkan) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, idle | Memory of the card | 38.2 MB | 35.3 MB (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 2.22% | 1.40% (Quickshell OpenGL) | 1.6× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of Hyprland | 2.22% | 1.52% (Quickshell Vulkan) | 1.5× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of both | 5.02% | 4.95% (Quickshell OpenGL) | about equal | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | CPU of both | 5.02% | 4.61% (Quickshell Vulkan) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Card, bar | 0.42% | 0.38% (Quickshell OpenGL) | 1.1× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Card, bar | 0.42% | 0.31% (Quickshell Vulkan) | 1.3× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Card, Hyprland | 0.70% | 0.35% (Quickshell OpenGL) | 2.0× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Card, Hyprland | 0.70% | 0.36% (Quickshell Vulkan) | 1.9× more | one run only |
| Drawing with the graphics card | 1.25 | Two monitors, 10 changes per second | Memory of the card | 38.2 MB | 29.7 MB (Quickshell OpenGL) | 1.3× more | one run only |
| Drawing with the graphics card | 1.25 | From a workspace change to the bar | Time | 24.8 ms | 16.6 ms (Quickshell OpenGL) | 1.5× more | the runs overlap |
| Drawing with the graphics card | 1.25 | From a workspace change to the bar | Time | 24.8 ms | 16.7 ms (Quickshell Vulkan) | 1.5× more | the runs overlap |
| Drawing with the graphics card | 1.25 | From saving the config to the bar | Time | 88.0 ms | 79.0 ms (Quickshell OpenGL) | 1.1× more | yes |

## Machine

| What | Measured with |
| --- | --- |
| Processor | Intel(R) Core(TM) Ultra 9 288V, 8 cores |
| Graphics card | 00:02.0 VGA compatible controller: Intel Corporation Core Ultra 200V Series Processors Arc Graphics 130V/140V GPU (rev 04) |
| The compositor draws with | graphics card |
| System | Arch Linux, Linux 7.3.9-arch1-1 |
| Compositor | Hyprland 0.57.2 built from branch v0.57.2 at commit 11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947 clean (VERSION: bump to 0.57.2). |
| Quickshell | Quickshell 0.3.2 (revision , distributed by Arch Linux) |
| bloodshell | 5bdc98f with unsaved changes |
| Dotfiles | 5bdc98f |
| Idle and changes per run | 10 s and 5 s |
| Date | 2026-12-28 00:58 |

## Drawing with the CPU

bloodshell --cpu against Quickshell software.

### Drawing with the CPU: scale 1.25

| Measure | Goal | bloodshell --cpu | Quickshell software | Met |
| --- | --- | --- | --- | --- |
| Memory (PSS) | 4× less | 7.41 MB | 60.5 MB, 8.2× less | yes |
| Startup | 3× less | 33.4 ms | 100.0 ms, 3.0× less | **no** |
| CPU of the bar, 10 changes/s | 3× less | 1.64% | 1.74%, 1.1× less | **no** |
| Idle CPU of the bar | under 0.3% | 0.00% | 0.00% | yes |
| Open a menu with click, p95 | 30 ms or less, and less than Quickshell | 18.0 ms | 34.3 ms, 1.9× less | yes |
| Open a menu with shortcut, p95 | 30 ms or less, and less than Quickshell | 17.2 ms | 83.6 ms, 4.9× less | yes |

In milliseconds: median and, in parentheses, p95.

| ms | bloodshell --cpu | Quickshell software |
| --- | --- | --- |
| Startup | 33.4 (50.6) | 100.0 (117) |
| From a workspace change to the bar | 24.9 (33.8) | 16.7 (17.7) |
| From saving the config to the bar | 81.0 (83.2) | 79.6 (82.7) |
| Open a menu with click | 16.8 (18.0) | 33.6 (34.3) |
| Open a menu with shortcut | 16.9 (17.2) | 66.6 (83.6) |

![CPU of the bar and of Hyprland in each scenario](benchmarks/cpu-use-1.25.svg)

![Use of the graphics card by the bar and by Hyprland](benchmarks/cpu-card-1.25.svg)

Median of the runs and, in parentheses, p95. CPU is a percentage of one core; card, of the time.

| Scenario | Program | CPU of the bar, % | CPU of Hyprland, % | CPU of both, % | Card, bar, % | Card, Hyprland, % | PSS, MB | Memory of the card, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Idle | bloodshell --cpu | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 7.41 (7.41) | 0.00 (0.00) |
| Idle | Quickshell software | 0.00 (0.00) | 0.01 (0.01) | 0.01 (0.01) | 0.00 (0.00) | 0.00 (0.00) | 60.5 (60.5) | 0.00 (0.00) |
| 10 changes per second | bloodshell --cpu | 1.64 (1.64) | 1.78 (1.78) | 3.42 (3.42) | 0.00 (0.00) | 0.46 (0.46) | 8.19 (8.19) | 0.00 (0.00) |
| 10 changes per second | Quickshell software | 1.74 (1.74) | 1.13 (1.13) | 2.87 (2.87) | 0.00 (0.00) | 0.25 (0.25) | 59.8 (59.8) | 0.00 (0.00) |
| 60 changes per second | bloodshell --cpu | 5.98 (5.98) | 3.39 (3.39) | 9.37 (9.37) | 0.00 (0.00) | 1.41 (1.41) | 8.62 (8.62) | 0.00 (0.00) |
| 60 changes per second | Quickshell software | 8.84 (8.84) | 5.11 (5.11) | 13.9 (13.9) | 0.00 (0.00) | 1.55 (1.55) | 60.1 (60.1) | 0.00 (0.00) |
| Music | bloodshell --cpu | 0.10 (0.10) | 0.14 (0.14) | 0.24 (0.24) | 0.00 (0.00) | 0.02 (0.02) | 8.62 (8.62) | 0.00 (0.00) |
| Music | Quickshell software | 0.18 (0.18) | 0.16 (0.16) | 0.34 (0.34) | 0.00 (0.00) | 0.03 (0.03) | 59.9 (59.9) | 0.00 (0.00) |
| Pointer along the bar | bloodshell --cpu | 0.51 (0.51) | 5.60 (5.60) | 6.11 (6.11) | 0.00 (0.00) | 1.33 (1.33) | 8.61 (8.61) | 0.00 (0.00) |
| Pointer along the bar | Quickshell software | 1.88 (1.88) | 6.13 (6.13) | 8.00 (8.00) | 0.00 (0.00) | 1.35 (1.35) | 59.9 (59.9) | 0.00 (0.00) |
| Changing the volume | bloodshell --cpu | 0.60 (0.60) | 1.71 (1.71) | 2.31 (2.31) | 0.00 (0.00) | 0.47 (0.47) | 8.72 (8.72) | 0.00 (0.00) |
| Changing the volume | Quickshell software | 1.48 (1.48) | 1.76 (1.76) | 3.24 (3.24) | 0.00 (0.00) | 0.49 (0.49) | 60.0 (60.0) | 0.00 (0.00) |
| Clicking in the calculator | bloodshell --cpu | 1.27 (1.27) | 3.51 (3.51) | 4.78 (4.78) | 0.00 (0.00) | 0.98 (0.98) | 9.12 (9.12) | 0.00 (0.00) |
| Clicking in the calculator | Quickshell software | 3.81 (3.81) | 4.75 (4.75) | 8.56 (8.56) | 0.00 (0.00) | 1.49 (1.49) | 77.5 (77.5) | 0.00 (0.00) |
| Scrolling the clipboard | bloodshell --cpu | 3.93 (3.93) | 6.80 (6.80) | 10.7 (10.7) | 0.00 (0.00) | 1.77 (1.77) | 9.21 (9.21) | 0.00 (0.00) |
| Scrolling the clipboard | Quickshell software | 12.3 (12.3) | 7.77 (7.77) | 20.1 (20.1) | 0.00 (0.00) | 2.99 (2.99) | 78.1 (78.1) | 0.00 (0.00) |
| Marking a region of the screen | bloodshell --cpu | 3.68 (3.68) | 8.02 (8.02) | 11.7 (11.7) | 0.00 (0.00) | 6.89 (6.89) | 13.1 (13.1) | 0.00 (0.00) |
| Marking a region of the screen | Quickshell software | 35.7 (35.7) | 14.4 (14.4) | 50.1 (50.1) | 0.00 (0.00) | 9.77 (9.77) | 81.7 (81.7) | 0.00 (0.00) |
| 20 notifications in a row | bloodshell --cpu | 2.64 (2.64) | 2.44 (2.44) | 5.08 (5.08) | 0.00 (0.00) | 1.25 (1.25) | 8.41 (8.41) | 0.00 (0.00) |
| 20 notifications in a row | Quickshell software | 4.44 (4.44) | 3.70 (3.70) | 8.15 (8.15) | 0.00 (0.00) | 0.74 (0.74) | 85.6 (85.6) | 0.00 (0.00) |
| Two monitors, idle | bloodshell --cpu | 0.16 (0.16) | 0.10 (0.10) | 0.26 (0.26) | 0.00 (0.00) | 0.04 (0.04) | 8.35 (8.35) | 0.00 (0.00) |
| Two monitors, idle | Quickshell software | 0.00 (0.00) | 0.03 (0.03) | 0.03 (0.03) | 0.00 (0.00) | 0.00 (0.00) | 60.3 (60.3) | 0.00 (0.00) |
| Two monitors, 10 changes per second | bloodshell --cpu | 2.51 (2.51) | 2.35 (2.35) | 4.86 (4.86) | 0.00 (0.00) | 0.77 (0.77) | 8.95 (8.95) | 0.00 (0.00) |
| Two monitors, 10 changes per second | Quickshell software | 2.11 (2.11) | 1.57 (1.57) | 3.68 (3.68) | 0.00 (0.00) | 0.42 (0.42) | 60.5 (60.5) | 0.00 (0.00) |

![Time to open each menu](benchmarks/cpu-menus-1.25.svg)

<details><summary>Each menu, in ms, and what is inside</summary>

| Menu | With | bloodshell --cpu | Quickshell software |
| --- | --- | --- | --- |
| control center | click | 17.1 (17.1) | 34.3 (34.3) |
| control center | shortcut | 17.0 (17.0) | 50.1 (50.1) |
| notifications | click | 17.0 (17.0) | 33.6 (33.6) |
| notifications | shortcut | 17.0 (17.0) | 50.9 (50.9) |
| power | click | 16.7 (16.7) | 33.8 (33.8) |
| power | shortcut | 16.9 (16.9) | 49.9 (49.9) |
| calculator | click | 16.8 (16.8) | 33.6 (33.6) |
| calculator | shortcut | 17.0 (17.0) | 66.8 (66.8) |
| clipboard | click | 17.1 (17.1) | 33.5 (33.5) |
| clipboard | shortcut | 16.9 (16.9) | 66.8 (66.8) |
| network | click | 16.5 (16.5) | 33.6 (33.6) |
| network | shortcut | 16.7 (16.7) | 83.6 (83.6) |
| sound | click | 16.9 (16.9) | 33.8 (33.8) |
| sound | shortcut | 16.6 (16.6) | 67.0 (67.0) |
| bluetooth | click | 16.6 (16.6) | 33.7 (33.7) |
| bluetooth | shortcut | 16.4 (16.4) | 66.8 (66.8) |
| energy | click | 16.8 (16.8) | 33.6 (33.6) |
| energy | shortcut | 16.9 (16.9) | 50.6 (50.6) |
| system | click | 16.7 (16.7) | 33.7 (33.7) |
| system | shortcut | 16.9 (16.9) | 67.0 (67.0) |
| media | click | 18.0 (18.0) | 33.1 (33.1) |
| media | shortcut | 16.7 (16.7) | 66.4 (66.4) |
| calendar | click | 16.5 (16.5) | 33.6 (33.6) |
| calendar | shortcut | 17.2 (17.2) | 66.2 (66.2) |

| Inside | bloodshell --cpu | Quickshell software |
| --- | --- | --- |
| Private memory, MB | 6.51 | 44.2 |
| Threads | 1.00 | 7.00 |
| Libraries loaded | 28.0 | 110 |
| Processes started | 0.00 | 0.00 |
| Wakeups/s | 0.00 | 0.00 |
| Wakeups/s, 10 changes per second | 53.4 | 145 |
| Wakeups/s, marking a region | 178 | 1,971 |
| Idle, frames/s | 0.00 | 0.00 |
| Idle, pixels/s | 0 | 0 |
| 10 changes per second, frames/s | 20.0 | 10.0 |
| 10 changes per second, pixels/s | 80,180 | 729,600 |
| Music, frames/s | 1.00 | 0.80 |
| Music, pixels/s | 4,224 | 58,368 |

</details>

## Drawing with the graphics card

bloodshell against Quickshell OpenGL and, separately, Quickshell Vulkan.

### Drawing with the graphics card: scale 1.25

| Measure | Goal | bloodshell | Quickshell OpenGL | Met | Quickshell Vulkan | Met |
| --- | --- | --- | --- | --- | --- | --- |
| Memory (PSS) | 4× less | 7.20 MB | 104 MB, 14.4× less | yes | 99.5 MB, 13.8× less | yes |
| Startup | 3× less | 49.6 ms | 166 ms, 3.3× less | yes | 117 ms, 2.4× less | **no** |
| CPU of the bar, 10 changes/s | 3× less | 2.13% | 2.00%, 1.1× more | **no** | 1.88%, 1.1× more | **no** |
| Idle CPU of the bar | under 0.3% | 0.00% | 0.00% | yes | 0.00% | yes |
| Open a menu with click, p95 | 30 ms or less, and less than Quickshell | 16.9 ms | 67.1 ms, 4.0× less | yes | 67.3 ms, 4.0× less | yes |
| Open a menu with shortcut, p95 | 30 ms or less, and less than Quickshell | 17.3 ms | 100 ms, 5.8× less | yes | 83.1 ms, 4.8× less | yes |

In milliseconds: median and, in parentheses, p95.

| ms | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- |
| Startup | 49.6 (66.5) | 166 (183) | 117 (133) |
| From a workspace change to the bar | 24.8 (34.1) | 16.6 (17.2) | 16.7 (17.4) |
| From saving the config to the bar | 88.0 (94.1) | 79.0 (81.7) | 96.2 (99.7) |
| Open a menu with click | 16.8 (16.9) | 66.5 (67.1) | 50.0 (67.3) |
| Open a menu with shortcut | 16.9 (17.3) | 66.7 (100) | 50.3 (83.1) |

![CPU of the bar and of Hyprland in each scenario](benchmarks/gpu-use-1.25.svg)

![Use of the graphics card by the bar and by Hyprland](benchmarks/gpu-card-1.25.svg)

Median of the runs and, in parentheses, p95. CPU is a percentage of one core; card, of the time.

| Scenario | Program | CPU of the bar, % | CPU of Hyprland, % | CPU of both, % | Card, bar, % | Card, Hyprland, % | PSS, MB | Memory of the card, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Idle | bloodshell | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 7.20 (7.20) | 37.5 (37.5) |
| Idle | Quickshell OpenGL | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 104 (104) | 20.4 (20.4) |
| Idle | Quickshell Vulkan | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 99.5 (99.5) | 104 (104) |
| 10 changes per second | bloodshell | 2.13 (2.13) | 1.86 (1.86) | 3.99 (3.99) | 0.25 (0.25) | 0.39 (0.39) | 21.2 (21.2) | 37.5 (37.5) |
| 10 changes per second | Quickshell OpenGL | 2.00 (2.00) | 0.82 (0.82) | 2.82 (2.82) | 0.19 (0.19) | 0.20 (0.20) | 103 (103) | 17.5 (17.5) |
| 10 changes per second | Quickshell Vulkan | 1.88 (1.88) | 0.99 (0.99) | 2.88 (2.88) | 0.16 (0.16) | 0.20 (0.20) | 104 (104) | 104 (104) |
| 60 changes per second | bloodshell | 8.93 (8.93) | 4.88 (4.88) | 13.8 (13.8) | 0.76 (0.76) | 1.19 (1.19) | 21.2 (21.2) | 37.5 (37.5) |
| 60 changes per second | Quickshell OpenGL | 8.83 (8.83) | 3.45 (3.45) | 12.3 (12.3) | 1.15 (1.15) | 1.18 (1.18) | 101 (101) | 17.7 (17.7) |
| 60 changes per second | Quickshell Vulkan | 8.16 (8.16) | 3.95 (3.95) | 12.1 (12.1) | 0.92 (0.92) | 1.20 (1.20) | 103 (103) | 104 (104) |
| Music | bloodshell | 0.22 (0.22) | 0.16 (0.16) | 0.38 (0.38) | 0.01 (0.01) | 0.02 (0.02) | 21.2 (21.2) | 37.5 (37.5) |
| Music | Quickshell OpenGL | 0.39 (0.39) | 0.19 (0.19) | 0.58 (0.58) | 0.03 (0.03) | 0.02 (0.02) | 101 (101) | 19.9 (19.9) |
| Music | Quickshell Vulkan | 0.16 (0.16) | 0.12 (0.12) | 0.28 (0.28) | 0.02 (0.02) | 0.02 (0.02) | 104 (104) | 104 (104) |
| Pointer along the bar | bloodshell | 0.73 (0.73) | 5.68 (5.68) | 6.42 (6.42) | 0.08 (0.08) | 1.33 (1.33) | 21.2 (21.2) | 37.5 (37.5) |
| Pointer along the bar | Quickshell OpenGL | 2.46 (2.46) | 5.69 (5.69) | 8.15 (8.15) | 0.18 (0.18) | 1.31 (1.31) | 101 (101) | 20.2 (20.2) |
| Pointer along the bar | Quickshell Vulkan | 2.33 (2.33) | 5.61 (5.61) | 7.94 (7.94) | 0.13 (0.13) | 1.32 (1.32) | 103 (103) | 104 (104) |
| Changing the volume | bloodshell | 1.10 (1.10) | 1.79 (1.79) | 2.88 (2.88) | 0.14 (0.14) | 0.53 (0.53) | 26.8 (26.8) | 37.8 (37.8) |
| Changing the volume | Quickshell OpenGL | 2.95 (2.95) | 1.76 (1.76) | 4.71 (4.71) | 0.28 (0.28) | 0.58 (0.58) | 114 (114) | 30.9 (30.9) |
| Changing the volume | Quickshell Vulkan | 2.11 (2.11) | 1.75 (1.75) | 3.86 (3.86) | 0.21 (0.21) | 0.55 (0.55) | 109 (109) | 202 (202) |
| Clicking in the calculator | bloodshell | 1.79 (1.79) | 3.57 (3.57) | 5.35 (5.35) | 0.22 (0.22) | 0.94 (0.94) | 21.2 (21.2) | 40.2 (40.2) |
| Clicking in the calculator | Quickshell OpenGL | 3.17 (3.17) | 3.90 (3.90) | 7.06 (7.06) | 0.47 (0.47) | 1.23 (1.23) | 112 (112) | 40.6 (40.6) |
| Clicking in the calculator | Quickshell Vulkan | 3.33 (3.33) | 3.73 (3.73) | 7.06 (7.06) | 0.39 (0.39) | 1.25 (1.25) | 109 (109) | 210 (210) |
| Scrolling the clipboard | bloodshell | 4.24 (4.24) | 4.56 (4.56) | 8.80 (8.80) | 0.96 (0.96) | 1.47 (1.47) | 21.4 (21.4) | 41.5 (41.5) |
| Scrolling the clipboard | Quickshell OpenGL | 9.36 (9.36) | 4.85 (4.85) | 14.2 (14.2) | 2.09 (2.09) | 2.31 (2.31) | 114 (114) | 42.8 (42.8) |
| Scrolling the clipboard | Quickshell Vulkan | 7.94 (7.94) | 5.55 (5.55) | 13.5 (13.5) | 1.44 (1.44) | 2.30 (2.30) | 110 (110) | 208 (208) |
| Marking a region of the screen | bloodshell | 4.41 (4.41) | 5.76 (5.76) | 10.2 (10.2) | 1.44 (1.44) | 6.23 (6.23) | 21.4 (21.4) | 63.5 (63.5) |
| Marking a region of the screen | Quickshell OpenGL | 6.92 (6.92) | 5.59 (5.59) | 12.5 (12.5) | 3.18 (3.18) | 6.39 (6.39) | 116 (116) | 70.7 (70.7) |
| Marking a region of the screen | Quickshell Vulkan | 5.54 (5.54) | 5.94 (5.94) | 11.5 (11.5) | 3.20 (3.20) | 6.41 (6.41) | 109 (109) | 240 (240) |
| 20 notifications in a row | bloodshell | 2.31 (2.31) | 2.39 (2.39) | 4.70 (4.70) | 0.43 (0.43) | 1.07 (1.07) | 8.19 (8.19) | 35.5 (35.5) |
| 20 notifications in a row | Quickshell OpenGL | 3.25 (3.25) | 1.56 (1.56) | 4.81 (4.81) | 0.79 (0.79) | 0.63 (0.63) | 117 (117) | 34.4 (34.4) |
| 20 notifications in a row | Quickshell Vulkan | 2.59 (2.59) | 1.55 (1.55) | 4.15 (4.15) | 0.43 (0.43) | 0.63 (0.63) | 114 (114) | 104 (104) |
| Two monitors, idle | bloodshell | 0.00 (0.00) | 0.03 (0.03) | 0.03 (0.03) | 0.00 (0.00) | 0.00 (0.00) | 7.34 (7.34) | 38.2 (38.2) |
| Two monitors, idle | Quickshell OpenGL | 0.00 (0.00) | 0.03 (0.03) | 0.03 (0.03) | 0.00 (0.00) | 0.00 (0.00) | 112 (112) | 35.3 (35.3) |
| Two monitors, idle | Quickshell Vulkan | 0.00 (0.00) | 0.02 (0.02) | 0.02 (0.02) | 0.00 (0.00) | 0.00 (0.00) | 109 (109) | 202 (202) |
| Two monitors, 10 changes per second | bloodshell | 2.80 (2.80) | 2.22 (2.22) | 5.02 (5.02) | 0.42 (0.42) | 0.70 (0.70) | 21.3 (21.3) | 38.2 (38.2) |
| Two monitors, 10 changes per second | Quickshell OpenGL | 3.55 (3.55) | 1.40 (1.40) | 4.95 (4.95) | 0.38 (0.38) | 0.35 (0.35) | 112 (112) | 29.7 (29.7) |
| Two monitors, 10 changes per second | Quickshell Vulkan | 3.08 (3.08) | 1.52 (1.52) | 4.61 (4.61) | 0.31 (0.31) | 0.36 (0.36) | 110 (110) | 202 (202) |

![Time to open each menu](benchmarks/gpu-menus-1.25.svg)

<details><summary>Each menu, in ms, and what is inside</summary>

| Menu | With | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- | --- |
| control center | click | 16.9 (16.9) | 66.6 (66.6) | 49.3 (49.3) |
| control center | shortcut | 16.8 (16.8) | 100 (100) | 49.4 (49.4) |
| notifications | click | 16.8 (16.8) | 66.5 (66.5) | 49.9 (49.9) |
| notifications | shortcut | 16.9 (16.9) | 49.8 (49.8) | 50.0 (50.0) |
| power | click | 16.8 (16.8) | 67.0 (67.0) | 50.3 (50.3) |
| power | shortcut | 17.1 (17.1) | 66.4 (66.4) | 67.0 (67.0) |
| calculator | click | 16.7 (16.7) | 66.2 (66.2) | 50.9 (50.9) |
| calculator | shortcut | 17.0 (17.0) | 66.8 (66.8) | 49.8 (49.8) |
| clipboard | click | 16.8 (16.8) | 66.5 (66.5) | 67.3 (67.3) |
| clipboard | shortcut | 16.9 (16.9) | 49.7 (49.7) | 83.1 (83.1) |
| network | click | 16.7 (16.7) | 66.5 (66.5) | 33.1 (33.1) |
| network | shortcut | 17.2 (17.2) | 66.5 (66.5) | 66.7 (66.7) |
| sound | click | 16.8 (16.8) | 49.7 (49.7) | 49.4 (49.4) |
| sound | shortcut | 16.3 (16.3) | 66.8 (66.8) | 66.4 (66.4) |
| bluetooth | click | 16.8 (16.8) | 49.6 (49.6) | 50.3 (50.3) |
| bluetooth | shortcut | 16.9 (16.9) | 82.5 (82.5) | 49.8 (49.8) |
| energy | click | 16.7 (16.7) | 49.2 (49.2) | 33.8 (33.8) |
| energy | shortcut | 16.8 (16.8) | 83.2 (83.2) | 49.5 (49.5) |
| system | click | 16.8 (16.8) | 49.3 (49.3) | 50.0 (50.0) |
| system | shortcut | 17.3 (17.3) | 83.2 (83.2) | 50.6 (50.6) |
| media | click | 16.8 (16.8) | 67.0 (67.0) | 50.0 (50.0) |
| media | shortcut | 16.1 (16.1) | 66.6 (66.6) | 66.8 (66.8) |
| calendar | click | 16.8 (16.8) | 67.1 (67.1) | 66.7 (66.7) |
| calendar | shortcut | 16.7 (16.7) | 48.7 (48.7) | 49.4 (49.4) |

| Inside | bloodshell | Quickshell OpenGL | Quickshell Vulkan |
| --- | --- | --- | --- |
| Private memory, MB | 6.97 | 77.9 | 79.4 |
| Threads | 4.00 | 14.0 | 13.0 |
| Libraries loaded | 49.0 | 132 | 125 |
| Processes started | 0.00 | 0.00 | 0.00 |
| Wakeups/s | 0.00 | 0.00 | 0.00 |
| Wakeups/s, 10 changes per second | 51.4 | 225 | 162 |
| Wakeups/s, marking a region | 166 | 1,337 | 1,062 |
| Idle, frames/s | 0.20 | 0.00 | 0.00 |
| Idle, pixels/s | 418 | 0 | 0 |
| 10 changes per second, frames/s | 20.0 | 10.0 | 10.2 |
| 10 changes per second, pixels/s | 80,180 | 729,600 | 744,192 |
| Music, frames/s | 1.00 | 0.80 | 0.80 |
| Music, pixels/s | 4,224 | 58,368 | 58,368 |

</details>

## Without touching anything

What each one does when installed: both draw with the graphics card.

| Scale | Measure | bloodshell | Quickshell OpenGL | bloodshell uses |
| --- | --- | --- | --- | --- |
| 1.25 | Idle: CPU of the bar | 0.00% | 0.00% |  |
| 1.25 | Idle: CPU of Hyprland | 0.02% | 0.02% |  |
| 1.25 | Idle: CPU of both | 0.02% | 0.02% |  |
| 1.25 | Idle: Card, bar | 0.00% | 0.00% |  |
| 1.25 | Idle: Card, Hyprland | 0.00% | 0.00% |  |
| 1.25 | Idle: PSS | 7.20 MB | 104 MB | 14.4× less |
| 1.25 | Idle: Memory of the card | 37.5 MB | 20.4 MB | 1.8× more |
| 1.25 | 10 changes per second: CPU of the bar | 2.13% | 2.00% | 1.1× more |
| 1.25 | 10 changes per second: CPU of Hyprland | 1.86% | 0.82% | 2.3× more |
| 1.25 | 10 changes per second: CPU of both | 3.99% | 2.82% | 1.4× more |
| 1.25 | 10 changes per second: Card, bar | 0.25% | 0.19% | 1.3× more |
| 1.25 | 10 changes per second: Card, Hyprland | 0.39% | 0.20% | 2.0× more |
| 1.25 | 10 changes per second: PSS | 21.2 MB | 103 MB | 4.9× less |
| 1.25 | 10 changes per second: Memory of the card | 37.5 MB | 17.5 MB | 2.1× more |
| 1.25 | Marking a region of the screen: CPU of the bar | 4.41% | 6.92% | 1.6× less |
| 1.25 | Marking a region of the screen: CPU of Hyprland | 5.76% | 5.59% | about equal |
| 1.25 | Marking a region of the screen: CPU of both | 10.2% | 12.5% | 1.2× less |
| 1.25 | Marking a region of the screen: Card, bar | 1.44% | 3.18% | 2.2× less |
| 1.25 | Marking a region of the screen: Card, Hyprland | 6.23% | 6.39% | about equal |
| 1.25 | Marking a region of the screen: Memory of the card | 63.5 MB | 70.7 MB | 1.1× less |
| 1.25 | Startup | 49.6 ms | 166 ms | 3.3× less |
| 1.25 | From a workspace change to the bar | 24.8 ms | 16.6 ms | 1.5× more |
| 1.25 | From saving the config to the bar | 88.0 ms | 79.0 ms | 1.1× more |
| 1.25 | Open a menu with click | 16.8 ms | 66.5 ms | 4.0× less |
| 1.25 | Open a menu with shortcut | 16.9 ms | 66.7 ms | 4.0× less |

## Clients of the card that closed

In these scenarios some client of the card closed while measuring. It is looked at four times per second, so up to the last quarter of a second of each one is not counted: Quickshell Vulkan, 20 notifications in a row.

<!-- /data -->

## Conclusion

At scale 1.25, in medians, inside Hyprland on an Intel Arc. "CPU of both" is the bar and Hyprland.

1. **Drawing with the CPU, how much better or worse is bloodshell than Quickshell?** Better in almost everything: 5.6× less
   memory (20.6 against 115 MB), 3.7× less startup (49.6 against 182 ms) and 1.5× less CPU of both with 10 changes per
   second (8.12 against 12.6%). With large surfaces it is further apart, 4.5× less marking a region (12.8 against 58.0%). The
   reaction to a change is the same, 33 ms. It is worse opening system and the control center with a shortcut.
2. **Drawing with the card?** Better, by less. Against OpenGL: 3.2× less memory (50.7 against 160 MB), 2.8× less startup (82.7
   against 233 ms), 1.5× less CPU of both and 2.2× less use of the card by the bar with 10 changes per second. Against Vulkan:
   3.2× less memory, 2.4× less startup, 1.2× less CPU of both and 1.3× less use of the card. With 60 changes per second
   it is about equal to Vulkan in CPU. The goals of 4× less memory and 3× less startup are not met against either.
3. **On this Arc, when `--gpu` and when the CPU?**
   - **Bar at rest: the CPU.** Both spend almost nothing (0.07 and 0.09% of a core, 0% of the card), but `--gpu` takes 50.7 MB
     and 8.9 of the card instead of 20.6, and starts in 82.7 ms instead of 49.6.
   - **Small changes: the CPU.** With 10 per second the CPU of both is about equal (8.12 and 8.56%), and `--gpu` also makes the bar use
     the card 0.75% of the time. It only takes 0.22 points off Hyprland.
   - **Large animated surfaces: `--gpu`, if CPU is what matters.** It takes 12% off the CPU of both marking a region (12.8 to
     11.3%) and 20% off scrolling, in every run, and 20% off notifications, where the runs touch. In exchange the card works more, 6.8% of the time against 6.1%
     marking a region, and there are 73.6 MB instead of 48.2. Which one spends less battery was not measured.

   At `f708f1f` the CPU was the default for a bar of every day. Thin bars have since stopped submitting OpenGL work, and
   [the default is now the card](#the-new-default).
