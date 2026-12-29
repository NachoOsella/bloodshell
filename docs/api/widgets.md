# Widgets

All of them also accept the properties of [any node](nodes.md).

The ones that have colors take them from the [theme](state.md#a-theme-for-everything) if it has the names `accent`,
`line`, `ink`, `muted` or `danger`, so with a `palette` there is nothing to say. Otherwise they are the ones written here.

## `row`, `col` and `stack`

In a row, in a column, and one on top of the other.

```lua
col { gap = 4, row { gap = 8, text { "a" }, text { "b" } }, stack { row { h = 20, bg = "#333333" }, text { "on top" } } }
```

## `grid`

```lua
grid { cols = 7, gap = 2, text { "M" }, text { "T" }, text { "W" } }
```

| | |
| --- | --- |
| `cols` | How many columns, all the same width. |

## `bar_layout`

Three parts, with the middle one truly centered as long as the sides allow it.

```lua
bar_layout { h = 30, bg = "#1d2021", left = text { "left" }, center = text { "center" }, right = row { text { "right" } } }
```

| | |
| --- | --- |
| `left`, `center`, `right` | One node each. Any of them can be missing, or be a component that gives nothing: the others keep their place. |

## `spacer`

`spacer()` takes up whatever is left over; `spacer(8)` takes exactly that much.

```lua
row { w = 200, text { "a" }, spacer(), text { "b" }, spacer(8), text { "c" } }
```

## `text`

`text { "hello" }`. One line, cut off with an ellipsis if it does not fit.

```lua
text { "<b>Title</b> and text", markup = true, lines = 3, size = 13, weight = 500, color = "#ebdbb2", max_w = 240 }
```

| | |
| --- | --- |
| `text` | The text, if it is not given as a child. |
| `font`, `size`, `weight`, `italic` | Font. `weight` goes from 100 to 900; `"normal"` is 400 and `"bold"`, 700. |
| `text_align` | `start`, `center` or `end`. |
| `lines` | How many lines it uses at most: 1. |
| `elide` | `false` cuts it off without an ellipsis. |
| `markup` | Understands `<b>`, `<i>`, `<br>` and entities; other tags are stripped. |
| `reserve` | Reserves this text's width, so the neighbors do not move: `reserve = "100%"`. |
| `tnum` | Numbers all take the same width. It is on by default. |
| `leading`, `tracking` | Line height, in multiples of the font size, and space between letters in pixels. |

## `icon`

A symbol from an icon font, centered in a square so it does not move its neighbors. It is a `text`.

```lua
icon { "󰥔", size = 16, font = "Symbols Nerd Font" }
```

## `image`

PNG, JPEG, WebP, GIF, SVG and the PPM that `capture` writes. With only one size, the other comes from the aspect
ratio.

```lua
image { src = "/usr/share/pixmaps/debian-logo.png", w = 24, h = 24, radius = 4 }
```

```lua
image { src = "cat.gif", w = 64, h = 64, play = true }
```

| | |
| --- | --- |
| `src` | A path, a `file://` URL, or the `"mem:..."` that services provide. For an icon by name: `apps.icon("firefox")`. |
| `fit` | `"cover"` fills the space and crops what is left over. With `"contain"`, the usual one, the whole image fits. |
| `tint` | A color: of the image only its shape is kept, all in that color. For one-color icons, such as the symbolic SVG ones; `hover_color` changes it with the pointer over it. It does not apply to one that plays or is live. |
| `blur` | Blurs the image itself, in logical pixels (up to 200). Useful for a blurred wallpaper on `lock_screen`, and cached so it costs nothing after the first draw. |
| `play` | `true`: an animated GIF moves, as many times as it says. Otherwise its first frame is shown. It costs nothing while it cannot be seen, and it can depend on the state: `play = ui.open`. |

## `preview`

What is on another monitor or in another window, live: for a window switcher or an overview.

```lua
local all = { gap = 10 }
for i, w in ipairs(windows.list) do
  all[i] = preview { key = w.id, window = w.id, w = 200, h = 120, radius = 6, on_click = function() windows.focus(w.id) end }
end
row(all)
```

| | |
| --- | --- |
| `window` | The `id` of one in [`windows.list`](compositor.md#windows). |
| `monitor` | Or the name of a monitor. |
| `fps` | At most how many times per second it is renewed: 10. If nothing changes, nothing is copied. |

It is an `image`: it has the same `fit`, and with only `w` or only `h` it keeps the shape of the original. The
copying stops when the window that shows it closes. It goes through memory, not through the card: a 1920x1200
monitor that changes all the time costs about 3 % of a core at 10 per second, and 9 MB while it is shown.

Windows need Hyprland, or Sway 1.11 or later. In the others the space stays empty.

## `button`

A centered row, with the hand pointer. Otherwise it behaves like a `row`.

```lua
button { text = "OK", h = 26, pad_x = 10, radius = 6, bg = "#32302f", hover_bg = "#45403d", on_click = function() print("yes") end }
```

| | |
| --- | --- |
| `text` | What it says. It can also have children. |
| `color`, `font`, `size`, `weight` | Font of that text. |

## `slider`

From 0 to 1. Handles dragging and the mouse wheel. Children go on top of the fill.

```lua
slider { value = audio.volume, on_change = audio.set_volume, w = 160, h = 10, radius = 5, color = "#a9b665", track = "#3c3836" }
```

| | |
| --- | --- |
| `value` | Where it is. It does not move by itself: the config has to change it in `on_change`. |
| `on_change`, `on_done` | `f(value)` while it moves, and when it is released. |
| `step` | How much it changes with each wheel step: 0.05. |
| `snap` | Rounds to multiples of this value. |
| `color`, `track` | Fill and background. |
| `knob`, `knob_color` | Width and color of a knob at the end of the fill. |
| `fill_animate` | Milliseconds the fill takes to move. While it is dragged, it goes with the pointer. |
| `fill_ease` | How the fill advances: a curve or a spring, as `ease` of [a node](nodes.md#animation). |

## `switch`

```lua
switch { on = bluetooth.enabled, on_toggle = bluetooth.set_enabled, color = "#a9b665" }
```

| | |
| --- | --- |
| `on` | Whether it is on. |
| `on_toggle` | `f(new)`. |
| `color`, `track`, `knob_color` | On color, off track and knob color. |

## `input`

A field to write in. It understands the usual keys: `ctrl+a`, `ctrl+c`, `ctrl+v`, `ctrl+w`, arrows, Home and End.
Its window needs `keyboard`.

```lua
input { placeholder = "Search", focus = true, w = 200, h = 32, pad_x = 10, bg = "#282828", on_submit = function(t) print(t) end }
```

| | |
| --- | --- |
| `text` | What it has written. If given, the config is in charge: update it in `on_change`. |
| `placeholder`, `placeholder_color` | What is shown when it is empty. |
| `password` | Shows dots and does not allow copying. |
| `multiline` | Several lines: as many as `lines` says are seen, 4 otherwise. Enter writes one, and `ctrl+Enter` is `on_submit`. |
| `focus` | Takes the keyboard when it appears. |
| `on_change`, `on_submit` | `f(text)` on each change, and on Enter. |
| `selection_color` | Background of the selected text. |

## `meter`

A bar gauge.

```lua
meter { value = battery.percent / 100, w = 80, h = 6, radius = 3, color = "#a9b665", track = "#3c3836" }
```

| | |
| --- | --- |
| `value` | From 0 to 1. |
| `color`, `track` | Fill and background. |
| `vertical` | Upright. |
| `fill_animate`, `fill_ease` | Milliseconds the fill takes to move, upright too, and with which curve or spring. |

## `graph`

```lua
graph { points = { 0.1, 0.4, 0.3, 0.8, 0.6 }, w = 120, h = 30, color = "#7daea3", fill = "#7daea340" }
```

| | |
| --- | --- |
| `points` | Heights from 0 to 1, spread across the width. |
| `color`, `fill` | Line, and fill below it. |

## `canvas`

Loose shapes, in pixels from its corner. Needs a size.

```lua
canvas { w = 40, h = 40, draw = {
  { "arc", 20, 20, 16, 0, 1, "#3c3836", 4 }, { "arc", 20, 20, 16, 0, 0.7, "#a9b665", 4 }, { "circle", 20, 20, 3, "#ffffff" },
} }
```

| | |
| --- | --- |
| `draw` | The list of shapes, in order. |

| Shape | |
| --- | --- |
| `{ "line", x1, y1, x2, y2, color, thickness }` | With round ends. |
| `{ "rect", x, y, width, height, color, radius }` | |
| `{ "circle", x, y, radius, color }` | |
| `{ "arc", x, y, radius, from, to, color, thickness }` | From 0 to 1 turn, starting at the top and clockwise. It can go past the top: from -0.1 to 0.1. |
| `{ "polygon", { x1, y1, x2, y2, ... }, color, thickness }` | Filled or, with `thickness`, only its outline. |
| `{ "path", "M 0 0 Q 20 40 40 0", color, thickness }` | Lines and curves, written like the `d` of an SVG. Filled or, with `thickness`, traced. |
| `{ "text", x, y, text, color }` | Centered on that point. It accepts `size`, `weight`, `font`, `align` and `rotate`, which turns it around the point. |

The color can be a [gradient](nodes.md#look), and all of them accept `shadow = { x, y, blur, color }`.
[`examples/drawing`](../../examples/drawing/init.lua) uses everything.

## `scroll`

Content taller than its space, which moves with the wheel. Needs `h` or `max_h`.

```lua
scroll { h = 40, text { "one" }, text { "two" }, text { "three" }, text { "four" } }
```

| | |
| --- | --- |
| `on_scroll` | `f(y)`: how far it has scrolled, in pixels. |
| `scroll_step` | Only calls `on_scroll` when it crosses a multiple of this size. |
| `reveal` | `{ y, height }`: when it changes, it scrolls just enough for that stretch to be in view. |

## `list`

For long lists: it builds only the rows that are visible.

```lua
list { items = apps.list, row = 32, h = 320, selected = 1, render = function(app, i) return row { h = 32, text { app.name } } end }
```

| | |
| --- | --- |
| `items` | The list. If the items have `key` or `id`, each row keeps its place. |
| `render` | `f(item, i)` builds a row. |
| `row` | Height of each row, or `f(item, i)` if they are not all the same. |
| `h` | Maximum height; with few rows it measures less. |
| `gap` | Space between rows. |
| `selected` | The number of the chosen one, which is kept in view. |
| `mark` | What is drawn behind the chosen one, and slides to the next: `{ bg = "#3c3836", radius = 6, animate = 160, ease = { spring = 32 } }`. The rows go without a background. It takes any property of [a node](nodes.md). |
| `w`, `grow` | Width. It does not take the other node properties: they go on whatever surrounds it. |

## `ring`

A progress bar around a circle, with its content in the middle.

```lua
row { gap = 12,
  ring { value = 0.7, size = 48, thick = 5, color = "#a9b665", round = true, text { "70" } },
  ring { value = 0.4, size = 48, from = -0.35, to = 0.35, color = { "#a9b665", "#ea6962", angle = 90 } },
}
```

| | |
| --- | --- |
| `value` | From 0 to 1. |
| `size`, `thick` | Diameter, 32, and thickness, 4. |
| `color`, `track` | The part that is done, and the rest. `track = false` leaves the rest out. |
| `from`, `to` | Where it starts and ends, in turns from the top: 0 and 1. From -0.35 to 0.35 it is a gauge. |
| `round` | Round ends. |

## `spinner`

For what is being waited for. The engine turns it, without running Lua.

```lua
row { gap = 8, spinner { size = 16, color = "#89b4fa" }, text { "Connecting" } }
```

| | |
| --- | --- |
| `size`, `thick`, `color` | 16, 2 and white. |
| `time` | Milliseconds per turn: 900. |

## `bars`

A bar for each value, such as the levels of the sound or the use of each core.

```lua
bars { values = { 0.2, 0.7, 1, 0.5 }, w = 40, h = 20, color = { "#ea6962", "#a9b665" } }
```

| | |
| --- | --- |
| `values` | A list, from 0 to 1. |
| `w`, `h`, `gap` | The space they share, and what goes between them. |
| `color`, `radius` | Of each bar. |
| `align` | Where they grow from: `end`, the bottom, is the usual one; `center` or `start`. |

## `corner`

The piece that is missing for a bar to join the edge of the screen in a curve. Colored like the bar, it goes right below
it, in a window with `click_through = "background"` and more `height` than what it reserves.

```lua
row { corner { at = "top_left", size = 14, color = "#1d2021" }, spacer(), corner { at = "top_right", size = 14, color = "#1d2021" } }
```

| | |
| --- | --- |
| `at` | The corner that is filled: `top_left`, `top_right`, `bottom_right` or `bottom_left`. |
| `size`, `color` | 12 and black. |

## `divider`

A line across a column or, with `vertical`, across a row.

```lua
col { w = 120, gap = 6, text { "One" }, divider {}, text { "Two" } }
```

| | |
| --- | --- |
| `thick`, `color` | 1, and a faint white. |
| `vertical` | Between the items of a row. |

## `badge`

A number or a word in a pill. With 0, an empty text or nothing there is no badge.

```lua
row { gap = 6, text { "Updates" }, badge { 12, bg = "#ea6962" } }
```

| | |
| --- | --- |
| `size`, `weight`, `color` | Of the text: 10, 700 and white. |

## `tabs`

Several options and one chosen, with a mark that slides from one to another.

```lua
tabs { items = { "Day", "Week" }, selected = 1, w = 180, on_select = function(i) print(i) end }
```

| | |
| --- | --- |
| `items` | Texts or nodes. They share the width. |
| `selected`, `on_select` | The number of the chosen one, and `f(i)` when another is clicked. |
| `active_bg`, `active_color` | The mark, and the text on it. |
| `size`, `color` | Of the other texts. |

## `calendar`

One month, by weeks.

```lua
calendar { year = 2026, month = 12, cell = 28, active_bg = "#89b4fa", on_pick = function(day) print(day) end }
```

| | |
| --- | --- |
| `year`, `month` | Which one. Without them, the current one. |
| `today` | The day that is marked, `{ year, month, day }`. Without it, today. |
| `on_pick` | `f(day)`, when one is clicked. |
| `sunday` | `true`: weeks start on Sunday, and `false` on Monday. Without it, as in the language of the system. |
| `days` | The seven names, in order: `{ "Mo", "Tu", ... }`. Without them, in the language of the system. |
| `cell`, `size` | Width and height of each day, 28, and size of its text, 12. |
| `color`, `weak`, `active_bg`, `active_color` | Of the days, of the names, and of the marked day. |

`ring` and the ones below it are loaded only if the config names one.
[`examples/widgets`](../../examples/widgets/init.lua) uses all of them.
