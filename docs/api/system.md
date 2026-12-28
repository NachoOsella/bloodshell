# System

How to use all of them: [services](services.md).

## `system`

```lua
window {
  name = "cpu",
  view = function()
    local points = {}
    for i, v in ipairs(system.cpu_history) do points[i] = v / 100 end
    return row { gap = 8, text { "CPU " .. math.floor(system.cpu) .. "%", reserve = "CPU 100%" }, graph { points = points, w = 60, h = 18 } }
  end,
}
```

Each part is measured separately, and only while someone reads it. Sizes in bytes.

| Field | What it is | Part, and how often |
| --- | --- | --- |
| `cpu`, `cores`, `cpu_history` | From 0 to 100: the total, the list per core, and the last 60 readings of the total | `cpu`, 2 s |
| `load` | `{ 1 min, 5 min, 15 min }` | `load`, 2 s |
| `memory` | `{ used, total, ratio, swap_used, swap_total }` | `memory`, 10 s, or 2 s if `load` is also read |
| `uptime` | Seconds | `uptime`, 1 min |
| `kernel` | The version | `kernel`, once |
| `sensors` | `{ cpu, gpu, nvme, board, wifi, memory, battery, mhz }`: one of each kind, in °C, and the MHz of the processor. The ones the machine does not have are missing | `sensors`, 2 s |
| `temperatures`, `fans` | Every sensor there is: `{ chip, label, kind, value }`, in °C and in turns per minute. `chip` is the name of the driver, such as `coretemp`, and `kind` one of the names of `sensors`, or empty | `thermal`, 2 s |
| `disk` | `{ used, total, free }` of `/` | `disk`, 4 s |
| `disks` | One for each disk that is mounted: `{ path, device, kind, used, total, free }`, with `kind` such as `ext4`. Neither the ones on the network, which can hang, nor the images of programs | `disks`, 4 s |
| `caps_lock`, `num_lock` | Whether they are on, by their lights: with a keyboard without lights they stay `false` | `locks`, 1 s |
| `processes` | `{ pid, name, cpu, memory }`, with `cpu` as a percent of the whole machine, sorted by it. The 30 that use the most memory and, of the rest, the 30 that use the most CPU | `processes`, 4 s |

| Request | |
| --- | --- |
| `top_memory(f)` | Adds up the PSS of the processes per program and calls `f` with the ten largest: `{ name, memory }`. |

```lua
window { name = "disks", view = function()
  local out = { gap = 4 }
  for i, d in ipairs(system.disks) do out[i] = text { d.path .. "  " .. math.floor(d.used / d.total * 100) .. "%" } end
  return col(out)
end }
```

`system.keep("cpu")` keeps a part on, for example so the graph has history when the menu opens.

## `gpu`

The graphics card, as its driver tells it in `/sys`: amdgpu, i915, xe and nouveau.

```lua
row { gpu.available and text { gpu.vendor .. " " .. (gpu.asleep and "asleep" or math.floor(gpu.busy or 0) .. "%") } }
```

| | |
| --- | --- |
| `available`, `vendor`, `driver` | Whether there is one, `AMD`, `Intel` or `NVIDIA`, and the driver. |
| `busy`, `temp`, `watts`, `mhz` | From 0 to 100, °C, W and MHz. `nil` for what the driver does not say: Intel does not say `busy`. |
| `memory` | `{ used, total }` in bytes, or `nil`. |
| `asleep` | A laptop turns off the card it is not using. Then nothing is asked, because asking would wake it. |
| `list` | All of them, with these same fields. The first ones are the one that draws the most. |

The driver of NVIDIA says almost nothing in `/sys`. With a [service](integrations.md) of the config, `nvidia-smi` tells the rest:

```lua
local nvidia = service {
  defaults = { busy = 0, temp = 0 }, every = "2s",
  run = function(self)
    exec({ "nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits" }, function(out)
      local busy, temp = out:match("(%d+), (%d+)")
      self.busy, self.temp = tonumber(busy) or 0, tonumber(temp) or 0
    end)
  end,
}
window { name = "card", view = function() return text { nvidia.busy .. "%  " .. nvidia.temp .. "°" } end }
```

## `brightness`

The screen of a laptop, the monitors on a cable that speak DDC/CI, and the light of the keyboard.

```lua
slider { value = brightness.percent / 100, w = 120, on_change = function(v) brightness.set(math.max(v * 100, 1)) end }
```

| | |
| --- | --- |
| `available`, `percent` | Whether there is brightness control, and its level from 0 to 100: the one of the screen of the laptop or, without one, of the first monitor. |
| `list` | All the lights: `{ id, kind, name, monitor, percent }`. `kind` is `panel`, `monitor` or `keyboard`, and `monitor` the name of its output, like the one a view of a window gets. |
| `error` | Why the last request could not be fulfilled. |
| `set(percent, id)` | From 1 to 100, and from 0 for a keyboard. Without `id`, the main one. |

A panel and a keyboard are written directly if there is permission, and otherwise through logind, which allows it to
whoever is sitting at the machine. A monitor needs access to `/dev/i2c-*`: `bloodshell doctor` says how to give it. A
monitor takes about a tenth of a second to answer, so while a control is dragged only the last value is sent.

```lua
window { name = "lights", view = function()
  local out = { gap = 6 }
  for i, light in ipairs(brightness.list) do
    out[i] = slider { key = light.id, value = light.percent / 100, w = 120, on_change = function(v) brightness.set(v * 100, light.id) end }
  end
  return col(out)
end }
```

## `battery`

Through UPower.

```lua
text { battery.available and battery.percent .. "%" or "Plugged in", color = battery.percent < 15 and "#ea6962" or "#d4be98" }
```

| | |
| --- | --- |
| `available`, `percent` | Whether there is a battery, and its charge from 0 to 100. |
| `state` | `unknown`, `charging`, `discharging`, `empty`, `full`, `pending-charge` or `pending-discharge`. |
| `charging`, `full`, `plugged`, `on_battery` | True or false. |
| `to_full`, `to_empty` | Seconds left; 0 if unknown. |
| `rate`, `energy`, `capacity` | W, Wh, and Wh at full charge. |
| `health` | From 0 to 100 relative to the factory capacity; -1 if unknown. |
| `devices` | Peripherals with a battery: `{ name, percent, kind, state }`, with `kind` such as `mouse` or `headset`. |
| `batteries` | The ones of the computer, for the laptops that have two: `{ name, model, percent, state, health, rate, energy, capacity, to_full, to_empty }`. |

## `power`

The profiles from power-profiles-daemon.

```lua
button { text = power.profile, on_click = function() power.set_profile("balanced") end }
```

| | |
| --- | --- |
| `available`, `profile`, `profiles` | Whether it is available, the profile in use, and the list of names. |
| `degraded` | Why `performance` cannot give its best, such as `lap-detected` or `high-operating-temperature`. Empty if it can. |
| `holds` | The programs that asked for a profile while they run: `{ app, profile, reason }`. |
| `set_profile(name)` | |
| `on("error", f)` | |

## `session`

The session of the user and the machine, through logind (or elogind).

```lua
session.on("sleep", function(starts) if starts then exec { "hyprlock" } end end)
window { name = "leave", view = function()
  return button { text = "Sleep", enabled = session.can.suspend, on_click = function() session.suspend() end }
end }
```

| | |
| --- | --- |
| `available` | Whether there is a logind. |
| `id`, `kind`, `active` | Its name, `wayland` or another, and whether it is the one on the screen. |
| `locked`, `idle` | What logind was told: `locked` is only true if the lock screen says so. |
| `can` | What this machine allows: `{ suspend, hibernate, hybrid_sleep, suspend_then_hibernate, power_off, reboot }`. |
| `suspend()`, `hibernate()`, `hybrid_sleep()`, `suspend_then_hibernate()`, `power_off()`, `reboot()` | If it needs a password, polkit asks for it. |
| `lock()` | Asks for the lock: whoever listens to `on("lock")` has to do it, this config or `swayidle`. |
| `logout()` | Closes the compositor, in its own words, or the session if it is another one. |
| `inhibit(what, why)` | It does not happen until `stop()` of what it returns is called. `what` is `"sleep"`, `"idle"`, `"shutdown"` or `"handle-lid-switch"`, or several with `:`. |
| `on("sleep", f)`, `on("shutdown", f)` | `f(true)` just before, and `f(false)` when it is back. While something listens to `sleep`, the machine waits a moment for it, which is enough to lock. |
| `on("lock", f)`, `on("unlock", f)` | Somebody asked for it: `loginctl lock-session`, or `lock()`. |
| `on("error", f)` | |

## `keyboard`

The layout of the keyboard, the same in Hyprland, Sway and niri. It is loaded only if the config names it.

```lua
row { #keyboard.layouts > 1 and button { text = keyboard.code:upper(), on_click = function() keyboard.next() end } }
```

| | |
| --- | --- |
| `available` | `false` in another compositor. |
| `layout`, `code` | The one in use: `"Spanish (Latin American)"` and `"latam"`. |
| `layouts`, `index` | All of them, `{ name, code }`, and which one is in use. |
| `next()`, `previous()`, `set(index)` | Changes it, in all the keyboards. |

Caps Lock and Num Lock are in [`system`](#system).
