# State

A view is a function that returns what has to be shown. The engine records which data it read and runs it again
when one of them changes: you never need to ask for a redraw.

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }
local ui = state { count = 0 }

local counter = component(function(props)
  local mine = remember(function() return state { clicks = 0 } end)
  return button {
    text = props.name .. ": " .. mine.clicks,
    on_click = function() mine.clicks = mine.clicks + 1; ui.count = ui.count + 1 end,
  }
end)

window {
  name = "bar", anchor = { "top", "left", "right" }, height = 30,
  view = function() return row { gap = 12, counter { name = "One" }, counter { name = "Two" }, text { ui.count } } end,
}
watch(function() return ui.count end, function(now, before) print(before, now) end)
```

| | |
| --- | --- |
| `state { a = 1 }` | A watched table. Writing a value equal to the current one wakes nobody. A list inside it is not watched: to change it, assign a new one. |
| `component(function(props))` | A part that runs again on its own, without the view that contains it. Useful for things that change often. In a list, `props.key` says which is which. |
| `remember(function)` | A value of its own for this instance, which survives the view running again. It must always be called in the same order. |
| `watch(read, function(now, before))` | Reports when what `read` returns changes. Does not call on startup. Returns something with `stop()`. |
| `defaults { font, size, color }` | The font of the texts that do not say otherwise. Goes once, at the beginning. |

## Theme and styles

`theme` gives a name to the colors, and `styles` to groups of properties. Both work in any node of any file.

```lua
theme { base = "#1e1e2e", ink = "#cdd6f4", accent = "#89b4fa", line = "ink/15" }
styles {
  card = { pad = 12, radius = 12, bg = "base", border = "line" },
  alert = { border = "accent", loop = { opacity = 0.6 } },
}
window {
  name = "x",
  view = function() return col { style = { "card", "alert" }, gap = 4, text { "Hello", color = "accent" }, row { h = 8, bg = mix("base", "accent", 0.3) } } end,
}
ipc.on("theme", "light", function() theme { base = "#eff1f5", ink = "#4c4f69" } end)
```

| | |
| --- | --- |
| `theme { name = color }` | The names can be used as any color, with their opacity after a slash: `"accent/40"`. One can be defined in terms of another. Called again it changes the ones it brings, and everything is painted again without running the views. With [`image_colors`](basics.md#everything-else), it comes from the wallpaper. |
| `styles { name = { ... } }` | Properties for `style = "name"` or `style = { "one", "two" }`. What the node says itself wins, and then the last of the list. A style can have a `style` too. |
| `mix(a, b, k)` | A color between two, from 0 to 1: 0.5. |
| `lighten(color, k)`, `darken(color, k)` | Towards white or black, from 0 to 1: 0.1. |

`theme`, `mix`, `lighten` and `darken` are loaded only if the config names them.

## What survives

`state` is emptied when the config is reloaded. These two are used the same way, but they last longer:

```lua
local tabs = keep("tabs", { page = 1 })
local settings = persist("settings", { night = false, volume = 40 })
print(settings.night, tabs.page)
```

| | |
| --- | --- |
| `keep(name, defaults)` | Survives a reload, and is lost when the program closes. |
| `persist(name, defaults)` | It is also stored, as JSON, in `~/.local/state/bloodshell/settings.json`. The name can be a full path. It is written when something changes, and twice per second at most. |

They hold numbers, texts, booleans, and tables of them. A new field in `defaults` appears by itself in what was
already stored.
