# Services

What happens on the computer, as tables you read. Services are not switched on by hand:

- Reading a field in a view or in a `watch` starts the service and subscribes the view. When nobody reads it, it
  stops. Reading it somewhere else, such as an `on_click`, gives the last value and starts nothing.
- `keep()` keeps it always on. So does having an `on` handler, until `stop()` of what `on` returns is called.
- Requests return nothing: the result shows up when the field changes.
- `on("error", f)` reports a request that failed, with a text to show. Each page says which services have it.
- Fields are read-only.

```lua
network.on("error", function(message) print(message) end)
battery.keep()
watch(function() return battery.percent < 10 and not battery.charging end, function(low)
  if low then exec({ "notify-send", "Battery is low" }) end
end)
```

| Page | Services |
| --- | --- |
| [System](system.md) | `system`, `gpu`, `brightness`, `battery`, `power`, `session`, `keyboard` |
| [Sound](sound.md) | `audio`, `media` |
| [Network](network.md) | `network`, `bluetooth` |
| [Programs](programs.md) | `apps`, `clipboard`, `notifications`, `tray` |
| [Compositor](compositor.md) | `wm`, `windows`, `hypr`, `sway`, `niri` |
| [Permissions](permissions.md) | `polkit` |

## Services on D-Bus

`battery`, `power`, `session`, `media`, `network`, `bluetooth`, `notifications` and `tray` learn about changes through
signals, without polling every so often. There is a single connection per bus. If the bus goes down or sends
something malformed, the connection closes, the fields go back to their empty value, and it retries after 1, 2,
4… up to 60 seconds.

The buses come from `DBUS_SESSION_BUS_ADDRESS` and `DBUS_SYSTEM_BUS_ADDRESS`: to test without touching your own,
it is enough to point them at another one. `tests/dbus/run.sh` does that, with a fake program per service. The one
for `polkit` hides its helper inside its own mount namespace: the system does not notice.
