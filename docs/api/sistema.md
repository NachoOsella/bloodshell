# Sistema

Cómo se usan todos: [servicios](servicios.md).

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

Cada parte se mide por separado y solo mientras alguien la lee. Tamaños en bytes.

| Campo | Qué es | Parte, y cada cuánto |
| --- | --- | --- |
| `cpu`, `cores`, `cpu_history` | De 0 a 100: el total, la lista por núcleo y las últimas 60 medidas del total | `cpu`, 2 s |
| `load` | `{ 1 min, 5 min, 15 min }` | `load`, 2 s |
| `memory` | `{ used, total, ratio, swap_used, swap_total }` | `memory`, 10 s, o 2 s si además se lee `load` |
| `uptime` | Segundos | `uptime`, 1 min |
| `kernel` | La versión | `kernel`, una vez |
| `sensors` | `{ cpu, nvme, board, wifi, mhz }`, en °C y MHz. Falta el que la máquina no tenga | `sensors`, 2 s |
| `disk` | `{ used, total }` de `/` | `disk`, 4 s |
| `processes` | `{ pid, name, cpu, memory }`, con `cpu` en % de toda la máquina y ordenados por eso. Los 30 que más memoria usan y, de los demás, los 30 que más CPU | `processes`, 4 s |

| Pedido | |
| --- | --- |
| `top_memory(f)` | Suma el PSS de los procesos por programa y llama a `f` con los diez mayores: `{ name, memory }`. |

`system.keep("cpu")` deja prendida una parte, por ejemplo para que el gráfico tenga historia al abrir el menú.

## `brightness`

```lua
slider { value = brightness.percent / 100, w = 120, on_change = function(v) brightness.set(math.max(v * 100, 1)) end }
```

| | |
| --- | --- |
| `available`, `percent` | Hay control de brillo, y cuánto, de 0 a 100. |
| `error` | Por qué no se pudo cumplir el último pedido. |
| `set(porcentaje)` | De 1 a 100. Escribe directo si hay permiso y si no usa `brightnessctl`. |

## `battery`

Por UPower.

```lua
text { battery.available and battery.percent .. "%" or "Enchufada", color = battery.percent < 15 and "#ea6962" or "#d4be98" }
```

| | |
| --- | --- |
| `available`, `percent` | Hay batería, y su carga de 0 a 100. |
| `state` | `unknown`, `charging`, `discharging`, `empty`, `full`, `pending-charge` o `pending-discharge`. |
| `charging`, `full`, `plugged`, `on_battery` | Verdadero o falso. |
| `to_full`, `to_empty` | Segundos que faltan; 0 si no se sabe. |
| `rate`, `energy`, `capacity` | W, Wh y Wh con la carga completa. |
| `health` | De 0 a 100 respecto de la capacidad de fábrica; -1 si no se sabe. |
| `devices` | Periféricos con batería: `{ name, percent, kind }`, con `kind` como `mouse` o `headset`. |

## `power`

Los perfiles de power-profiles-daemon.

```lua
button { text = power.profile, on_click = function() power.set_profile("balanced") end }
```

| | |
| --- | --- |
| `available`, `profile`, `profiles` | Si está, el perfil en uso y la lista de nombres. |
| `set_profile(nombre)` | |
| `on("error", f)` | |
