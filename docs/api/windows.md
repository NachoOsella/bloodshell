# Windows

They are declared when the config loads, once each. `visible` and `view` run again only when something they read
changes.

## Properties of all of them

| | |
| --- | --- |
| `name` | Name for `bloodshell inspect`, and so a menu can say which window it hangs from. |
| `view` | `function(monitor)` that returns the node to draw. `monitor` has `name`, `width` and `height`. |
| `visible` | `function(monitor)` or a fixed value. Without it, it is always in view. |
| `each` | `"monitor"`: one per monitor. |
| `monitor` | Or the name of one. Without `each` or `monitor` it goes on the first one. |
| `width`, `height` | In logical pixels, or `function(monitor)`, which is checked when it opens. A missing one is measured from the content. |

## `window`

Attached to an edge, using `wlr-layer-shell`.

```lua
window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor) return row { h = 30, pad_x = 10, bg = "#1d2021", text { monitor.name } } end,
}
```

| | |
| --- | --- |
| `anchor` | List of edges: `top`, `bottom`, `left`, `right`. With two opposite ones it stretches, and the compositor sets that size; with none it sits in the center. |
| `margin` | A number or `{ top, right, bottom, left }`. Counted from the space another bar already reserved. |
| `reserve` | `true` reserves its height so windows do not cover it. A number reserves that amount: useful for a bar on the side. |
| `layer` | `background`, `bottom`, `top` (the usual one) or `overlay`. |
| `keyboard` | `none` (the usual one), `on_demand` or `exclusive`. |
| `on_key` | `function(key, text)`: `"a"`, `"Escape"`, `"Return"`, `"ctrl+n"`, `"shift+Tab"`. It does not receive what an `input` edits. |
| `click_through` | Clicks pass through to what is behind. |
| `namespace` | The name the compositor's rules see it by. Otherwise, `bloodshell`. |

## `overlay`

The same as `window`, with `layer = "overlay"`: above everything, even a fullscreen window.

```lua
overlay {
  name = "banner", anchor = { "bottom" }, margin = { bottom = 90 }, click_through = true,
  view = function() return row { pad = 12, radius = 8, bg = "#1d2021", text { "Volume 50%" } } end,
}
```

## `popup`

A menu that hangs from another window, centered under one of its nodes. If it does not fit on the screen, it is
shifted.

```lua
local ui = state { open = false }
window {
  name = "bar", anchor = { "top", "left", "right" }, height = 30,
  view = function()
    return row { button { key = "menu", text = "Menu", on_click = function() ui.open = not ui.open end } }
  end,
}
popup {
  name = "menu", parent = "bar", anchor_to = "menu", offset = 4, width = 240, keyboard = true,
  visible = function() return ui.open end,
  on_close = function() ui.open = false end,
  view = function() return col { pad = 12, bg = "#1d2021", text { "Hello" } } end,
}
```

| | |
| --- | --- |
| `parent` | The `name` of the window it hangs from. It has to be on the same monitor: if the bar is `each`, the menu too. |
| `anchor_to` | The `key` of the node it opens under, or `function(monitor)`. Without it, the center. |
| `offset` | Distance from the bar's edge. |
| `keyboard` | `true`: keys go to the menu while it is open, and a click outside closes it. |
| `on_close` | A click outside happened, or Escape if there is no `on_key`. Closing it is up to the config: change what `visible` reads. |
| `on_key` | As in `window`. With it, you also have to handle Escape. |

## `toast_stack`

A stack of toasts: they slide in, out and rearrange with animation. It accepts what `window` accepts, and `visible`
hides the whole stack.

```lua
local ui = state { toasts = { { id = 1, text = "Hello" } } }
toast_stack {
  name = "toasts", anchor = { "top", "right" }, width = 320,
  items = function(monitor) return ui.toasts end,
  render = function(toast, monitor) return row { pad = 12, bg = "#1d2021", text { toast.text } } end,
}
```

| | |
| --- | --- |
| `items` | `function(monitor)` with the list to show. Each item carries its own `id`. |
| `render` | `function(item, monitor)` that builds one. |
| `gap` | Space between toasts: 6. |
| `ms` | How long they take to enter, leave and rearrange: 200. |
| `slide` | From how many pixels to the right they enter: 24. |
