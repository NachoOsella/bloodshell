# Writing a config, for agents

This folder is the config of a [bloodshell](https://github.com/NachoOsella/bloodshell) desktop: bars, menus and
notifications for Wayland, in Lua. This page is what has to be known to change it without seeing the screen.

## The loop

1. Look up what is going to be used: `bloodshell docs` lists the pages, `bloodshell docs nodes` writes one, and
   `bloodshell docs radius` what they say of a name. It is the documentation of the installed version: do not write
   names from memory.
2. Edit. If the bar is running, it reloads by itself on save.
3. `bloodshell check --json .` runs the whole config once and says what is wrong: errors with file and line, properties
   and values that do not exist, with the window and the node they are in, and fields that a service does not have.
4. `bloodshell shot . out.png` draws it in an image, without a compositor or a screen. Look at it. Without looking at
   images, `bloodshell shot --tree .` writes the place and the size of each node, and marks with `(cut)` the texts that
   do not fit.

`types/bloodshell.lua` is for the editor of a person and is not run: `bloodshell docs` says the same in less space.

None of the last two opens a window, touches the running bar or starts what the config runs with `exec`.

## Seeing what is not open

A shot shows what is visible when the config starts, with every service empty. These options go in the order given:

| | |
| --- | --- |
| `--click clock` | Clicks on the node with that `key` or that text. |
| `--ipc 'menu toggle'` | Calls a function registered with `ipc.on`. |
| `--eval 'fake("battery", { available = true, percent = 15 })'` | Runs Lua. `fake(service, values)` fills in a service, with the fields its page lists. |
| `--lock` | Previews the lock screen full-screen over opaque black, without locking the real session. |
| `--type 'password'` | Simulates typing that many masked dots into the lock password field. |
| `--wait 40` | Lets those milliseconds go by before the next step. Without it, each step finds everything still. |
| `--at 0,40,80` | How it is that many milliseconds after the last step, or after opening, one picture beside the other. Without it, everything is where it ends up. |
| `--window menu` | Only that window, by its `name`. |
| `--size 1280x800`, `--scale 2` | The size of the screen, and how many pixels for each logical one. A small detail is seen better with 2 or 3. |
| `--background '#808080'` | What is behind: a color, an image or `transparent`. |
| `--json` | The windows and their trees, with the problems, to be read by a program. |

```sh
bloodshell shot --click clock --at 0,40,80,120 --window menu . opening.png
bloodshell shot --click clock --wait 60 --click clock --at 0,40,80 --window menu . closed-halfway.png
bloodshell shot --eval 'fake("battery", { available = true, percent = 15 })' --click clock --window menu --scale 2 . menu.png
bloodshell shot --lock --type "secret" --eval 'fake("lock", { error = "Wrong password", attempts = 1, caps_lock = true })' . lock.png
```

`bloodshell check` also runs and validates `lock_screen` automatically when present, without locking anything. Any `--click` or `--ipc` step in `bloodshell shot` that calls `session_lock()` opens the simulated lock screen too.

With the bar running, `bloodshell inspect --json` gives the same tree of what is on the real screen, `bloodshell ipc
list` what can be called, and `bloodshell stats` what each window costs.

## How a config is made

```lua
defaults { font = "sans-serif", size = 13, color = "text" }
theme { base = "#1e1e2e", text = "#cdd6f4", accent = "#89b4fa" }
styles { chip = { h = 22, pad_x = 8, radius = 6, hover_bg = "text/10", animate = 120 } }

local ui = state { open = false }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout { h = 30, pad_x = 6, bg = "base",
      center = button { key = "clock", style = "chip", text = time.format("%H:%M"), on_click = function() ui.open = not ui.open end },
    }
  end,
}
popup {
  name = "menu", parent = "bar", anchor_to = "clock", offset = 4, keyboard = true,
  visible = function() return ui.open end, on_close = function() ui.open = false end,
  view = function() return col { pad = 12, radius = 10, bg = "base", text { "Hello" } } end,
}
ipc.on("menu", "toggle", function() ui.open = not ui.open end)
```

- A view is a function that returns a tree. It runs again by itself when something it read changes: a `state`, a
  service such as `battery`, or the time. Nothing is asked to be redrawn, and nothing is changed from inside a view.
- What the config changes goes in a `state`. A list inside it is not watched: assign a new one.
- `component(function(props))` is a part that runs on its own. It is for what changes often inside a large view.
- Colors go in `theme` and are used by name, with their opacity after a slash: `"accent/40"`. Sets of properties that
  repeat go in `styles`. What repeats with logic is a function that returns a node.
- The items of a list need a `key`, and so does the node that a `popup` hangs from.
- Animations are properties (`animate`, `enter`, `loop`), not timers: the engine moves them without running Lua. A window
  that opens and closes has `enter` and `exit`, each with its own `ms` and `ease`; what goes out of an open one, `leave`; a
  height that changes, `resize`; one of a list after another, `stagger`. `ease = { spring = 32 }` is a spring. Look at
  them halfway with `shot --at`. [The example](../examples/motion/init.lua) has them all.
- Services turn on when a view reads them and off when nobody does. There is no polling to write.

## Mistakes that are easy to make

- It is not CSS or QML: it is `bg`, not `background`; `pad`, not `padding`; `gap`, not `spacing`; `text_align` for a
  text, and `align` and `justify` for the children of a row.
- A percentage is `w_frac = 0.5`, not `w = "50%"`.
- `color` is not passed to the children: it goes on each `text`, in a style or in `defaults`.
- A shadow is drawn outside the box: the window needs that room, as `pad` of a node around it.
- The same table cannot be in two places of a tree: build it again.
- There is no `io`, `os` or `load`: `exec`, `spawn` and `file` are for that, and they answer later, in a function.
- With a value that can be missing, write `cond and node or nil`: `nil` and `false` are skipped as children.
- `require("bar.clock")` reads `bar/clock.lua`, from the folder of the config.
