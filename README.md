<p align="center">
  <img src="docs/cover/header.svg" width="920" alt="bloodshell: bars, menus, notifications and overlays for Wayland. Engine in Blood, configuration in Lua.">
</p>

<p align="center">
  <a href="docs/getting-started.md">Getting started</a> ·
  <a href="docs/api.md">API</a> ·
  <a href="docs/gallery.md">Gallery</a> ·
  <a href="docs/benchmarks.md">Benchmarks</a> ·
  <a href="docs/status.md">Status</a>
</p>

bloodshell is a toolkit for building the desktop on Wayland: the bar, the menus, the notifications, the volume and
brightness indicators, the launcher. The interface is written in Lua and you see it as soon as you save, without
compiling. The engine is a single binary, written in [Blood](https://github.com/anomalyco/blood).

https://github.com/user-attachments/assets/82027aa7-6873-4ad1-b3f4-a1047daa11a2

<p align="center">
  <img src="docs/cover/bar.png" width="920" alt="A bar with workspaces, music, status and time; below it, the music menu and two notifications.">
</p>

## Performance

The same everyday configuration in both, on Intel Core Ultra 9 288V (Intel Arc) inside Hyprland at scale 1.25, as each one
comes: bloodshell draws directly with Vulkan 1.1, Quickshell with OpenGL (and separately with Vulkan).

| | bloodshell (Vulkan) | Quickshell OpenGL | Quickshell Vulkan |
| --- | ---: | ---: | ---: |
| Memory at rest (PSS) | 6.96 MB | 104 MB | 104 MB |
| Private memory at rest | 6.74 MB | 77.8 MB | 83.7 MB |
| Card memory at rest (GTT) | 27.5 MB | 20.4 MB | 104 MB |
| Startup | 49.7 ms | 150 ms | 133 ms |
| Config reload | 37.6 ms | 87.6 ms | 104 ms |
| Workspace reaction | 16.7 ms | 16.7 ms | 16.7 ms |
| Opening a menu with a shortcut (median / p95) | 16.8 / 17.5 ms | 66.8 / 83.6 ms | 58.1 / 83.8 ms |
| CPU, 10 workspace changes/s (bar + Hyprland) | 2.31% | 3.30% | 3.08% |
| CPU, scrolling the clipboard (bar + Hyprland) | 7.47% | 13.6% | 12.4% |
| CPU, marking a region (bar + Hyprland) | 9.47% | 12.0% | 12.3% |
| GPU of the bar, marking a region | 1.02% | 3.19% | 3.22% |

All 24 menu openings (12 menus by click and shortcut) land in one 60 Hz frame (`16.3` to `17.6 ms`). What was measured,
where bloodshell loses, the method and the raw data are in the [benchmarks](docs/benchmarks.md#quickshell-comparison).

<p align="center">
  <img src="docs/benchmarks/overview.svg" width="920" alt="Memory, startup, CPU and menu opening time of bloodshell (Vulkan) vs. Quickshell. The numbers are in docs/benchmarks.md.">
</p>

<!-- scope -->
> [!NOTE]
> Measured inside Hyprland at scale 1.25 with `bench/run --quick --hyprland --scale 1.25` (5 startups and 1 full run of each
> scenario per backend; raw data in [`bench/results/2026-12-28-vulkan-hyprland.jsonl`](bench/results/2026-12-28-vulkan-hyprland.jsonl)).
> Full tables, CPU/GPU breakdown, binary size, detailed `smaps` memory profile and compositor-free microbenchmarks are in
> [benchmarks](docs/benchmarks.md).
<!-- /scope -->

To measure it on your machine, without touching the open session:

```sh
bench/run --quick --hyprland --out bench/results/my-machine.jsonl
bench/report.py bench/results/my-machine.jsonl

# Fast local benchmarks (binary size, smaps/GTT memory breakdown, compositor-free microbenchmarks):
bench/size.py build/bloodshell
bench/micro.py build/bloodshell
bench/mem.py build/bloodshell
bench/compare.py BEFORE AFTER --only size,micro,mem
```

## Install

You need a compositor with `wlr-layer-shell`: Hyprland, Sway, niri, river, labwc, Wayfire, COSMIC or KWin.

On Arch, Debian, Ubuntu, Fedora or openSUSE, run as your regular user:

```sh
curl -fsSL https://raw.githubusercontent.com/NachoOsella/bloodshell/main/install.sh | bash
```

The installer uses your package manager for dependencies and creates a starter config if you do not already have one.

| | |
| --- | --- |
| Arch, Debian, Ubuntu, Fedora, openSUSE | The package of your distribution in each [release](https://github.com/NachoOsella/bloodshell/releases), for x86_64 and ARM. |
| Any other with glibc 2.34 | The `.tar.gz` of the same page: it is one file, `bloodshell`. |
| Nix | `nix run github:NachoOsella/bloodshell -- run` |
| From the source | `packaging/ubuntu.sh && tools/build.sh`, and [the packages of the other distributions](docs/getting-started.md#from-the-source). |

Run `bloodshell run` in your Wayland session. If you installed manually, run `bloodshell new` first to create a config.
`bloodshell doctor` shows which optional services are available and what they need.

## A bar

This, in `~/.config/bloodshell/init.lua`, is a complete bar on each monitor:

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 12, bg = "#2e3440",
      left = text { wm.window.title, max_w = 400 },
      center = text { time.format("%H:%M"), weight = 600 },
      right = battery.available and text { battery.percent .. "%" } or nil,
    }
  end,
}
```

There are no subscriptions or refreshes: the engine records which data each view read and rebuilds only that view when
they change. Reading `battery` turns on the battery service; if nobody reads it, it does not run.

[Getting started](docs/getting-started.md) picks up from here: its own state, buttons, shortcuts and startup with the
desktop.

## What it includes

- **Windows.** Bars, menus and submenus that close on an outside click, overlays, notifications and normal windows, per
  monitor, with native fractional scaling.
- **Widgets.** Rows, columns, lists, text fields, sliders, tabs, rings, a calendar, images, SVG icons, charts and
  animations.
- **Themes and styles.** Colors and sets of properties with a name, or a whole palette from the wallpaper, also for GTK and the
  terminal. Changing the theme paints everything again without running the config.
- **A kit.** Cards, chips, tiles, menus and dialogs that are already finished and take the colors of your theme.
- **Open to the rest of the system.** Any program on D-Bus, any address of the web and any command, as services of your own
  that behave like the native ones: [three of them](examples/integrations), in a file each.
- **Drawing.** Gradients, soft shadows, text at any angle, polygons, SVG curves and background blur.
- **Desktop.** Workspaces and windows from Hyprland, Sway, niri and others, live previews, global shortcuts, screen lock
  (experimental) and the login screen.
- **Hardware.** Sound with its level meters, brightness of the laptop and of monitors on a cable, battery, Bluetooth, CPU, graphics
  card, sensors, memory, disks, and the network with iwd or NetworkManager.
- **Apps.** Notifications, tray, music players, launcher, clipboard, screenshots and polkit permissions.
- **Live reload.** Changes show up on save. If the new config fails, the previous one keeps running, with the file and
  the line of the error on screen.
- **Help while writing.** The editor completes every property and service, says what each one does and marks the names that do not
  exist, with [lua-language-server](docs/getting-started.md#in-the-editor).
- **Made for coding agents too.** A config can be checked, drawn in an image and looked up in the documentation from the
  command line, [without a screen](docs/agents.md).
- **Contained failures.** An error or an infinite loop in one view does not bring down the others.

<p align="center">
  <img src="docs/cover/menus.png" width="920" alt="Three menus: control center, network and sound.">
</p>

<p align="center">
  <img src="docs/cover/drawing.png" width="720" alt="A window with cards that show gradients, shadows, turned text, polygons, curves and a clock.">
</p>

That window is [about 70 lines of Lua](examples/drawing/init.lua), without images.

<p align="center">
  <img src="docs/cover/widgets.png" width="560" alt="A window with rings, sliders, bars of sound, tabs, a group of buttons, badges and a calendar.">
</p>

And [these are the widgets](examples/widgets/init.lua). The image comes from `bloodshell shot`.

## How it performs

- **One process and one loop.** Nothing is polled at intervals when the system can notify it. Without changes there is
  no frame.
- **Bare-metal Vulkan by default:** draws directly on the graphics card with Vulkan 1.1 (precompiled SPIR-V, no
  `libgallium`/`libLLVM`), falling back to OpenGL ES 3, or CPU + shared memory without a card or with
  [`--cpu`](docs/getting-started.md#drawing-with-the-graphics-card).
- **At rest it gives back what it does not use:** the graphics driver, the font files, the spare buffers and what Lua left free.
- **Only what changed is repainted.** A new number costs the rectangle of that number, not the whole bar.
- **Animations run at the monitor's refresh rate**, and when they finish, nothing is left awake.

Each choice, with what was measured to make it, is in [decisions](docs/decisions.md).

## Commands

| | |
| --- | --- |
| `bloodshell run [folder]` | Runs the config on the graphics card (Vulkan 1.1, falling back to OpenGL ES 3 / CPU). Without a folder, `~/.config/bloodshell`. |
| `bloodshell run --gpu [folder]` | Same as default, and also accepts a software driver. |
| `bloodshell run --cpu [folder]` | Draws with the CPU into shared memory and never loads a graphics driver. |
| `bloodshell new [folder]` | Writes a first config, a guide for coding agents, and what an editor needs. |
| `bloodshell types [folder]` | Only that last part, for a config that exists: the editor completes, explains and marks the names that are wrong. |
| `bloodshell check [folder]` | Tests the config without opening windows. With `--json`, for a program. |
| `bloodshell shot [folder] out.png` | Draws it in an image, without a compositor. |
| `bloodshell docs [name]` | The documentation of this version. |
| `bloodshell reload` | Reads it again. |
| `bloodshell ipc call <group> <function>` | Calls a function of the config, for example from a shortcut. `ipc list` shows them all. |
| `bloodshell ipc listen <group> <event>` | Writes what the config reports with `ipc.emit`. |
| `bloodshell doctor` | What this machine has for each service, and how to get what it lacks. |
| `bloodshell binds [compositor]` | The keys of the config, for the file of the compositor. |
| `bloodshell inspect` | The tree of each window, with measurements. |
| `bloodshell stats` | Frames, pixels, memory and Lua time per window. |
| `bloodshell quit`, `bloodshell version` | Closes it, and which one it is. |

## Compatibility

| Compositor | |
| --- | --- |
| Sway | Where all the tests run. |
| Hyprland | Full service. The benchmarks ran inside it; the integration tests use a simulated one. |
| niri | Experimental: workspaces, windows, keyboard layout and monitors, tested with a simulated one. |
| labwc | Windows, and workspaces through the generic protocol. Tested without a screen. |

> [!WARNING]
> bloodshell is new, and Blood is pre-alpha. The Lua API may change between versions. What has been tested, with what,
> and what is missing: [status](docs/status.md).

## Documentation

- [Getting started](docs/getting-started.md): installing, the first bar, and what to do when something goes wrong.
- [Lua API](docs/api.md): windows, widgets and services, each with an example that is tested automatically.
- [Examples](examples): `first`, `minimal`, `full`, `sway`, `drawing` and `widgets`.
- [For agents](docs/agents.md): how to write a config, check it and see it without a screen.
- [Compared with Quickshell](docs/quickshell.md): what there is in both, what is missing here, and what only this has.
- [Benchmarks](docs/benchmarks.md) · [Decisions](docs/decisions.md) · [C layers](docs/ffi.md) · [Status](docs/status.md)

## Contributing

A bug is resolved faster with the compositor version, the output of `bloodshell run` and the shortest config that
repeats it. If it is a drawing problem, add `bloodshell inspect`.

Both must pass before each commit; they also need `shellcheck` and `sway`:

```sh
tools/ci.sh        # checks, tests, builds and verifies examples and documentation
tests/all.sh     # integration tests, each one in a headless Sway
```

The engine is in `engine/`, the Lua VM in `vendor/lua` and the performance bench in `bench/`.

## License

[MIT](LICENSE). The typefaces of the charts, in `bench/fonts`, are OFL.
