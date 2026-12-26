# Benchmarks

Quickshell vs. bloodshell with the same content, on the same machine, alternating the order.

<!-- summary -->
> [!NOTE]
> What follows is a **rehearsal**: 5 startups and one run of each scenario, at scale 1.25, in a container without a
> graphics card. Quickshell 0.3.2 is the Nixpkgs build, not the Arch package, and it draws in software, which is its
> worst case.
<!-- /summary -->

## How to repeat it

```sh
tools/build.sh
bench/run --dots ~/DotFiles-V4 --card --out bench/results/my-machine.jsonl
bench/report.py --docs bench/results/my-machine.jsonl
```

It takes about four and a half hours. If it stops, the same command picks up where it left off. `--quick` gives an idea in
half an hour, `--only life` measures one part and `--program bloodshell` one program. On Arch you need:

```sh
sudo pacman -S --needed sway grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

To have `report.py --docs` also regenerate the charts: `python-fonttools python-brotli`.

It does not touch the open session or the Quickshell in use: each run starts its own headless compositor, its own D-Bus
buses, its own PipeWire and a fake computer ([bench/world](../bench/world)) with a battery, Wi-Fi, Bluetooth, a media
player and Hyprland workspaces. That way every bar shows the same thing in every run.

`--card` makes the compositor draw with the graphics card. It is not the `--gpu` of `bloodshell run`, which is about how
bloodshell draws and is always measured, as one more program.

`--hyprland` uses a nested Hyprland instead of Sway, to also measure what it uses. **It could not be tested:** the
container where the engine was built has no graphics card and Hyprland does not start. If the monitor is not set up as
requested, the run stops and says so.

## What is compared

The same everyday configuration, complete: the Quickshell one from the dotfiles, unchanged, and its port to Lua. Each
one runs in all the ways it knows how to draw.

| Program | How it draws |
| --- | --- |
| bloodshell | with the CPU, the default |
| bloodshell --gpu | OpenGL ES |
| Quickshell OpenGL | the default |
| Quickshell Vulkan | `QSG_RHI_BACKEND=vulkan` |
| Quickshell software | `QT_QUICK_BACKEND=software`: Qt draws with the CPU and does not load the graphics driver |

The goals compare plain bloodshell against whichever Quickshell does best **in that measure**, and next to it is the
default one, which is what someone who installs it uses.

## How it is measured

- **Startup.** A separate program watches one pixel of the screen and records when it changes. It does not depend on
  what the bar says. The first round fills everybody's caches and is not counted. With an empty disk cache, the kernel
  forgets before each startup everything it had read.
- **CPU.** CPU time of the process and its children, including the ones that start and exit in the meantime.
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

## Goals

| Content | Scale | Measure | Goal | bloodshell | Best Quickshell | Difference | Met |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Minimal bar | 1.25 | Memory (PSS) | 8× less | 9.19 MB | 133 MB (Vulkan) | 14.5× less | yes |
| Minimal bar | 1.25 | Startup | 4× less | 16.1 ms | 141 ms (Vulkan) | 8.8× less | yes |
| Minimal bar | 1.25 | CPU, 10 changes/s | 4× less | 0.60% | 3.00% (OpenGL) | 5.0× less | yes |
| Minimal bar | 1.25 | Idle CPU | under 0.1% | 0.00% | 0.00% |  | yes |
| Full config | 1.25 | Memory (PSS) | 4× less | 12.6 MB | 183 MB (Vulkan) | 14.6× less | yes |
| Full config | 1.25 | Startup | 3× less | 32.3 ms | 293 ms (Vulkan) | 9.1× less | yes |
| Full config | 1.25 | CPU, 10 changes/s | 3× less | 1.92% | 15.1% (OpenGL) | 7.9× less | yes |
| Full config | 1.25 | Idle CPU | under 0.3% | 0.03% | 0.82% |  | yes |
| Full config | 1.25 | Open a menu with click, p95 | 30 ms or less | 18.2 ms | 67.2 ms | 3.7× less | yes |
| Full config | 1.25 | Open a menu with shortcut, p95 | 30 ms or less | 17.9 ms | 95.6 ms | 5.3× less | yes |

![Minimal bar at scale 1.25](benchmarks/minimal-1.25.svg)

![Full config at scale 1.25](benchmarks/full-1.25.svg)

## Machine

| What | Measured with |
| --- | --- |
| Processor | Intel(R) Xeon(R) Processor @ 2.60GHz, 4 cores |
| Graphics card | none |
| Rendering of Quickshell and the compositor | software |
| System | Ubuntu 24.04.5 LTS, Linux 6.18.44-fc-v5705 |
| Compositor | sway version 1.12 |
| Quickshell | Quickshell 0.3.2 (revision tag-v0.3.2, distributed by Nixpkgs) |
| bloodshell | c51dd6f with unsaved changes |
| Dotfiles | c5360a1 |
| Idle and changes per run | 10 s and 6 s |
| Date | 2026-12-26 04:50 |

## Startup

From launching the program until the first pixel of the bar on screen. Median and, in parentheses, p95.

| Content | Scale | Program | ms | Minimum | Maximum | Runs |
| --- | --- | --- | --- | --- | --- | --- |
| Minimal bar | 1.25 | bloodshell | 16.1 (16.1) | 15.8 | 16.1 | 5 |
| Minimal bar | 1.25 | C floor | 16.2 (16.2) | 16.1 | 16.2 | 5 |
| Minimal bar | 1.25 | Quickshell OpenGL | 170 (173) | 159 | 173 | 5 |
| Minimal bar | 1.25 | Quickshell Vulkan | 141 (149) | 130 | 149 | 5 |
| Full config | 1.25 | bloodshell | 32.3 (32.3) | 32.2 | 32.3 | 5 |
| Full config | 1.25 | Quickshell OpenGL | 326 (333) | 314 | 333 | 5 |
| Full config | 1.25 | Quickshell Vulkan | 293 (298) | 277 | 298 | 5 |

## Minimal bar

Median and, in parentheses, p95 of the runs.

| Scale | Scenario | Program | CPU % | Compositor CPU % | Wakeups/s | PSS MB | Private MB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | bloodshell | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 9.19 (9.19) | 8.68 (8.68) |
| 1.25 | Idle | C floor | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 5.53 (5.53) | 5.03 (5.03) |
| 1.25 | Idle | Quickshell OpenGL | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 165 (165) | 160 (160) |
| 1.25 | Idle | Quickshell Vulkan | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 133 (133) | 128 (128) |
| 1.25 | 10 changes per second | bloodshell | 0.60 (0.60) | 0.18 (0.18) | 20.2 (20.2) | 10.2 (10.2) | 9.52 (9.52) |
| 1.25 | 10 changes per second | C floor | 0.29 (0.29) | 0.19 (0.19) | 20.2 (20.2) | 5.76 (5.76) | 5.09 (5.09) |
| 1.25 | 10 changes per second | Quickshell OpenGL | 3.00 (3.00) | 0.26 (0.26) | 233 (233) | 161 (161) | 156 (156) |
| 1.25 | 10 changes per second | Quickshell Vulkan | 3.57 (3.57) | 0.26 (0.26) | 364 (364) | 134 (134) | 129 (129) |
| 1.25 | 60 changes per second | bloodshell | 3.35 (3.35) | 0.99 (0.99) | 121 (121) | 11.3 (11.3) | 10.7 (10.7) |
| 1.25 | 60 changes per second | C floor | 2.08 (2.08) | 1.42 (1.42) | 181 (181) | 5.75 (5.75) | 5.09 (5.09) |
| 1.25 | 60 changes per second | Quickshell OpenGL | 19.8 (19.8) | 1.56 (1.56) | 1,318 (1,318) | 160 (160) | 155 (155) |
| 1.25 | 60 changes per second | Quickshell Vulkan | 23.1 (23.1) | 1.49 (1.49) | 2,126 (2,126) | 135 (135) | 130 (130) |

## Full config

Median and, in parentheses, p95 of the runs.

| Scale | Scenario | Program | CPU % | Compositor CPU % | Wakeups/s | PSS MB | Private MB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | bloodshell | 0.03 (0.03) | 0.00 (0.00) | 1.00 (1.00) | 12.6 (12.6) | 11.5 (11.5) |
| 1.25 | Idle | Quickshell OpenGL | 0.82 (0.82) | 0.08 (0.08) | 60.9 (60.9) | 199 (199) | 190 (190) |
| 1.25 | Idle | Quickshell Vulkan | 1.16 (1.16) | 0.11 (0.11) | 105 (105) | 183 (183) | 174 (174) |
| 1.25 | 10 changes per second | bloodshell | 1.92 (1.92) | 0.99 (0.99) | 138 (138) | 13.3 (13.3) | 12.3 (12.3) |
| 1.25 | 10 changes per second | Quickshell OpenGL | 15.1 (15.1) | 1.78 (1.78) | 1,252 (1,252) | 201 (201) | 192 (192) |
| 1.25 | 10 changes per second | Quickshell Vulkan | 22.3 (22.3) | 2.21 (2.21) | 2,190 (2,190) | 183 (183) | 174 (174) |
| 1.25 | 60 changes per second | bloodshell | 5.81 (5.81) | 0.97 (0.97) | 188 (188) | 13.5 (13.5) | 12.4 (12.4) |
| 1.25 | 60 changes per second | Quickshell OpenGL | 17.7 (17.7) | 1.66 (1.66) | 1,391 (1,391) | 201 (201) | 192 (192) |
| 1.25 | 60 changes per second | Quickshell Vulkan | 27.6 (27.6) | 2.26 (2.26) | 2,333 (2,333) | 184 (184) | 175 (175) |
| 1.25 | Music | bloodshell | 0.22 (0.22) | 0.03 (0.03) | 17.5 (17.5) | 13.5 (13.5) | 12.5 (12.5) |
| 1.25 | Music | Quickshell OpenGL | 13.7 (13.7) | 1.83 (1.83) | 1,229 (1,229) | 200 (200) | 192 (192) |
| 1.25 | Music | Quickshell Vulkan | 19.9 (19.9) | 2.11 (2.11) | 2,194 (2,194) | 184 (184) | 175 (175) |
| 1.25 | 20 notifications in a row | bloodshell | 2.52 (2.52) | 1.33 (1.33) | 86.3 (86.3) | 20.3 (20.3) | 19.1 (19.1) |
| 1.25 | 20 notifications in a row | Quickshell OpenGL | 19.7 (19.7) | 2.82 (2.82) | 871 (871) | 224 (224) | 216 (216) |
| 1.25 | 20 notifications in a row | Quickshell Vulkan | 23.5 (23.5) | 3.14 (3.14) | 1,299 (1,299) | 209 (209) | 200 (200) |

## Opening a menu

From the click, or from launching the shortcut's command, until the screen changes. Median and p95.

![Time to open each menu](benchmarks/menus-1.25.svg)

| Scale | Menu | With | bloodshell ms | Quickshell OpenGL ms | Quickshell Vulkan ms |
| --- | --- | --- | --- | --- | --- |
| 1.25 | control center | click | 17.3 (17.4) | 83.1 (83.6) | 67.0 (67.2) |
| 1.25 | control center | shortcut | 17.1 (17.3) | 114 (120) | 97.3 (99.0) |
| 1.25 | notifications | click | 16.4 (16.5) | 49.0 (49.1) | 32.8 (32.9) |
| 1.25 | notifications | shortcut | 16.4 (16.4) | 97.5 (97.6) | 81.7 (81.9) |
| 1.25 | power | click | 17.4 (17.4) | 48.8 (48.8) | 32.8 (32.9) |
| 1.25 | power | shortcut | 17.4 (17.6) | 97.3 (97.3) | 81.8 (82.0) |
| 1.25 | calculator | shortcut | 17.5 (17.7) | 98.0 (98.0) | 81.9 (82.0) |
| 1.25 | clipboard | shortcut | 17.5 (17.6) | 106 (114) | 81.7 (81.8) |
| 1.25 | network | click | 18.0 (18.2) | 65.6 (65.7) | 33.3 (33.3) |
| 1.25 | network | shortcut | 17.9 (17.9) | 97.7 (97.9) | 81.8 (81.8) |
| 1.25 | sound | click | 17.1 (17.1) | 65.6 (65.6) | 41.5 (49.7) |
| 1.25 | sound | shortcut | 17.0 (17.1) | 97.7 (97.8) | 81.9 (82.0) |
| 1.25 | bluetooth | click | 16.7 (16.7) | 65.3 (65.4) | 32.9 (33.0) |
| 1.25 | bluetooth | shortcut | 16.7 (16.7) | 97.6 (97.6) | 81.5 (81.7) |
| 1.25 | energy | click | 17.5 (17.5) | 66.1 (66.1) | 50.0 (50.1) |
| 1.25 | energy | shortcut | 17.6 (17.6) | 98.3 (98.3) | 82.7 (82.7) |
| 1.25 | system | shortcut | 17.1 (17.2) | 99.1 (101) | 82.6 (82.7) |
| 1.25 | media | click | 16.6 (16.7) | 65.2 (65.3) | 41.1 (49.2) |
| 1.25 | media | shortcut | 16.5 (16.5) | 97.4 (97.5) | 81.5 (81.5) |
| 1.25 | calendar | click | 16.6 (16.6) | 57.4 (65.4) | 41.5 (49.5) |
| 1.25 | calendar | shortcut | 16.6 (16.6) | 98.1 (98.2) | 81.7 (81.7) |
| 1.25 | **all** | click | 17.1 (18.2) | 65.4 (83.6) | 33.3 (67.2) |
| 1.25 | **all** | shortcut | 17.1 (17.9) | 97.7 (114) | 81.8 (95.6) |

## Repainted pixels

What each one declares to the compositor, with the full config.

| Scale | Scenario | Program | Frames/s | Pixels/s | Pixels per frame |
| --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | bloodshell | 0.00 | 0 | — |
| 1.25 | Idle | Quickshell OpenGL | 4.83 | 352,640 | 72,960 |
| 1.25 | Idle | Quickshell Vulkan | 3.67 | 267,520 | 72,960 |
| 1.25 | 10 changes per second | bloodshell | 62.0 | 164,784 | 2,658 |
| 1.25 | 10 changes per second | Quickshell OpenGL | 62.0 | 4,523,520 | 72,960 |
| 1.25 | 10 changes per second | Quickshell Vulkan | 61.7 | 4,499,200 | 72,960 |
| 1.25 | Music | bloodshell | 2.00 | 5,973 | 2,987 |
| 1.25 | Music | Quickshell OpenGL | 62.0 | 4,523,520 | 72,960 |
| 1.25 | Music | Quickshell Vulkan | 61.7 | 4,499,200 | 72,960 |

## Long use

Workspace changes, notifications, music and the 12 menus in a row, in rounds. PSS / private, in MB.

![Memory during long use](benchmarks/long.svg)

| Program | Minutes | At start | Minute 1 | Halfway | At end | Descriptors | Rounds |
| --- | --- | --- | --- | --- | --- | --- | --- |
| bloodshell | 2 | 11.3 / 10.0 | 18.8 / 17.4 | 18.8 / 17.4 | 19.6 / 18.2 | 21 → 21 | 11 |
| Quickshell OpenGL | 2 | 217 / 211 | 276 / 270 | 276 / 270 | 292 / 283 | 46 → 46 | 10 |

<!-- /data -->
