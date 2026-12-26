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
bench/run --dots ~/DotFiles-V4 --gpu --out bench/results/my-machine.jsonl
bench/report.py --docs bench/results/my-machine.jsonl
```

It takes about three and a half hours. If it stops, the same command picks up where it left off; `--quick` gives an
idea in 15 minutes. On Arch you need:

```sh
sudo pacman -S --needed sway grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

To have `report.py --docs` also regenerate the charts: `python-fonttools python-brotli`.

It does not touch the open session or the Quickshell in use: each run starts its own headless compositor, its own D-Bus
buses, its own PipeWire and a fake computer ([bench/world](../bench/world)) with a battery, Wi-Fi, Bluetooth, a media
player and Hyprland workspaces. That way both bars show the same thing in every run.

`--hyprland` uses a nested Hyprland instead of Sway, to also measure what it uses. **It could not be tested:** the
container where the engine was built has no graphics card and Hyprland does not start. If the monitor is not set up as
requested, the run stops and says so.

## How it is measured

- **Content.** The minimal bar has 25 elements and is the same in both. The full config is the dotfiles one: the
  Quickshell one, unchanged, and the one in `bloodshell/`.
- **Startup.** A separate program watches one pixel of the screen and records when it changes. It does not depend on
  what the bar says. The first round fills both programs' caches and is not counted.
- **CPU.** CPU time of the process and its children, including the ones that start and exit in the meantime.
- **Memory.** PSS and private, adding up the children.
- **10 and 60 changes per second.** The minimal bar changes a counter. The full one switches workspace, which in both
  triggers the same animation.
- **Menus.** A virtual pointer clicks the pill, or the same command that a shortcut runs is executed. Time is counted
  until the first different pixel. On a 60 Hz screen, between 0 and 16 ms is waiting for the frame.
- **Control.** In each run with changes, screenshots are compared: if the bar did not change on screen, it is noted.
- **Vulkan.** Quickshell is measured with OpenGL, which is what it uses, and with Vulkan. The goals are compared against
  the better of the two.

<!-- data -->
<!-- /data -->
