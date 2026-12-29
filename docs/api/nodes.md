# Nodes

A view builds a tree of tables: `row { gap = 8, text { "a" }, text { "b" } }`. Properties are named, and children
are numbered. `nil`, `false` and nested lists are accepted as children, so `cond and text { "x" }` works. A bare
text or number is a `text`. The same table cannot be in two places in the tree.

These properties work on any node. Each widget's own are in [widgets](widgets.md).

```lua
row {
  pad_x = 12, h = 32, radius = 8, bg = "#282828", hover_bg = "#3c3836", border = "#504945", animate = 120,
  on_click = function() exec("foot") end,
  text { "Terminal" }, text { "open", show = "hover" },
}
```

## Sizes

In logical pixels. What is not set comes from the content.

| | |
| --- | --- |
| `w`, `h`, `width`, `height` | Fixed width and height. The long names are another name for the short ones. |
| `min_w`, `max_w`, `min_h`, `max_h` | Limits. |
| `w_frac`, `h_frac` | A share of the parent, from 0 to 1. |
| `grow` | Takes whatever is left over, in proportion to the others that also grow. |
| `shrink` | How much it gives up when it does not fit. Texts shrink on their own; a row that contains them needs `shrink = 1`. |
| `gap` | Space between children. |
| `pad` | Space inside: a number or `{ top, right, bottom, left }`. |
| `pad_x`, `pad_y`, `pad_left`, `pad_right`, `pad_top`, `pad_bottom` | One side or two at a time. |
| `x`, `y` | Offsets it without moving the others. |

## Alignment

| | |
| --- | --- |
| `align` | The children, across the other axis: `start`, `center`, `end`, `stretch` or `baseline`, which lines up the texts of a row on the same line. A row starts at `center`; anything else, at `stretch`. |
| `justify` | The children, along the axis: `start`, `center`, `end` or `between`. |
| `align_self` | Same as `align`, for this node only. |
| `valign` | Vertical, inside a `stack`. |
| `wrap` | A row that continues below when it does not fit. |

## Look

A measure can be a name of the theme too: `gap = "gap_l"`. Colors are `"#rgb"`, `"#rrggbb"`, `"#rrggbbaa"`, `"transparent"` or a name of the [`theme`](state.md#theme-and-styles). A
slash gives how opaque it is, from 0 to 100: `"accent/40"`. `bg`, `border`, `color` and the `fill` of a
`graph` also accept a gradient: a list of colors, spread evenly, with `angle` in degrees (90 goes to the right; 180,
the usual one, down) or `radial = true`.

```lua
col {
  pad = 14, radius = 12, bg = { "#ff512f", "#dd2476", angle = 90 }, shadow = { y = 4, blur = 12, color = "#00000080" },
  text { "Hello", size = 24, color = { "#ffffff", "#ffe259" } },
}
```

| | |
| --- | --- |
| `bg`, `border`, `color` | Background, border and text color. `color` is not passed to children. |
| `border_width` | 1 if there is a `border`. The border is drawn inside, before the children: a child touching the edge covers it. |
| `radius` | Rounded corners. |
| `corners` | Which ones `radius` rounds: `"all"`, `"top"`, `"bottom"`, `"left"`, `"right"`, `"top_left"`, `"top_right"`, `"bottom_left"` or `"bottom_right"`. For a group of buttons, or a menu stuck to its bar. |
| `style` | The name of a group of properties given with [`styles`](state.md#theme-and-styles), or a list of names. |
| `hover_bg`, `hover_border`, `hover_color` | With the pointer over it. Whatever is inside something that handles clicks is highlighted along with it. |
| `press_bg` | While it is pressed. |
| `shadow` | `{ x, y, blur, spread, color }`: the shadow of its box or, in a `text` without `bg`, of its letters. It is drawn outside the box, so the window or whoever clips it has to leave room. |
| `rotate` | Degrees a `text`, an `image` or a `canvas` is turned, clockwise. A text takes up the space of the turned text, and with 90 and 270 it stays just as sharp; the others turn around their center, in the space they had. |
| `blur` | `true`: the compositor blurs what is behind its box, following its `radius` (works on Hyprland and niri, with a translucent `bg`). On an `image`, a number in logical pixels blurs the picture itself, on any compositor. |
| `show` | `"hover"`: only visible with the pointer over it. `"idle"`: only without it. It always takes up its space. |
| `opacity` | From 0 to 1, with everything inside it. |
| `clip` | Does not let children draw outside. With `radius`, the round corners cut them too, inside the border. |
| `wipe` | From 0 to 1: the share of the node and its inside that is seen. At or below 0 it is hidden; at or above 1 all is shown. The edge `wipe_from` names stays put and the opposite edge moves, taking the border and round corners with it. What is inside is cut at that edge without moving, and shadows on the other sides are not clipped. |
| `wipe_from` | `top`, `bottom`, `left` or `right`: the edge that stays put while `wipe` grows. Default `top`. |
| `cursor` | `default`, `pointer`, `text`, `crosshair`, `grab`, `move`, `ew` or `ns`. |

## Animation

The pointer and animations do not run Lua.

| | |
| --- | --- |
| `scale` | How large it is drawn, with everything inside: 0.94 is a little smaller. The others keep their place, as with `x` and `y`. The pointer finds it where it is seen. |
| `scale_from` | The point that does not move when it is scaled: `center`, `top`, `bottom`, `left`, `right`, `top_left` and the other corners. |
| `animate` | Milliseconds that color, width, opacity, `wipe`, `scale`, `x` and `y` changes take to arrive. A change halfway starts from what is seen. |
| `ease` | How it advances: `"out"` (the usual one), `"in"`, `"in_out"`, `"linear"`, or `"out_back"`, `"in_back"`, `"out_elastic"` and `"out_bounce"`, which go past the end and come back. A curve of your own is written as in CSS: `{ 0.2, 0, 0, 1 }`, and there are springs, below. |
| `loop` | Something that never stops: `{ time, opacity, x, y, scale, rotate, ease, back, fps }`. It goes from how the node is to those values in `time` milliseconds, and comes back; with `back = false` it starts over. `rotate` works on a `text`, an `image` or a `canvas`. It takes 30 steps per second unless `fps` says otherwise. |
| `enter` | Where it comes from when it appears: `{ opacity = 0, x = 0, y = -6, scale = 0.94, wipe = 0 }`. It takes what `animate` and `ease` say, or its own `ms` and `ease`, and `delay` is how many milliseconds it waits first. |
| `exit` | Where it goes when its window closes. It has the same fields: `{ opacity = 0, y = -5, ms = 120, ease = "in" }`. |
| `leave` | Where it goes when it is no longer in the view of a window that stays open: `true`, as in `exit`, or its own fields. The others take its room at once, and until it is out it neither takes clicks nor the keyboard. If it comes back, it does from where it was. Give it a `key`: without one, it is told apart by its place. |
| `stagger` | On the parent: milliseconds between one child and the next when several with `enter` appear together. |
| `slide` | Milliseconds it takes to reach its place when a neighbor appears, leaves or changes size, in both directions and with its `ease`. One inside another adds only what it moves by itself, and scrolling a list does not count. |
| `resize` | Milliseconds its height takes to follow its content, `h` or `h_frac`, with its `ease`. What is inside is laid out at once for the new height, and what does not fit yet is cut. A window as high as its content changes size once, not on every frame. |
| `countdown` | Lowers `w_frac` to 0 over those milliseconds. Stops when the pointer is over it. |

```lua
row { gap = 12,
  row { w = 10, h = 10, radius = 5, bg = "#fb4934", loop = { opacity = 0.2, time = 700 } },
  text { "↓", loop = { y = 4, time = 500 } },
}
```

`ease` can also be a spring. It takes the time it needs, so `animate = true` is enough, and if it is sent somewhere else
halfway it keeps the speed it had:

```lua
row { w = 40, h = 20, bg = "#a9b665", animate = true, ease = { spring = 32 } }
```

| `ease` | |
| --- | --- |
| `{ spring = 32 }` | Arrives without going past the end. More is faster: with 32 it has covered almost all of the way in 150 ms, and is still in 300. |
| `{ spring = 32, bounce = 0.3 }` | Goes past the end and comes back, more the closer `bounce` is to 1. What cannot be out of range, such as an opacity, a width or a color, stays in it. |
| `{ stiffness = 1024, damping = 64, mass = 1 }` | The same numbers as in Hyprland. This one is `{ spring = 32 }`: the stiffness is its square, and the damping twice as much. |

A loop wakes the program up at each step while its window is open: leave it for what is really happening, such as a
recording, and lower its `fps` if it is not noticed.

## Events

| | |
| --- | --- |
| `on_click`, `on_right_click`, `on_middle_click` | `f(x, y, width, height)`: where it was inside the node, and the node's size. |
| `on_wheel` | `f(steps, horizontal_steps)`; positive is down. |
| `on_hover` | `f(inside)`, when entering and leaving. |
| `on_move` | `f(x, y)`, from 0 to 1. |
| `on_drag` | `f(x, y, stage)`, from 0 to 1. The stage is `"start"`, `"move"` or `"end"`. |
| `on_expire` | Its `countdown` finished. |
| `hit_left`, `hit_right`, `hit_top`, `hit_bottom` | Pixels the click area grows by, toward each side. |

On a touch screen nothing has to be written: a tap is `on_click`, a finger that stays still for half a second is
`on_right_click`, and one that moves is `on_drag`, or scrolls the `scroll` or the `list` it is on. While it is down, what is
under it has its `hover_` look. Only the first finger counts, it does not send `on_wheel`, and what is scrolled stops
where the finger leaves it.

## Identity

| | |
| --- | --- |
| `key` | Who it is, even if it changes place. Goes on the items of a list, so each one keeps its animation, and on the node that a `popup` hangs from. |
