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

<p align="center">
  <img src="docs/cover/bar.png" width="920" alt="A bar with workspaces, music, status and time; below it, the music menu and two notifications.">
</p>

## Performance

The same everyday configuration in both, on the same Intel Arc, at scale 1.25 and as each one comes: both draw with the
graphics card.

| | bloodshell | Quickshell |
| --- | ---: | ---: |
| Memory at rest | 8.8 MB | 165 MB |
| Startup | 49 ms | 239 ms |
| Opening the control center with a shortcut | 17 ms | 69 ms |
| CPU with 10 workspace changes per second | 5.9% | 10.9% |
| CPU with music playing | 0.3% | 7.6% |
| GPU while marking a region of the screen | 2.1% | 10.2% |

CPU and GPU include the compositor, which was Sway. Memory, startup and the control center were measured later than the
rest, after [loading the graphics driver only when a window needs it](docs/decisions.md#the-graphics-driver-is-loaded-only-when-a-window-needs-it).
What was not measured, the method and the raw data are in the [benchmarks](docs/benchmarks.md#current-default-against-quickshell).

<p align="center">
  <img src="docs/benchmarks/overview.svg" width="920" alt="Memory, startup, CPU and menu opening time of bloodshell vs. Quickshell. The numbers are in docs/benchmarks.md.">
</p>

<!-- scope -->
> [!NOTE]
> The chart is from an earlier run, inside Hyprland, when bloodshell drew with the CPU by default, which is now `--cpu`: 20
> startups and 5 runs of each scenario. In that run, opening the system menu or the control center with a shortcut took longer
> than in Quickshell; both have been made faster since. Everything it covers is in the [benchmarks](docs/benchmarks.md#earlier-comparison-inside-hyprland).
<!-- /scope -->

To measure it on your machine, without touching the open session:

```sh
bench/run --quick --hyprland --out bench/results/my-machine.jsonl
bench/report.py bench/results/my-machine.jsonl
```

## Install

You need a compositor with `wlr-layer-shell`: Hyprland, Sway, niri, river, labwc, Wayfire, COSMIC or KWin.

| | |
| --- | --- |
| Arch, Debian, Ubuntu, Fedora, openSUSE | The package of your distribution in each [release](https://github.com/NachoOsella/bloodshell/releases), for x86_64 and ARM. |
| Any other with glibc 2.34 | The `.tar.gz` of the same page: it is one file, `bloodshell`. |
| Nix | `nix run github:NachoOsella/bloodshell -- run` |
| From the source | `packaging/ubuntu.sh && tools/build.sh`, and [the packages of the other distributions](docs/getting-started.md#from-the-source). |

`bloodshell doctor` then tells what this machine has and how to get what it lacks.

To see it running:

```sh
bloodshell run examples/full
```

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
- **It works with the graphics card** when there is one: bars and menus are painted into buffers that the compositor's
  card reads directly, and large or constantly moving windows use OpenGL ES. Without a card, or with
  [`--cpu`](docs/getting-started.md#drawing-with-the-graphics-card), it uses the CPU and shared memory, and loads no driver.
- **At rest it gives back what it does not use:** the graphics driver, the font files, the spare buffers and what Lua left free.
- **Only what changed is repainted.** A new number costs the rectangle of that number, not the whole bar.
- **Animations run at the monitor's refresh rate**, and when they finish, nothing is left awake.

Each choice, with what was measured to make it, is in [decisions](docs/decisions.md).

## Commands

| | |
| --- | --- |
| `bloodshell run [folder]` | Runs the config. Without a folder, `~/.config/bloodshell`. |
| `bloodshell run --cpu [folder]` | Draws with the CPU into shared memory and never loads the graphics driver. |
| `bloodshell run --gpu [folder]` | Draws everything it can with OpenGL ES 3, even if the driver works in software. |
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
