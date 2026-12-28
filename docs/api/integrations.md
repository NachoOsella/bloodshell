# Integrations

What the engine does not bring, a config can reach by itself: any program on D-Bus, any
address of the web, and services of its own that behave like the native ones. For programs there is
[`spawn`](basics.md#processes), and for Unix sockets [`socket`](basics.md#sockets).

`dbus` and `http` are loaded only if the config names them. A panel that uses the three:
[`examples/integrations`](../../examples/integrations).

## `service`

```lua
local weather = service {
  name = "weather",
  defaults = { available = false, temp = 0 },
  every = "10m",
  run = function(self)
    http.get("https://api.open-meteo.com/v1/forecast", { query = { latitude = -31.4, longitude = -64.2, current = "temperature_2m" } }, function(r)
      self.available = r.ok
      if r.ok then self.temp = r.json.current.temperature_2m end
    end)
  end,
}
window { name = "weather", view = function() return text { weather.available and weather.temp .. "°" or "…" } end }
```

It starts when a view or a `watch` reads one of its fields, and stops when nobody does: no timer runs for something
that is not on screen.

| | |
| --- | --- |
| `service { name, defaults, every, run, start, stop, methods }` | `defaults` are its fields. `run(self)` goes when it starts and then every `every`: milliseconds, or a text such as `"30s"`, `"10m"` or `"2h"`. `start(self)` and `stop(self)` are for what has to be opened and closed. |

- Only its functions write the fields, through `self`; for everybody else they are read-only.
- `methods = { set = function(self, v) end }` gives it requests: `weather.set(3)`.
- `self.emit("rain", 5)` calls whoever used `weather.on("rain", f)`.
- `weather.refresh()` does `run` now, and `weather.keep()` leaves it always on.
- An error in one of its functions is shown, and does not stop the rest.

## `dbus`

```lua
local login = dbus.system("org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager")
login.on("PrepareForSleep", function(sleeping) print(sleeping and "good night" or "good morning") end)
login.call("CanHibernate", function(answer, why) print(answer or why) end)

window { name = "host", view = function() return text { login.available and login.props.OnExternalPower and "Plugged in" or "On battery" } end }
```

| | |
| --- | --- |
| `dbus.system(name, path, interface)`, `dbus.session(name, path, interface)` | An object of a program on each bus. Without `path` it is the name with slashes, and without `interface`, the name. It connects when something is asked. |
| `dbus.serve { name, path, interface, methods, props, bus }` | The other way around: other programs call this one. |

What the object has:

- `call("Method", { arguments, sig = "types" }, f)`: `f(reply)`, or `f(nil, why, error_name)`. A single value comes
  alone, several come in a list, and none is `true`. Also in the table: `ms`, how long to wait, and `interface`.
  Without `f`, an error is shown.
- `on("Signal", f)` calls `f` with what the signal brings, and returns something with `stop()`. `"*"` hears all of
  them, with the name first.
- `available` says whether the program is there, and `props.Name` is a property of the interface. In a view both
  follow the changes, and `props()` has all of them.
- `get("Name", f)` asks once, and `set("Name", value, "type")` changes one.
- `at(path, interface)` is another object of the same program.

Lua has one kind of number and D-Bus has nine, so `sig` says which one goes: `sig = "su"` is a text and an unsigned
number, with [the letters of D-Bus](https://dbus.freedesktop.org/doc/dbus-specification.html#type-system). Without it,
a whole number goes as `i`, another as `d`, a list as `a?` and a table with names as `a{sv}`. A variant with a type of
its own is `{ sig = "u", value = 3 }`. What does not fit in its type is not sent, and the error says why.

```lua
local mine = dbus.serve {
  name = "org.example.Shell",
  props = { Mode = "day" },
  methods = {
    Toggle = { takes = "s", gives = "b", run = function(what) print(what); return true end },
  },
}
mine.emit("Toggled", { "menu", sig = "s" })
mine.change { Mode = "night" }
```

`run` receives the arguments, and what it returns is the answer; `nil, "why"` answers with an error. `mine.owned`
says whether the name could be taken, and `mine.stop()` gives it back. The bus is the one of the session, unless
`bus = "system"`.

## `http`

```lua
http.get("https://api.github.com/repos/torvalds/linux", function(r)
  if r.ok then print(r.json.stargazers_count) else print(r.error) end
end)
http.post("http://homeassistant.local:8123/api/services/light/toggle", {
  headers = { Authorization = "Bearer " .. (env.HA_TOKEN or "") },
  json = { entity_id = "light.desk" },
  timeout = "5s",
}, function(r) print(r.status) end)
```

| | |
| --- | --- |
| `http.get(url, options, f)`, `http.post(url, options, f)`, `http.put(url, options, f)`, `http.patch(url, options, f)`, `http.delete(url, options, f)` | `f(reply)` when it ends. The options can be left out. They return something with `stop()`. |
| `http.request { url, method, run }` | The same, with everything in one table: `run` is `f`. |
| `http.file(url)` | The path of an image or a file that is brought once and stored in `paths.cache`, or `nil` until it is here. In a view it appears by itself: `image { src = http.file(url) }`. |
| `http.escape(text)`, `http.query(table)` | To build an address by hand. |

The options are `headers`; `query`, what goes after the `?`; one of `json`, `form` or `body`; `timeout`, 30 seconds if
it is not said; `save`, a path where the answer goes instead of `text`; and `on_line(line)`, for a server that keeps
talking.

The reply has `ok`, which is true only with a status of 200 to 299; `status`; `text`; `json`, read the first time it is
used; `headers`, with their names in lower case; and `error`, a text to show.

It uses `curl`, only `http` and `https`, and follows up to 10 redirections. What is sent goes through its input, not
its arguments, so a key in a header does not show up in the list of processes.
