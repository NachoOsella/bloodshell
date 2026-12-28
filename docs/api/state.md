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
| `theme { name = color }` | The names can be used as any color, with their opacity after a slash: `"accent/40"`. One can be defined in terms of another. Called again it changes the ones it brings, and everything is painted again without running the views. A number is a measure: with `gap = 8`, any property can say `gap = "gap"`. A function is worked out again each time the theme changes. |
| `styles { name = { ... } }` | Properties for `style = "name"` or `style = { "one", "two" }`. What the node says itself wins, and then the last of the list. A style can have a `style` too. |
| `mix(a, b, k)` | A color between two, from 0 to 1: 0.5. |
| `lighten(color, k)`, `darken(color, k)` | Towards white or black, from 0 to 1: 0.1. |
| `contrast(a, b)` | How much two colors can be told apart, from 1 to 21. A text needs 4.5. |

They are loaded only if the config names them.

## A theme for everything

The [kit](kit.md) and the [plugins](plugins.md) do not know your colors: they use these names. A `theme` that gives some
of them changes how all of that looks, and the ones it does not give are worked out from those.

| Name | |
| --- | --- |
| `bg`, `surface`, `raised` | What is behind, a box on it, and something on the box. |
| `ink`, `muted`, `line` | Text, text that matters less, and borders. |
| `accent`, `on_accent`, `soft`, `on_soft` | What is active, and a quieter version, each with what is read on it. |
| `danger`, `on_danger`, `warning`, `success`, `shadow` | |
| `radius_s`, `radius`, `radius_l` | 6, 12 and 20. |
| `gap_s`, `gap`, `gap_l` | 4, 8 and 16. |
| `size_s`, `size`, `size_l` | Of the text: 11, 13 and 17. |

`palette` makes all the colors from one, or from the wallpaper, for light and for dark, so that what goes on top of
something can always be read. It can also write them for the other programs:

```lua
palette { seed = "#8839ef", dark = true, write = { "gtk", "kitty" } }
ipc.on("theme", "toggle", function() palette { dark = not palette.dark } end)
ipc.on("theme", "wallpaper", function(path) palette { image = path } end)
```

| | |
| --- | --- |
| `palette { image, seed, dark, write, on_change }` | From an image or a color. Called again it changes only what it brings. `on_change(palette)` runs afterwards. |
| `palette.dark`, `palette.image`, `palette.seed` | How it is now, for a view. |
| `palette.colors` | The colors by their names in Material: `primary`, `surface_container`, `on_surface_variant`... |

Each entry of `write` makes a file that is written only if it changes, and nothing of yours is touched: it is that
program's config that has to include it.

| Entry | File, and the line for its config |
| --- | --- |
| `"gtk"` | `gtk-3.0/bloodshell.css` and `gtk-4.0/bloodshell.css`. In `gtk.css`: `@import url("bloodshell.css");` |
| `"kitty"` | `kitty/bloodshell.conf`. `include bloodshell.conf` |
| `"hyprland"` | `hypr/bloodshell.conf`. `source = bloodshell.conf`, and then `$primary`. There is a `.lua` too. |
| `"sway"` | `sway/bloodshell`. `include bloodshell`, and then `$primary` |
| `"css"` | `bloodshell/colors.css`, with `--primary` and the rest. |
| `{ from = file, to = file, run = command }` | A template of yours, relative to the config. `run` goes after writing: `{ "pkill", "-USR1", "kitty" }`. |

Templates are those of [matugen](https://github.com/InioX/matugen): `{{colors.primary.default.hex}}`, with `default`,
`dark` or `light`, and `hex`, `hex_stripped`, `rgb`, `rgba`, `hsl`, `red`, `green` or `blue`. Also `{{image}}`, `{{mode}}`,
`<* for name, value in colors *>` with `<* endfor *>`, and the filters `set_alpha`, `lighten`, `darken` and
`set_lightness`. Its conditions are not understood.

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
