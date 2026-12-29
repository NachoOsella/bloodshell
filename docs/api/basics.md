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

`spawn` also takes `dir`, the folder it starts in; `env = { NAME = "value" }`, variables that are added; and
`clear_env = true`, so it receives only those.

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
| `animate { from, to, ms, ease, step, done }` | Calls `step(value)` once per frame. Has `stop()`. `ease` is that of a [node](nodes.md#animation), springs too, and those take their own time. To move a node, its `animate` property is enough. |
| `time.format(format, seconds)` | Without `seconds`, the current time: in a view it updates itself, every second if the format shows them, and otherwise every minute. |
| `time.date(seconds)` | `{ year, month, day, hour, min, sec, weekday, yday }`. `weekday` goes from 1, Monday, to 7. In a view it updates every minute. |
| `time.now()` | Seconds since 1970, with decimals. |
| `time.epoch(year, month, day, hour, minute)` | The seconds of a local date. |

`time.format` understands `%H %M %S %I %p %d %e %m %y %Y %F %T %V`, without a leading zero `%-H %-I %-d %-m`, the names
`%a %A %b %B`, and `%x %X`, which are the date and the time the way they are written there. The names are in the language
of the system: the one of `LC_TIME` or `LANG`. They are also in `time.names`, `{ days, days_short, months, months_short, am, pm,
date, time, sunday }`, from Monday; what a config writes there is what is used.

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
| `file.write(path, text)` | Replaces the whole file, and creates its folder if it is missing. |
| `file.watch(path, f)` | `f(text)` now and every time it changes. Returns something with `stop()`. |

`paths` has where things go: `paths.config` is the folder of the config, `paths.runtime` the one of the session, and
`paths.state`, `paths.cache` and `paths.data` the ones for what your config stores, all of them for bloodshell only.

## Sockets

Unix sockets, by lines: to follow a program that reports what happens, or to be the one that reports.

```lua
local mpv = socket {
  path = "/tmp/mpv.sock",
  on_open = function(self) self:write('{ "command": ["observe_property", 1, "pause"] }\n') end,
  on_line = function(line) print(line) end,
  on_close = function() print("mpv is gone") end,
}
local server = socket_server {
  path = paths.runtime .. "/my-shell.sock",
  on_line = function(line, client) client:write("you said " .. line .. "\n") end,
}
```

| | |
| --- | --- |
| `socket { path, on_open, on_line, on_close }` | Connects. If nobody is there, `on_close(self)` is called right away: to insist, open another one from a `timer`. A path that starts with `@` is abstract. Returns something with `write(text)`, `close()` and `connected`, which a view can read. |
| `socket_server { path, on_open, on_line, on_close }` | Serves. The functions receive each client, which is like the one above, and the server has `stop()`. |

## Commands from outside

```lua
ipc.on("menu", "toggle", function(name) return "open: " .. (name or "none") end)
ipc.emit("menu", "opened", "red")
```

| | |
| --- | --- |
| `ipc.on(group, command, f)` | Called by `bloodshell ipc call menu toggle red`. Arguments arrive as text, and what it returns is printed. Used for the compositor's keyboard shortcuts. |
| `ipc.emit(group, event, ...)` | Reports to whoever is waiting. `bloodshell ipc wait menu opened` prints what it brings and ends, and `bloodshell ipc listen menu opened` goes on, one line each time. |

`bloodshell ipc list` shows everything that can be called.

## The session

```lua
local away = idle { after = 300, run = function(on) print(on and "nobody is there" or "somebody is back") end }
shortcut { name = "launcher", key = "Super+space", description = "Opens the launcher", on_press = function() print("open") end }
idle_inhibit(false)
```

| | |
| --- | --- |
| `idle { after, run }` | `run(true)` when nobody has touched the keyboard or the pointer for `after` seconds, and `run(false)` when somebody comes back. It returns something with `idle`, which a view can read, and `stop()`. A program that keeps the screen on, such as a video, also counts as somebody; with `ignore_inhibitors = true` it does not. |
| `shortcut { name, key, on_press, on_release }` | A key that works from anywhere. `key` has `Super`, `Ctrl`, `Alt` and `Shift`, with `+`, and the name of a key. No compositor lets a program take one by itself: `bloodshell binds` writes the lines for its file. |
| `idle_inhibit(on)` | While it is `true`, the screen does not turn off or lock by itself. Needs an open window. |

```sh
bloodshell binds >> ~/.config/hypr/hyprland.conf     # or sway, or niri: bloodshell binds niri
```

In Hyprland the key arrives directly, without starting a process, and `description` is what `hyprctl globalshortcuts` shows.
In the others it runs `bloodshell ipc call shortcut launcher`, and any other compositor can run that too. niri does not say
when a key is let go, so there `on_release` comes right after `on_press`. In Sway each one is its own process, with `up`
at the end for the second. If that one arrives first, it waits up to 200 ms so that `on_press` always runs before.

## Everything else

```lua
local w, h = image_size("/usr/share/pixmaps/debian-logo.png")
print(env.HOME, w, h, json.decode('{ "a": [1, 2] }').a[1], json.encode { a = { 1, 2 } })
image_colors("/usr/share/pixmaps/debian-logo.png", 4, function(colors) print(colors[1]) end)
capture("eDP-1", env.XDG_RUNTIME_DIR .. "/screenshot.ppm", function(ok) print(ok) end)
```

| | |
| --- | --- |
| `env.HOME` | Environment variables. `nil` for any that is missing. |
| `json.decode(text)` | `nil` if it is malformed. |
| `json.encode(value)` | The other way around, with the names in order. An empty table is `{}`. |
| `image_size(path)` | Width and height, or 0, 0. |
| `image_colors(path, n, f)` | `f({ "#aabbcc", ... })` with up to `n` colors that stand out, the most common first: to take the theme from the wallpaper. It is worked out in another process, so a large image stops nothing. |
| `reload()`, `quit()` | Reads the config again, or closes the program. With the session locked it does not close. |
| `capture(monitor, path, f)` | Saves what is shown on a monitor as PPM and reports with `f(ok)`. |
| `require(module)` | Another file of the config: [how they are searched](../api.md). |
