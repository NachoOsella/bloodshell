# Getting started

You need a Wayland compositor with `wlr-layer-shell`: Hyprland, Sway, niri or another. GNOME does not have it.

## Install

On Arch, Debian, Ubuntu, Fedora or openSUSE, run as your regular user:

```sh
curl -fsSL https://raw.githubusercontent.com/NachoOsella/bloodshell/main/install.sh | bash
```

The installer uses `sudo` for the package manager and creates a starter config without replacing an existing `init.lua`.
Start it in your Wayland session with `bloodshell run`.

### Manual installation

Each [release](https://github.com/NachoOsella/bloodshell/releases) has these files, for x86_64 and ARM of 64 bits. They need
glibc 2.34 or later: Debian 12, Ubuntu 22.04, Fedora 35 and what came after.

| | |
| --- | --- |
| Arch | `PKGBUILD`, in an empty folder: `makepkg -si` |
| Debian, Ubuntu | `sudo apt install ./bloodshell_*.deb` |
| Fedora | `sudo dnf install ./bloodshell-*.rpm` |
| openSUSE | `sudo zypper install --allow-unsigned-rpm ./bloodshell-*.rpm` |
| NixOS | The flake: `inputs.bloodshell.url = "github:NachoOsella/bloodshell"`, its `nixosModules.default` and `programs.bloodshell.enable = true` |
| Any other | From the `.tar.gz`: `sudo install -m755 bloodshell /usr/local/bin/` |

### From the source

`packaging/ubuntu.sh` installs what is needed on Ubuntu 24.04 and Debian 13. On another one, install
[Blood](https://github.com/anomalyco/blood) 0.0.25 and:

| | |
| --- | --- |
| Arch | `wayland libxkbcommon freetype2 harfbuzz fontconfig libpipewire libglvnd mesa gcc pkgconf python` |
| Fedora | `wayland-devel libxkbcommon-devel freetype-devel harfbuzz-devel fontconfig-devel pipewire-devel libglvnd-devel mesa-libgbm-devel gcc pkgconf python3` |

```sh
tools/build.sh
sudo install -m755 build/bloodshell /usr/local/bin/bloodshell
```

To try it without installing, `build/bloodshell` is enough instead of `bloodshell`. `nix build` does all of it by itself.

Each service uses what the system has, only if something reads it: PipeWire for the sound, UPower for the battery, NetworkManager
or iwd for Wi-Fi, BlueZ for Bluetooth and logind for the session. `http` uses `curl`.
Without one of them, only that service is off:

```sh
bloodshell doctor     # what this machine has, and how to get what it lacks
```

## A config to start from

```sh
bloodshell new        # in ~/.config/bloodshell, or in the folder that is given
bloodshell run
```

It writes a bar with a menu, and an `AGENTS.md` that tells a coding agent [how to go on](agents.md) and check what it
does. It touches nothing that was already there.

There are others to start from, which need a folder without a config:

```sh
bloodshell new --template full     # a whole desktop, in several files
bloodshell new --template          # which ones there are
```

### In the editor

With [lua-language-server](https://luals.github.io), which VS Code, Neovim, Zed, Helix and others use, the editor completes the
widgets, their properties and the services, shows what the documentation says of each one, and marks what is
badly written. It reads `types/bloodshell.lua` and `.luarc.json`, that `bloodshell new` leaves next to the config. For one that
already exists, or after an update:

```sh
bloodshell types      # in ~/.config/bloodshell, or in the folder that is given
```

## Running an example

```sh
bloodshell run examples/full
```

| | |
| --- | --- |
| [`minimal`](../examples/minimal/init.lua) | A short bar: workspaces, time, volume and battery. |
| [`full`](../examples/full/init.lua) | Bar with tray, menu, notifications, volume and brightness indicator, and launcher. |
| [`sway`](../examples/sway/init.lua) | A taskbar at the bottom, for Sway and niri. |
| [`widgets`](../examples/widgets/init.lua) | Rings, tabs, a calendar and the rest of the widgets, with a light and a dark theme. |
| [`first`](../examples/first/init.lua) | What `bloodshell new` writes. With `--template` it also writes `minimal`, `full` and `sway`. |
| [`integrations`](../examples/integrations/init.lua) | The weather, containers and failed services: the web, a command and D-Bus. |
| [`motion`](../examples/motion/init.lua) | What can move: springs, heights, cards that come and go, and a mark that slides. |
| [`drawing`](../examples/drawing/init.lua) | What can be drawn: gradients, shadows, turned text, shapes and blur. |

They are drawn in the [gallery](gallery.md). Stop it with `ctrl+c`. If another bar is already running, both show; if there is another notifications program, the
notifications still go to that one.

## The first bar

The config lives in `~/.config/bloodshell/init.lua`:

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return row { h = 30, pad_x = 12, bg = "#2e3440", text { "Hello" }, spacer(), text { time.format("%H:%M") } }
  end,
}
```

With `bloodshell run`, without a folder, it runs that one. There is no need to restart it: it reloads on save. If
something is wrong, the previous one keeps running and a notice appears with the file and the line.

Now a button with state. `ui` is a watched table: when it changes, whatever read it is redrawn.

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }
local ui = state { long = false }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 12, bg = "#2e3440",
      left = text { wm.window.title, max_w = 400 },
      center = button {
        text = time.format(ui.long and "%d/%m/%Y %H:%M" or "%H:%M"), h = 22, pad_x = 8, radius = 5, hover_bg = "#3b4252",
        on_click = function() ui.long = not ui.long end,
      },
      right = battery.available and text { battery.percent .. "%" } or nil,
    }
  end,
}
```

From here, it's a good idea to copy something from `examples/` and change it, with the [API](api.md) alongside: first
[nodes](api/nodes.md) and [widgets](api/widgets.md).

## Starting with the desktop

| | |
| --- | --- |
| Hyprland, in `hyprland.conf` | `exec-once = bloodshell run` |
| Sway | `exec bloodshell run` |
| niri | `spawn-at-startup "bloodshell" "run"` |
| systemd, if the session reaches `graphical-session.target` | `systemctl --user enable --now bloodshell`, that the packages bring |

## If it crashes

It opens again by itself, with the same process number, and says so in its output after the report of what happened.
The config starts over: only what is in [`persist`](api/state.md#what-survives) is still there. The programs that were
opened from it go on. If it had been open for less than 10 seconds it ends instead, so that it does not go on crashing
forever.

## Drawing with the graphics card

By default `bloodshell run` draws every window directly on the graphics card using **Vulkan 1.1** (precompiled SPIR-V shaders, push constants, exact swapchain buffer-age damage tracking, a 2 MB device-local image slab sub-allocator, and a 256 KB shared host ring buffer). Because Vulkan on Mesa avoids `libgallium` and `libLLVM`, the everyday bar stays around 7 MB PSS / 4 MB private dirty with the driver active.

If Vulkan is unavailable, bloodshell falls back to OpenGL ES 3. Without a hardware card (no `/dev/dri/renderD*`), if the driver only works in software, or if the driver stops working while the bar runs, bloodshell says so and draws on the CPU into shared memory. `bloodshell stats` tells which one is in use.

| | |
| --- | --- |
| `bloodshell run` | Draws on the graphics card (Vulkan 1.1, falling back to OpenGL ES 3, then CPU). |
| `bloodshell run --gpu` | Same as default, and also accepts a software driver. |
| `bloodshell run --cpu` | Draws on the CPU into shared memory and never loads a graphics driver. |

## Shortcuts

A config says its keys with [`shortcut`](api/basics.md#the-session), and `bloodshell binds` writes them in the words of Hyprland,
Sway or niri. What it registers with `ipc.on` can be called from any other one:

```
bindsym $mod+d exec bloodshell ipc call launcher toggle
```

## When something goes wrong

| | |
| --- | --- |
| `bloodshell check folder` | Checks the config without opening windows: errors, names and values that do not exist, and where they are. |
| `bloodshell shot folder out.png` | Draws it in an image, without a compositor. `bloodshell shot --help` says how to open a menu first, fill in a service or choose the size. |
| `bloodshell docs name` | What the documentation says of a widget, a property or a function. |
| `bloodshell doctor` | What this machine has for each service, and how to get what it lacks. |
| `bloodshell inspect` | The tree of each open window, with the measurements and position of each node. |
| `bloodshell stats` | Frames, memory and Lua time per window. |
| `bloodshell reload` | Reads the config again. |

Errors, and whatever the config writes with `print`, are printed to the terminal where it runs.
