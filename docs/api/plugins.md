# Plugins

A piece of a shell that somebody else can put in theirs: a folder with a `plugin.lua`. It says what it is called, what
it needs from outside, what can be set, and where it goes.

## Using them

```sh
bloodshell search weather     # the known ones
bloodshell add ana/weather    # says what it asks for, and installs it if you answer yes
bloodshell add https://codeberg.org/ana/weather.git#v2
bloodshell update             # brings what is new; if one asks for more than before, it asks again
bloodshell remove ana/weather
```

The version of each one stays in `plugins.lock`, next to `init.lua`: take it with your config, and `bloodshell add`
without a name installs the same ones on another computer. The config says where they are seen:

```lua
plugins { ["ana/weather"] = { city = "Córdoba" }, ["ana/dock"] = false }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 32, reserve = true,
  view = function(monitor)
    return bar_layout { h = 32, bg = "bg", center = text { time.format("%H:%M") }, right = slot { "bar.right", gap = 6, info = { monitor = monitor.name } } }
  end,
}
ipc.on("settings", "plugins", function() plugins.show() end)
```

| | |
| --- | --- |
| `slot "bar.right"` | Everything the plugins have for that place, in a row, or nothing. It also takes a table: `slot { "bar.right", gap, vertical, order = { ids }, only = { ids }, except = { ids }, info = { ... }, wrap = f(node, id) }`, and the properties of any node. `info` is what the plugin receives. |
| `contributions(name)` | What they have for a place that is not drawn as it is, such as `launcher`: a list of `{ id, run }`. |
| `plugins { [id] = { setting = value } }` | The settings that the config fixes, or `false` for one that is not wanted. What is chosen in the window wins. |
| `plugins.show(id)` | The window with all of them, made from what each one says. Also `bloodshell ipc call plugins show`. |
| `plugins.list` | For a window of your own: `id`, `name`, `description`, `version`, `author`, `icon`, `on`, `error`, `needs` in words, `settings` with their `value`, and `dir`. |
| `plugins.set(id, name, value)`, `plugins.enable(id, on)` | What the window does. `set` returns `false` if the value does not fit. |

What is chosen is stored in `~/.local/state/bloodshell/plugins.json`.

## Making one

```sh
bloodshell plugin new ana/weather
bloodshell run weather        # alone, in a shell that has every place, and it follows each change
bloodshell add ./weather      # links it into your config
```

```lua
plugins {}
-- plugin.lua
local function now() return time.format("%H:%M") end
local mine = {
  id = "ana/clock", api = 1, name = "Clock", version = "1.0.0",
  needs = { services = { "clipboard" } },
  settings = { big = { type = "switch", default = false, label = "Bigger" } },
  slots = { ["bar.right"] = function(info) return chip { text = now(), size = settings.big and 16 or 13 } end },
}
-- return plugin(mine)
```

| | |
| --- | --- |
| `plugin { ... }` | What `plugin.lua` returns. |

| Field | |
| --- | --- |
| `id` | `"owner/name"`: the owner is the one of the repository. |
| `api` | `1`: the version of what is written here. A plugin that asks for a newer one is not loaded, and says so. |
| `name`, `description`, `version`, `author`, `home`, `license`, `icon` | For whoever looks at it. |
| `slots` | `{ [place] = function(info) }`, or `{ view = f, order = -1 }` to go before others. |
| `needs` | [What it uses from outside](#what-it-can-reach). |
| `settings` | [What can be chosen](#settings). |
| `provides` | `{ brightness = { ... } }`: takes the place of one of the engine's services, with what [`service`](integrations.md#service) takes. For hardware or programs that the engine does not know. |

The files next to it load with `require "part"`, and `paths.plugin` is its folder, for images. It is drawn best with
the [kit](kit.md) and the [colors of the theme](state.md#a-theme-for-everything): that way it looks like the shell it is
put in.

## Places

A config can have any place it wants, but these mean the same everywhere:

| Place | `info`, and what is returned |
| --- | --- |
| `bar.left`, `bar.center`, `bar.right` | `{ monitor, height, vertical }`. A `chip`, or something as high as it. |
| `control.tiles` | `{ width }`. A `tile`, for the panel of quick settings. |
| `desktop` | `{ monitor }`. A `card`, over the wallpaper. |
| `launcher` | It is not drawn: it receives what has been written, and returns a list of `{ label, detail, icon, on_click }`. |

Windows of its own work as in a config. A `popup` or `menu` without `parent` hangs from whichever window has the node
of `anchor_to`, because the plugin does not know which one that is.

## Settings

| `type` | |
| --- | --- |
| `text`, `path`, `color` | |
| `secret` | Shown as dots. It is stored as text in a file that only the user can read. |
| `number` | With `min` and `max` it is a slider, in steps of `step`. |
| `switch` | |
| `choice` | One of `options = { "a", { "b", "What is read" } }`. |

All of them take `default`, `label`, `help`, `placeholder` and `order`. The plugin reads them in `settings.name`, and a
view that reads one runs again when it changes.

## What it can reach

Each plugin has its own globals: it does not see those of the config, nor those of another plugin, and what it changes
in `string` or `table` is only its own. It stores things in folders of its own: `persist`, `paths.state`, `paths.cache`
and `paths.data`. The rest has to be in `needs`, or using it is an error that says which line is missing:

| `needs` | |
| --- | --- |
| `http = { "api.open-meteo.com", "*.example.org" }` | Hosts it asks. Redirections to others are not followed. |
| `dbus = { "org.freedesktop.login1", "org.kde.*" }` | Names it talks to. |
| `exec = { "nvidia-smi" }` | Programs it runs. A command written as a text runs `sh`. `true` is any. |
| `files = { "~/Notes" }` | Folders and files outside its own. |
| `services = { "network" }` | Services of the engine. |
| `env = { "EDITOR" }` | Variables. `HOME`, `LANG` and `XDG_*` are always there. |
| `screen = true` | `capture`. |

An entry that starts with `$` is a setting: `http = { "$server" }` allows the address that the user writes.

**It is a fence, not a wall.** It keeps an honest plugin honest, and tells you what one does before you install it. But
a plugin with `exec` can do whatever you can, and nobody has tried to break the rest on purpose. Install the ones whose
author you would trust with a program.

If a plugin fails, in a view, in a function or in an endless loop, it is turned off, the reason shows in the window and in
the log, and the rest of the shell goes on.

## Sharing it

A repository with `plugin.lua` at its root is enough: `bloodshell add owner/name` looks for it in GitHub. To be found by
`search`, or if it is in a folder or somewhere else, add a line to
[`plugins/index.json`](../../plugins/index.json) with a pull request. There is no server: it is that file.
