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
| `sensors` | `{ cpu, nvme, board, wifi, mhz }`, in °C and MHz. The ones the machine does not have are missing | `sensors`, 2 s |
| `disk` | `{ used, total }` of `/` | `disk`, 4 s |
| `processes` | `{ pid, name, cpu, memory }`, with `cpu` as a percent of the whole machine, sorted by it. The 30 that use the most memory and, of the rest, the 30 that use the most CPU | `processes`, 4 s |

| Request | |
| --- | --- |
| `top_memory(f)` | Adds up the PSS of the processes per program and calls `f` with the ten largest: `{ name, memory }`. |

`system.keep("cpu")` keeps a part on, for example so the graph has history when the menu opens.

## `brightness`

```lua
slider { value = brightness.percent / 100, w = 120, on_change = function(v) brightness.set(math.max(v * 100, 1)) end }
```

| | |
| --- | --- |
| `available`, `percent` | Whether there is brightness control, and its level from 0 to 100. |
| `error` | Why the last request could not be fulfilled. |
| `set(percent)` | From 1 to 100. Writes directly if there is permission, and otherwise uses `brightnessctl`. |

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
