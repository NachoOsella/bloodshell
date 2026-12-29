# Windows

They are declared when the config loads, once each. `visible` and `view` run again only when something they read
changes.

## Properties of all of them

| | |
| --- | --- |
| `name` | Name for `bloodshell inspect`, and so a menu can say which window it hangs from. |
| `view` | `function(monitor)` that returns the node to draw. `monitor` is one of [`monitors.list`](#monitors). |
| `visible` | `function(monitor)` or a fixed value. Without it, it is always in view. |
| `each` | `"monitor"`: one per monitor. |
| `monitor` | Or the name of one. Without `each` or `monitor` it goes on the first one. |
| `opacity` | From 0 to 1, or `function(monitor)`, which is followed like the view. The compositor fades the whole window and nothing is drawn again, so it is the cheap way to fade a large one. Works with `hyprland-surface-v1`, which fades its `blur` too, or `alpha-modifier-v1`; without them it does nothing. |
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
| `reserve` | `true` reserves its height, or its width if the bar is vertical, so windows do not cover it. A number reserves that amount. |
| `layer` | `background`, `bottom`, `top` (the usual one) or `overlay`. |
| `keyboard` | `none` (the usual one), `on_demand` or `exclusive`. |
| `inhibit_shortcuts` | `true`: while it has the keyboard, the compositor's own shortcuts reach `on_key` instead of doing their thing. For a window that asks for a new key binding. |
| `on_key` | `function(key, text)`: `"a"`, `"Escape"`, `"Return"`, `"ctrl+n"`, `"shift+Tab"`. It does not receive what an `input` edits. |
| `click_through` | `true`: clicks pass through to what is behind. `"background"`: only where nothing is drawn, so one full-screen window can hold several loose pieces. |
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

A menu that hangs from another window, beside one of its nodes: below a horizontal bar, and to the side of a
vertical one or of another menu. If it does not fit on the screen it is shifted, or it opens on the opposite side.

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
| `parent` | The `name` of the window it hangs from: a bar, or another menu, to make a submenu. It has to be on the same monitor: if the bar is `each`, the menu too. |
| `anchor_to` | The `key` of the node it opens beside, or `function(monitor)`. Without it, the center. |
| `side` | `"top"`, `"bottom"`, `"left"` or `"right"`, if the usual one does not fit the design. |
| `align` | Which edge of the node it lines up with: `"start"`, `"center"` (the usual one) or `"end"`. |
| `offset` | Distance from the bar's edge. |
| `keyboard` | `true`: keys go to the menu while it is open, and a click outside closes it. |
| `on_close` | A click outside happened, or Escape if there is no `on_key`. Closing it is up to the config: change what `visible` reads. |
| `on_key` | As in `window`. With it, you also have to handle Escape. |

## `app_window`

A normal window, like the one of any program: the compositor places it, gives it a border and lists it among the
others. It is the one for settings, a welcome screen or a small tool. It belongs to no monitor.

```lua
settings = app_window {
  name = "settings", title = "Settings", width = 520, height = 360, min_width = 300,
  view = function(self)
    return col { bg = "#282828", pad = 16, gap = 8,
      text { "Settings", weight = "bold" },
      button { text = self.maximized and "Restore" or "Maximize", on_click = function() self:set_maximized(not self.maximized) end } }
  end,
}
ipc.on("shell", "settings", function() settings:show() end)
```

| | |
| --- | --- |
| `title`, `app_id` | What it is called, which can be a function, and what program it says it is, for the compositor's rules: `"bloodshell"`. |
| `width`, `height` | The size it opens with. Without them, that of its content. Afterwards whoever drags its edges decides. |
| `min_width`, `min_height`, `max_width`, `max_height` | How far it can be resized. |
| `maximized`, `fullscreen` | It opens that way. |
| `parent` | The `name` of another one it belongs to: it stays on top of it, as a question does. |
| `visible`, `on_close` | As in a menu. Without `visible` it starts closed, and it opens and closes with the functions below. |
| `on_key` | As in any window. Escape does not close it. |

What it returns, which is also what `view` receives, tells how it is now and lets you change it:

| | |
| --- | --- |
| `open`, `focused`, `maximized`, `fullscreen`, `width`, `height` | A view that reads them runs again when they change. |
| `show()`, `hide()` | |
| `set_maximized(on)`, `set_fullscreen(on)`, `minimize()` | A request: the compositor may ignore it. |
| `move()`, `resize(edge)` | The window follows the pointer until it is released: for your own title bar, inside `on_drag`. The edge is `"left"`, `"bottom_right"` and so on. |

Menus can hang from it with `parent`.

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
| `ease` | How they move, with the curves and springs of [a node](nodes.md#animation). Without it, `"out"`, and `"in"` for the one that leaves. |
| `enter` | Where one comes from, instead of `slide`, with the fields it has on a node: `{ scale = 0.94, opacity = 0 }`. |
| `exit` | Where one goes: `{ scale = 0.94, opacity = 0, ms = 120, ease = "in" }`. All the fields but `delay`. |
| `scale_from` | The point of a toast that does not move when `enter` or `exit` scale it. |

## `monitors`

`monitors.list` has the ones that are plugged in, and a view that reads it runs again when one arrives, leaves or
changes size. It is also what `view` receives.

```lua
window { name = "info", view = function() return text { #monitors.list .. " monitors" } end }
```

| | |
| --- | --- |
| `name` | `"eDP-1"`. |
| `width`, `height`, `x`, `y` | In logical pixels. |
| `scale`, `refresh` | 1.25, and 60 for 60 Hz. |
| `make`, `model`, `description` | What the monitor says about itself, for a config that follows it from one port to another. |
