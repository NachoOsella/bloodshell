# Kit

Pieces that are already finished, with the colors and the measures of the [theme](state.md#a-theme-for-everything): what
a plugin needs to look like the rest of the shell, and a config to start without drawing anything. They are nodes like
the others, and any property that is given wins: `card { pad = 4, bg = "raised" }`.

An `icon` is a letter of an icon font, the path of an image, or a node.

## `card`

A box for a group of things.

```lua
card { title = "Night", icon = "☾", w = 300, setting { "Warmer colors", switch { on = true } } }
```

| | |
| --- | --- |
| `title`, `icon` | At the top. |
| `side` | A node at the end of the title. |

## `chip`

What goes in a bar.

```lua
chip { "21°", icon = "☀", on_click = function() print("menu") end }
```

| | |
| --- | --- |
| `text`, `icon` | What it says. It can also have children. |
| `on` | Its menu is open, or it is active. |
| `color` | Of the text and the icon. |

## `tile`

A big button that is on or off, for a panel of quick settings.

```lua
tile { "Wi-Fi", detail = "home", icon = "W", on = true, w = 180, on_click = function() print("off") end, on_more = function() print("list") end }
```

| | |
| --- | --- |
| `text`, `detail`, `icon` | What it says. |
| `on` | Whether it is on. |
| `on_more` | With it, there is an arrow at the end. |
| `color` | Of the text and the icon. |

## `action`

A button of a window.

```lua
action { "Save", kind = "accent", on_click = function() print("saved") end }
```

| | |
| --- | --- |
| `text`, `icon` | What it says. |
| `kind` | `soft`, `accent`, `danger` or `plain`. |
| `busy` | Something is being waited for: it turns, and cannot be clicked. |
| `disabled` | It cannot be clicked. |
| `color` | Of the text and the icon. |

## `field`

An [`input`](widgets.md#input) with its label. It takes all of its properties.

```lua
field { label = "City", placeholder = "Where", help = "As in a letter", w = 240, on_submit = print }
```

| | |
| --- | --- |
| `label`, `help` | Above and below. |
| `error` | What is wrong with it, in the place of `help`. |

## `textarea`

The same, with several lines. Enter writes one, and `ctrl+Enter` is `on_submit`.

```lua
textarea { label = "Notes", lines = 6, w = 300, text = "one\ntwo", on_change = print }
```

| | |
| --- | --- |
| `label`, `help`, `error` | As in `field`. |
| `multiline` | It is always on. |
| `lines` | How high it is: 4. What does not fit moves with the cursor. |

## `setting`

What it is on one side, and what changes it on the other.

```lua
setting { "Night light", help = "Warmer colors", w = 300, switch { on = true } }
```

| | |
| --- | --- |
| `text`, `help` | What it says. |

## `choices`

One of a few.

```lua
choices { options = { "low", { "high", "Very high" } }, value = "low", on_choose = function(v) print(v) end }
```

| | |
| --- | --- |
| `options` | Values, or `{ value, "what is read" }`. |
| `value` | The one that is chosen. |
| `on_choose` | `f(value)`. |

## `tooltip`

Some words that appear when the pointer stays on something.

```lua
tooltip { "Turns the screen off", action { "Off" } }
```

| | |
| --- | --- |
| `key` | Its own one is made from the words: with two that say the same, give one. |

## `menu`

A [`popup`](windows.md#popup) with a list. The arrows and Enter go through it.

```lua
local ui = state { open = false }
window { name = "bar", anchor = { "top", "left", "right" }, height = 32, view = function()
  return row { chip { key = "more", "More", on = ui.open, on_click = function() ui.open = not ui.open end } }
end }
menu {
  name = "more", parent = "bar", anchor_to = "more",
  visible = function() return ui.open end, on_close = function() ui.open = false end,
  items = { "Session", { "Lock", icon = "L", on_click = function() print("lock") end }, "-", { "Quit", danger = true, on_click = quit } },
}
```

It takes everything a `popup` does except `view`, and:

| | |
| --- | --- |
| `items` | A list, or a function that returns it. Each one is `{ "Label", icon, detail, on, danger, disabled, stay, on_click }`, a text as a title, `"-"` as a line, or a node. `on = true` shows a mark, and with `stay` it does not close. |
| `head` | A node before the list, or a function. |

## `dialog`

A question over everything else.

```lua
local ui = state { asking = true }
dialog {
  name = "delete", title = "Delete it?", text = "It cannot be undone.",
  visible = function() return ui.asking end, on_close = function() ui.asking = false end,
  actions = { { "Cancel" }, { "Delete", kind = "danger", on_click = function() print("gone") end } },
}
```

It takes everything an `overlay` does, and:

| | |
| --- | --- |
| `title`, `text` | Texts, or functions. |
| `view` | What goes between the text and the buttons. |
| `actions` | `{ "Label", kind, icon, disabled, stay, on_click }`. The last one is the one of Enter, and Escape closes. |
| `width` | 360. |
