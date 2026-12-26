# Basics

## Processes

```lua
exec("notify-send Hello")
exec({ "date", "+%s" }, function(out, code, err) print(out, code) end)
local job = spawn { cmd = { "cat" }, stdin = true, on_line = function(line) print(line) end }
job:write("hello\n")
job:close()
```

| | |
| --- | --- |
| `exec(command, f)` | The command is a list of arguments or a shell line. With `f(output, code, errors)` it waits until the command ends; without it, the command is started and left to run. |
| `spawn { cmd, on_line, on_exit, input, stdin }` | `on_line(line)` as it writes; `on_exit(output, code, errors)` at the end. `input` is text sent to it; with `stdin = true` the input stays open. Returns something with `write(text)`, `close()` and `signal(number)`. |

## Time

```lua
local again = timer { every = 5000, run = function() print("every 5 seconds") end }
timer(12000, function() again:stop() end)
animate { from = 0, to = 100, ms = 300, step = function(v) print(v) end }
window { name = "clock", view = function() return text { time.format("%H:%M") } end }
```

| | |
| --- | --- |
| `timer(ms, f)` | Once. `timer { every = ms, run = f }` repeats. Has `stop()`. |
| `animate { from, to, ms, ease, step, done }` | Calls `step(value)` once per frame. Has `stop()`. To move a node, its `animate` property is enough. |
| `time.format(format, seconds)` | Without `seconds`, the current time: in a view it updates itself, every second if the format shows them, and otherwise every minute. |
| `time.date(seconds)` | `{ year, month, day, hour, min, sec, weekday, yday }`. `weekday` goes from 1, Monday, to 7. In a view it updates every minute. |
| `time.now()` | Seconds since 1970, with decimals. |
| `time.epoch(year, month, day, hour, minute)` | The seconds of a local date. |

`time.format` understands `%H %M %S %I %p %d %e %m %y %Y %F %T %V`, without a leading zero `%-H %-I %-d %-m`, and
the English names `%a %A %b %B`. To name days and months in another language, use `time.date`.

## Files

```lua
file.write(env.XDG_RUNTIME_DIR .. "/note.txt", "hello")
file.read("/etc/hostname", function(content) print(content) end)
local note = file.watch(env.XDG_RUNTIME_DIR .. "/note.txt", function(content) print(content) end)
note.stop()
```

| | |
| --- | --- |
| `file.read(path, f)` | `f(text)`, or `nil` if it cannot be read. |
| `file.write(path, text)` | Replaces the whole file. |
| `file.watch(path, f)` | `f(text)` now and every time it changes. Returns something with `stop()`. |

## Commands from outside

```lua
ipc.on("menu", "toggle", function(name) return "open: " .. (name or "none") end)
```

| | |
| --- | --- |
| `ipc.on(group, command, f)` | Called by `bloodshell ipc call menu toggle red`. Arguments arrive as text, and what it returns is printed. Used for the compositor's keyboard shortcuts. |

## The session

```lua
local away = idle { after = 300, run = function(on) print(on and "nobody is there" or "somebody is back") end }
shortcut { name = "launcher", description = "Opens the launcher", on_press = function() print("open") end }
idle_inhibit(false)
```

| | |
| --- | --- |
| `idle { after, run }` | `run(true)` when nobody has touched the keyboard or the pointer for `after` seconds, and `run(false)` when somebody comes back. It returns something with `idle`, which a view can read, and `stop()`. A program that keeps the screen on, such as a video, also counts as somebody; with `ignore_inhibitors = true` it does not. |
| `shortcut { name, on_press, on_release }` | A key that works from anywhere, without starting a process each time. Hyprland says which one: `bind = SUPER, R, global, bloodshell:launcher`, or `hl.dsp.global("bloodshell:launcher")` in Lua. `description` is what `hyprctl globalshortcuts` shows. Other compositors do not have this: bind the key to `bloodshell ipc`. |
| `idle_inhibit(on)` | While it is `true`, the screen does not turn off or lock by itself. Needs an open window. |

## Everything else

```lua
local w, h = image_size("/usr/share/pixmaps/debian-logo.png")
print(env.HOME, w, h, json.decode('{ "a": [1, 2] }').a[1])
capture("eDP-1", env.XDG_RUNTIME_DIR .. "/screenshot.ppm", function(ok) print(ok) end)
```

| | |
| --- | --- |
| `env.HOME` | Environment variables. `nil` for any that is missing. |
| `json.decode(text)` | `nil` if it is malformed. |
| `image_size(path)` | Width and height, or 0, 0. |
| `capture(monitor, path, f)` | Saves what is shown on a monitor as PPM and reports with `f(ok)`. |
| `require(module)` | Another file of the config: [how they are searched](../api.md). |
