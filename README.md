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

## Install

You need a compositor with `wlr-layer-shell`: Hyprland, Sway, niri, river, labwc, Wayfire, COSMIC or KWin. GNOME does not
have it. On Arch, Debian, Ubuntu, Fedora or openSUSE, run as your regular user:

```sh
curl -fsSL https://raw.githubusercontent.com/NachoOsella/bloodshell/main/install.sh | bash
bloodshell run
```

The installer uses your package manager and creates a starter config if you do not have one. For a whole desktop instead of
a bar: `bloodshell new --template full my-desktop`, and `bloodshell run my-desktop`. With Nix:
`nix run github:NachoOsella/bloodshell -- run`. For other distributions, manual packages and building from the source, see
[getting started](docs/getting-started.md#manual-installation).

### Let an agent do it

Paste this into a coding agent that can run commands on your machine, such as Claude Code or Codex:

```text
Install bloodshell (https://github.com/NachoOsella/bloodshell) on this machine and set up my desktop with it.
It is a toolkit for Wayland bars, menus and notifications, configured in Lua.

1. Look first, without changing anything: distribution, architecture, compositor, monitors, and which bar and
   notification daemon already run. It needs a Wayland compositor with wlr-layer-shell. If there is none
   (GNOME, X11), stop and tell me.
2. Ask me, in one message: what I want in the bar, which menus (launcher, sound, network, notifications...),
   the colors and font, and whether it replaces the bar and notification daemon I have now.
3. Read https://raw.githubusercontent.com/NachoOsella/bloodshell/main/install.sh, then run it as my user, not as
   root. If sudo needs my password, give me the command to run myself. If the installer does not support this
   distribution, follow https://github.com/NachoOsella/bloodshell/blob/main/docs/getting-started.md
4. Run `bloodshell doctor`. Tell me which services I need are missing, and ask before installing them.
5. The config is in ~/.config/bloodshell. If there is no init.lua, run `bloodshell new`. If there was one before
   you started, back it up. Read the AGENTS.md there if it exists, or `bloodshell docs agents`, and follow it.
   Look names up with `bloodshell docs <name>`: do not write them from memory. There are examples in
   https://github.com/NachoOsella/bloodshell/tree/main/examples
6. Write the config. Repeat until both are right: `bloodshell check --json ~/.config/bloodshell` has no problems,
   and the image of `bloodshell shot ~/.config/bloodshell /tmp/bloodshell.png` looks good. Open the menus too:
   `bloodshell shot --help` says how.
7. Back up the config of my compositor. Add `bloodshell run` to its autostart, and the shortcuts that
   `bloodshell binds COMPOSITOR` writes, without repeating keys that are taken. Disable the old bar and
   notification daemon only if I said so, and do not uninstall them.
8. Start `bloodshell run` detached from your terminal, and check it with `bloodshell inspect` and its output.
9. Tell me what you installed, which files you changed, where the backups are, and how to undo it.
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

- **Interface.** Bars, menus, overlays, notifications and normal windows, with [widgets](docs/api/widgets.md),
  [finished cards and dialogs](docs/api/kit.md), themes, animations and free drawing.
- **Desktop.** Workspaces, windows, live previews, shortcuts, launcher, tray, clipboard, screenshots, polkit, the login
  screen and screen lock (experimental).
- **Hardware.** Sound, brightness, battery, Bluetooth, network, sensors, CPU, graphics card, memory and disks.
- **Your own services.** Any program on D-Bus, web address or command, [in a file each](examples/integrations).
- **Live reload.** Changes show up on save. If the new config fails, the previous one keeps running and the error is on
  screen.
- **Tools.** Completion in the editor, and a config can be checked and drawn [without a screen](docs/agents.md).

<p align="center">
  <img src="docs/cover/menus.png" width="920" alt="Three menus: control center, network and sound.">
</p>

More in the [gallery](docs/gallery.md).

## Performance

The same everyday configuration in both, on Intel Core Ultra 9 288V (Intel Arc), inside Hyprland at scale 1.25:

| | bloodshell (Vulkan) | Quickshell OpenGL | Quickshell Vulkan |
| --- | ---: | ---: | ---: |
| Memory at rest (PSS) | 5.26 MB | 104 MB | 104 MB |
| Card memory at rest (GTT) | 27.5 MB | 20.4 MB | 104 MB |
| Startup | 49.7 ms | 150 ms | 133 ms |
| Opening a menu with a shortcut (median) | 16.8 ms | 66.8 ms | 58.1 ms |
| CPU, 10 workspace changes/s (bar + Hyprland) | 3.38% | 3.30% | 3.08% |
| CPU, scrolling the clipboard (bar + Hyprland) | 8.27% | 13.6% | 12.4% |

From a quick run: 5 startups and 1 full run of each scenario. The full tables, where bloodshell loses, the method and how to
measure it on your machine are in the [benchmarks](docs/benchmarks.md#quickshell-comparison).

It draws with Vulkan 1.1, and falls back to OpenGL ES 3 or the CPU. Only what changed is repainted, and without changes
there is no frame. The reasons are in [decisions](docs/decisions.md).

## Commands

| | |
| --- | --- |
| `bloodshell run [folder]` | Runs the config. Without a folder, `~/.config/bloodshell`. `--cpu` draws without the graphics card. |
| `bloodshell new [folder]` | Writes a first config, a guide for coding agents, and what an editor needs. `--template full` writes a whole desktop. |
| `bloodshell check [folder]` | Tests the config without opening windows. |
| `bloodshell shot [folder] out.png` | Draws it in an image, without a compositor. |
| `bloodshell docs [name]` | The documentation of this version. |
| `bloodshell doctor` | What this machine has for each service, and how to get what it lacks. |

`bloodshell --help` lists the rest: `ipc`, `binds`, `inspect`, `stats`, `reload` and others.

## Status

> [!WARNING]
> bloodshell is new, and Blood is pre-alpha. The Lua API may change between versions.

The integration tests run in Sway, and the benchmarks in Hyprland. niri is experimental, and labwc has only windows and
workspaces. What has been tested, and what is missing: [status](docs/status.md).

## Contributing

Open pull requests against `dev`. [CONTRIBUTING.md](CONTRIBUTING.md) has the workflow, the tests and what to put in a bug
report.

## License

[MIT](LICENSE). The typefaces of the charts, in `bench/fonts`, are OFL.
