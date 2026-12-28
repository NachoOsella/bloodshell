# Lua API

The config is a folder with `init.lua`. It is Lua 5.1 without `io`, `os`, `load` or coroutines, so it cannot
block the engine while it waits for something: for outside work there are [processes and files](api/basics.md).

- `require("theme")` loads `theme.lua` from that folder, and `require("bar.clock")` loads `bar/clock.lua`. With
  `require("menus." .. name)`, the whole folder is loaded.
- It reloads itself on save. If something fails, the previous version keeps running and the error shows on
  screen, with file and line.
- `bloodshell check folder` checks it without opening windows, and `bloodshell shot folder out.png` draws it.
- `bloodshell docs` has these pages, and `bloodshell docs name` finds a property, a widget or a function.

For the first bar: [getting started](getting-started.md). Full configs: [`examples/`](../examples).

| Page | What is in it |
| --- | --- |
| [Windows](api/windows.md) | `window`, `popup`, `overlay` and `toast_stack` |
| [For agents](agents.md) | How to write, check and see a config without a screen |
| [State](api/state.md) | `state`, `component`, `remember`, `watch`, `defaults`, `theme`, `palette`, `styles` |
| [Nodes](api/nodes.md) | Sizes, colors, animation and the events any node accepts |
| [Widgets](api/widgets.md) | `row`, `text`, `button`, `slider`, `input`, `list`, `ring`, `tabs`, `calendar` and the rest |
| [Basics](api/basics.md) | Processes, files, time, IPC and utilities |
| [Kit](api/kit.md) | `card`, `chip`, `tile`, `field`, `menu`, `dialog` and other pieces that are already finished |
| [Plugins](api/plugins.md) | Installing them, giving them a place, and making one |
| [Integrations](api/integrations.md) | `service`, `dbus` and `http`: to reach what has no service here |
| [Services](api/services.md) | How to use all of them, and which page each one is on |
| [System](api/system.md) | `system`, `brightness`, `battery`, `power` |
| [Sound](api/sound.md) | `audio`, `media` |
| [Network](api/network.md) | `network`, `bluetooth` |
| [Programs](api/programs.md) | `apps`, `clipboard`, `notifications`, `tray` |
| [Compositor](api/compositor.md) | `wm`, `windows`, `hypr`, `sway` |
| [Permissions](api/permissions.md) | `polkit`: the window that asks for the administrator password |
| [Screen lock](api/lock.md) | `lock_screen`, `session_lock` and `lock`. Experimental and off |
| [Login screen](api/greeter.md) | `greetd`: the user, the password and the session to start |

`tools/docs.py` compares these pages with the engine and runs their examples: everything listed exists, and
everything that exists is listed.
