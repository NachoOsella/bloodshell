# Benchmarks

Quickshell vs. bloodshell with the same content, on the same machine, alternating the order. There are two comparisons,
one for each way of drawing, and they are not mixed.

<!-- summary -->
> [!NOTE]
> What follows is a **rehearsal** (`--quick`): 5 startups and one run of each scenario, at scale 1.25, in a container
> without a graphics card. Everything draws in software, which is the worst case of OpenGL, Vulkan and `--gpu`.
> Quickshell 0.3.2 is the Nixpkgs build, not the Arch package. Other work was running on the machine during part of it,
> and the engine is the one from before "Less work per frame and per change". The complete run has not been done yet.
<!-- /summary -->

## How to repeat it

```sh
tools/build.sh
bench/run --dots ~/DotFiles-V4 --hyprland --out bench/results/my-machine.jsonl
bench/report.py --docs bench/results/my-machine.jsonl
```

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

`--card` and `--hyprland` are about how the **compositor** draws. They are not the `--gpu` of `bloodshell run`, which is about
how bloodshell draws.

## What is compared

The same everyday configuration, complete: the Quickshell one from the dotfiles, unchanged, and its port to Lua. Drawing with
the processor and drawing with the graphics card spend different things, so each program is only compared with the ones that
draw in the same way:

| Comparison | bloodshell | Against |
| --- | --- | --- |
| Drawing with the CPU | `bloodshell`, the default | Quickshell software: `QT_QUICK_BACKEND=software`, Qt draws with the CPU and does not load the graphics driver |
| Drawing with the graphics card | `bloodshell --gpu`, OpenGL ES | Quickshell OpenGL, its default, and Quickshell Vulkan (`QSG_RHI_BACKEND=vulkan`), each one separately |

Each comparison has its own goals, tables and charts, and the scales 1.25 and 1 go apart. There is no overall winner.
At the end there is a short table with what each one does when installed, bloodshell with the CPU against Quickshell with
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

## Goals

| Scale | Measure | Goal | bloodshell | Quickshell as it comes | Best Quickshell | Met |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Memory (PSS) | 4× less | 12.7 MB | 199 MB, 15.6× less | 99.1 MB, 7.8× less (software) | yes |
| 1.25 | Startup | 3× less | 32.2 ms | 317 ms, 9.8× less | 229 ms, 7.1× less (software) | yes |
| 1.25 | CPU, 10 changes/s | 3× less | 2.04% | 13.9%, 6.8× less | 5.39%, 2.6× less (software) | **no**, yes against the default |
| 1.25 | Idle CPU | under 0.3% | 0.02% | 0.68% | 0.16% (software) | yes |
| 1.25 | Open a menu with click, p95 | 30 ms or less, and less than Quickshell | 17.7 ms | 78.8 ms, 4.5× less | 33.8 ms, 1.9× less (software) | yes |
| 1.25 | Open a menu with shortcut, p95 | 30 ms or less, and less than Quickshell | 18.2 ms | 132 ms, 7.2× less | 81.7 ms, 4.5× less (software) | yes |

![bloodshell and the best Quickshell at scale 1.25](benchmarks/full-1.25.svg)

![The five programs at scale 1.25](benchmarks/programs-1.25.svg)

## Machine

| What | Measured with |
| --- | --- |
| Processor | Intel(R) Xeon(R) Processor @ 2.60GHz, 4 cores |
| Graphics card | none |
| Rendering of Quickshell and the compositor | software |
| System | Ubuntu 24.04.5 LTS, Linux 6.18.44-fc-v5705 |
| Compositor | sway version 1.12 |
| Quickshell | Quickshell 0.3.2 (revision tag-v0.3.2, distributed by Nixpkgs) |
| bloodshell | 838bdf2 |
| Dotfiles | 929caf7 |
| Idle and changes per run | 10 s and 5 s |
| Date | 2026-12-26 14:28 |

## Times

In milliseconds: median and, in parentheses, p95.

| Scale | ms | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Startup | 32.2 (32.3) | 74.5 (78.9) | 317 (326) | 287 (298) | 229 (234) |
| 1.25 | Startup with an empty disk cache | 77.1 (82.8) | 250 (252) | 875 (906) | 859 (932) | 509 (516) |
| 1.25 | From a workspace change to the bar | 32.1 (32.2) | 32.1 (32.2) | 48.1 (48.6) | 48.3 (48.6) | 32.3 (32.4) |
| 1.25 | From saving the config to the bar | 75.6 (75.9) | 75.5 (76.1) | 164 (177) | 161 (173) | 163 (175) |
| 1.25 | Open a menu with click | 17.0 (17.7) | 17.0 (17.7) | 65.4 (78.8) | 33.0 (66.5) | 32.8 (33.8) |
| 1.25 | Open a menu with shortcut | 16.9 (18.2) | 17.1 (120) | 97.7 (132) | 81.6 (82.7) | 65.7 (81.7) |

## CPU

Percentage of one core, with the children. Median of the runs and, in parentheses, p95.

| Scale | Scenario | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | 0.02 (0.02) | 0.03 (0.03) | 0.68 (0.68) | 0.67 (0.67) | 0.16 (0.16) |
| 1.25 | 10 changes per second | 2.04 (2.04) | 5.27 (5.27) | 13.9 (13.9) | 15.1 (15.1) | 5.39 (5.39) |
| 1.25 | 60 changes per second | 5.95 (5.95) | 8.97 (8.97) | 17.4 (17.4) | 18.9 (18.9) | 8.20 (8.20) |
| 1.25 | Music | 0.22 (0.22) | 0.31 (0.31) | 10.4 (10.4) | 14.5 (14.5) | 4.95 (4.95) |
| 1.25 | Pointer along the bar | 0.91 (0.91) | 2.41 (2.41) | 9.23 (9.23) | 10.7 (10.7) | 3.90 (3.90) |
| 1.25 | Changing the volume | 1.14 (1.14) | 2.52 (2.52) | 10.9 (10.9) | 11.9 (11.9) | 3.93 (3.93) |
| 1.25 | Clicking in the calculator | 2.25 (2.25) | 8.79 (8.79) | 34.9 (34.9) | 38.3 (38.3) | 6.97 (6.97) |
| 1.25 | Scrolling the clipboard | 2.26 (2.26) | 12.7 (12.7) | 40.1 (40.1) | 42.4 (42.4) | 11.1 (11.1) |
| 1.25 | Marking a region of the screen | 4.43 (4.43) | 29.9 (29.9) | 225 (225) | 253 (253) | 30.9 (30.9) |
| 1.25 | 20 notifications in a row | 2.50 (2.50) | 11.3 (11.3) | 18.9 (18.9) | 19.1 (19.1) | 7.50 (7.50) |
| 1.25 | Two monitors, idle | 0.03 (0.03) | 0.02 (0.02) | 0.11 (0.11) | 0.11 (0.11) | 0.12 (0.12) |
| 1.25 | Two monitors, 10 changes per second | 2.93 (2.93) | 9.58 (9.58) | 24.5 (24.5) | 27.1 (27.1) | 7.40 (7.40) |

## Memory

PSS with the children, in MB, at the end of each scenario of the same life.

| Scale | Scenario | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | 12.7 (12.7) | 117 (117) | 199 (199) | 177 (177) | 99.1 (99.1) |
| 1.25 | 10 changes per second | 11.0 (11.0) | 117 (117) | 201 (201) | 177 (177) | 99.2 (99.2) |
| 1.25 | 60 changes per second | 11.1 (11.1) | 117 (117) | 201 (201) | 178 (178) | 99.7 (99.7) |
| 1.25 | Music | 11.2 (11.2) | 116 (116) | 200 (200) | 181 (181) | 99.6 (99.6) |
| 1.25 | Pointer along the bar | 13.6 (13.6) | 116 (116) | 198 (198) | 181 (181) | 99.9 (99.9) |
| 1.25 | Changing the volume | 13.7 (13.7) | 116 (116) | 231 (231) | 195 (195) | 100 (100) |
| 1.25 | Clicking in the calculator | 15.8 (15.8) | 118 (118) | 243 (243) | 208 (208) | 102 (102) |
| 1.25 | Scrolling the clipboard | 18.4 (18.4) | 123 (123) | 243 (243) | 209 (209) | 104 (104) |
| 1.25 | Marking a region of the screen | 48.8 (48.8) | 164 (164) | 280 (280) | 255 (255) | 121 (121) |
| 1.25 | 20 notifications in a row | 39.6 (39.6) | 155 (155) | 223 (223) | 209 (209) | 112 (112) |
| 1.25 | Two monitors, idle | 13.5 (13.5) | 117 (117) | 249 (249) | 205 (205) | 106 (106) |
| 1.25 | Two monitors, 10 changes per second | 14.4 (14.4) | 117 (117) | 234 (234) | 204 (204) | 107 (107) |

| Scale | Idle | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Private memory, MB | 11.6 | 115 | 190 | 171 | 92.3 |
| 1.25 | Threads | 2.00 | 11.0 | 21.0 | 22.0 | 11.0 |
| 1.25 | Libraries loaded | 32.0 | 67.0 | 155 | 150 | 134 |
| 1.25 | Processes started | 0.00 | 0.00 | 1.00 | 1.00 | 1.00 |

## What it costs the compositor

CPU of Sway, as a percentage of one core.

| Scale | Scenario | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | 0.00 (0.00) | 0.00 (0.00) | 0.07 (0.07) | 0.07 (0.07) | 0.00 (0.00) |
| 1.25 | 10 changes per second | 1.00 (1.00) | 0.98 (0.98) | 1.66 (1.66) | 1.61 (1.61) | 1.71 (1.71) |
| 1.25 | 60 changes per second | 1.00 (1.00) | 0.92 (0.92) | 1.64 (1.64) | 1.61 (1.61) | 1.72 (1.72) |
| 1.25 | Music | 0.02 (0.02) | 0.02 (0.02) | 1.40 (1.40) | 1.66 (1.66) | 1.78 (1.78) |
| 1.25 | Pointer along the bar | 1.22 (1.22) | 1.18 (1.18) | 1.76 (1.76) | 1.82 (1.82) | 1.77 (1.77) |
| 1.25 | Changing the volume | 0.82 (0.82) | 0.78 (0.78) | 1.58 (1.58) | 1.66 (1.66) | 1.53 (1.53) |
| 1.25 | Clicking in the calculator | 1.41 (1.41) | 1.39 (1.39) | 3.15 (3.15) | 3.19 (3.19) | 3.50 (3.50) |
| 1.25 | Scrolling the clipboard | 1.80 (1.80) | 1.82 (1.82) | 7.95 (7.95) | 8.05 (8.05) | 8.41 (8.41) |
| 1.25 | Marking a region of the screen | 1.74 (1.74) | 2.09 (2.09) | 13.2 (13.2) | 13.6 (13.6) | 15.9 (15.9) |
| 1.25 | 20 notifications in a row | 1.23 (1.23) | 1.33 (1.33) | 2.74 (2.74) | 2.69 (2.69) | 2.70 (2.70) |
| 1.25 | Two monitors, idle | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) | 0.00 (0.00) |
| 1.25 | Two monitors, 10 changes per second | 1.22 (1.22) | 1.45 (1.45) | 2.55 (2.55) | 2.64 (2.64) | 2.23 (2.23) |

## Wakeups

Times per second that it wakes up the processor.

| Scale | Scenario | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle | 1.00 (1.00) | 1.00 (1.00) | 60.5 (60.5) | 96.0 (96.0) | 11.2 (11.2) |
| 1.25 | 10 changes per second | 133 (133) | 940 (940) | 1,213 (1,213) | 2,236 (2,236) | 714 (714) |
| 1.25 | 60 changes per second | 188 (188) | 1,013 (1,013) | 1,370 (1,370) | 2,395 (2,395) | 841 (841) |
| 1.25 | Music | 16.4 (16.4) | 34.0 (34.0) | 1,366 (1,366) | 2,199 (2,199) | 676 (676) |
| 1.25 | Pointer along the bar | 119 (119) | 461 (461) | 1,058 (1,058) | 1,631 (1,631) | 668 (668) |
| 1.25 | Changing the volume | 102 (102) | 527 (527) | 1,502 (1,502) | 2,249 (2,249) | 577 (577) |
| 1.25 | Clicking in the calculator | 143 (143) | 964 (964) | 1,365 (1,365) | 2,352 (2,352) | 757 (757) |
| 1.25 | Scrolling the clipboard | 55.8 (55.8) | 368 (368) | 1,340 (1,340) | 2,331 (2,331) | 721 (721) |
| 1.25 | Marking a region of the screen | 180 (180) | 1,099 (1,099) | 1,449 (1,449) | 2,079 (2,079) | 3,192 (3,192) |
| 1.25 | 20 notifications in a row | 88.8 (88.8) | 644 (644) | 874 (874) | 1,395 (1,395) | 447 (447) |
| 1.25 | Two monitors, idle | 0.90 (0.90) | 0.90 (0.90) | 4.20 (4.20) | 5.10 (5.10) | 7.50 (7.50) |
| 1.25 | Two monitors, 10 changes per second | 134 (134) | 1,729 (1,729) | 2,304 (2,304) | 4,346 (4,346) | 826 (826) |

## Opening each menu

From the click, or from launching the shortcut's command, until the screen changes. Median and p95, in ms.

![Time to open each menu](benchmarks/menus-1.25.svg)

| Scale | Menu | With | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.25 | control center | click | 17.2 (17.2) | 17.0 (17.0) | 78.8 (78.8) | 66.5 (66.5) | 33.3 (33.3) |
| 1.25 | control center | shortcut | 16.9 (16.9) | 17.0 (17.0) | 104 (104) | 82.4 (82.4) | 81.5 (81.5) |
| 1.25 | notifications | click | 16.4 (16.4) | 16.3 (16.3) | 48.9 (48.9) | 32.9 (32.9) | 32.8 (32.8) |
| 1.25 | notifications | shortcut | 16.3 (16.3) | 16.3 (16.3) | 97.2 (97.2) | 64.8 (64.8) | 64.6 (64.6) |
| 1.25 | power | click | 17.2 (17.2) | 17.1 (17.1) | 65.0 (65.0) | 32.7 (32.7) | 32.5 (32.5) |
| 1.25 | power | shortcut | 17.1 (17.1) | 17.2 (17.2) | 132 (132) | 81.4 (81.4) | 64.9 (64.9) |
| 1.25 | calculator | shortcut | 17.2 (17.2) | 17.3 (17.3) | 97.6 (97.6) | 81.7 (81.7) | 62.4 (62.4) |
| 1.25 | clipboard | shortcut | 18.2 (18.2) | 18.4 (18.4) | 98.6 (98.6) | 82.7 (82.7) | 66.4 (66.4) |
| 1.25 | network | click | 17.7 (17.7) | 17.7 (17.7) | 65.6 (65.6) | 49.1 (49.1) | 33.4 (33.4) |
| 1.25 | network | shortcut | 17.5 (17.5) | 17.6 (17.6) | 97.8 (97.8) | 81.6 (81.6) | 65.4 (65.4) |
| 1.25 | sound | click | 17.0 (17.0) | 17.0 (17.0) | 65.7 (65.7) | 33.3 (33.3) | 33.2 (33.2) |
| 1.25 | sound | shortcut | 16.9 (16.9) | 16.9 (16.9) | 97.7 (97.7) | 81.5 (81.5) | 81.7 (81.7) |
| 1.25 | bluetooth | click | 16.7 (16.7) | 16.6 (16.6) | 48.9 (48.9) | 32.9 (32.9) | 32.8 (32.8) |
| 1.25 | bluetooth | shortcut | 16.6 (16.6) | 16.7 (16.7) | 97.4 (97.4) | 81.0 (81.0) | 81.5 (81.5) |
| 1.25 | energy | click | 17.4 (17.4) | 17.4 (17.4) | 65.9 (65.9) | 50.2 (50.2) | 33.8 (33.8) |
| 1.25 | energy | shortcut | 17.3 (17.3) | 17.4 (17.4) | 98.0 (98.0) | 82.1 (82.1) | 66.0 (66.0) |
| 1.25 | system | shortcut | 16.8 (16.8) | 120 (120) | 101 (101) | 82.3 (82.3) | 68.4 (68.4) |
| 1.25 | media | click | 16.5 (16.5) | 16.4 (16.4) | 65.2 (65.2) | 33.0 (33.0) | 32.6 (32.6) |
| 1.25 | media | shortcut | 16.4 (16.4) | 16.6 (16.6) | 97.5 (97.5) | 81.3 (81.3) | 64.7 (64.7) |
| 1.25 | calendar | click | 16.6 (16.6) | 16.5 (16.5) | 65.4 (65.4) | 33.0 (33.0) | 32.6 (32.6) |
| 1.25 | calendar | shortcut | 16.5 (16.5) | 16.5 (16.5) | 88.2 (88.2) | 81.5 (81.5) | 61.0 (61.0) |

## Repainted pixels

What each one declares to the compositor.

| Scale | Scenario | bloodshell | bloodshell --gpu | Quickshell OpenGL | Quickshell Vulkan | Quickshell software |
| --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Idle, frames/s | 0.00 | 0.20 | 0.80 | 5.00 | 0.20 |
| 1.25 | Idle, pixels/s | 0 | 540 | 58,368 | 364,800 | 14,592 |
| 1.25 | 10 changes per second, frames/s | 62.0 | 62.0 | 61.8 | 61.8 | 61.8 |
| 1.25 | 10 changes per second, pixels/s | 164,784 | 164,784 | 4,508,928 | 4,508,928 | 4,508,928 |
| 1.25 | Music, frames/s | 2.20 | 1.80 | 61.8 | 61.8 | 61.8 |
| 1.25 | Music, pixels/s | 5,718 | 4,704 | 4,508,928 | 4,508,928 | 4,508,928 |

## Long use

Workspace changes, notifications, music and the 12 menus in a row, in rounds. PSS / private, in MB.

![Memory during long use](benchmarks/long.svg)

| Program | Minutes | At start | Minute 1 | Halfway | At end | Descriptors | Rounds |
| --- | --- | --- | --- | --- | --- | --- | --- |
| bloodshell | 2 | 11.3 / 10.0 | 18.4 / 17.0 | 18.4 / 17.0 | 20.5 / 19.4 | 21 → 21 | 12 |
| bloodshell --gpu | 2 | 116 / 114 | 140 / 138 | 140 / 138 | 144 / 143 | 22 → 22 | 11 |
| Quickshell OpenGL | 2 | 219 / 213 | 276 / 270 | 276 / 270 | 290 / 284 | 45 → 45 | 10 |
| Quickshell software | 2 | 95.3 / 90.1 | 106 / 101 | 106 / 101 | 114 / 108 | 47 → 47 | 11 |

## No change on screen

The control screenshot did not see the change in: Quickshell OpenGL, pointer along the bar at 1.25, Quickshell software, pointer along the bar at 1.25, bloodshell --gpu, pointer along the bar at 1.25, bloodshell, pointer along the bar at 1.25.

<!-- /data -->
