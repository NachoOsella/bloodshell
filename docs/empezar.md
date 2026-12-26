# Empezar

Hace falta un compositor de Wayland con `wlr-layer-shell`: Hyprland, Sway, niri u otro.

## Instalar

Con [Blood](https://github.com/anomalyco/blood) 0.0.23 y, en Arch,
`wayland libxkbcommon freetype2 harfbuzz fontconfig libpipewire gcc pkgconf python`:

```sh
tools/build.sh
sudo install -m755 build/bloodshell /usr/local/bin/bloodshell
```

Para probar sin instalar alcanza con `build/bloodshell` en lugar de `bloodshell`.

Algunos servicios usan programas de afuera, solo si se los lee: `wpctl` para cambiar el volumen, UPower para la
batería, iwd para el Wi-Fi, BlueZ para el Bluetooth.

## Correr un ejemplo

```sh
bloodshell run examples/completa
```

| | |
| --- | --- |
| [`minima`](../examples/minima/init.lua) | Una barra corta: escritorios, hora, volumen y batería. |
| [`completa`](../examples/completa/init.lua) | Barra con bandeja, menú, avisos, indicador de volumen y brillo, y lanzador. |
| [`sway`](../examples/sway/init.lua) | Una barra de tareas abajo, para Sway y niri. |

Se corta con `ctrl+c`. Si ya hay otra barra se ven las dos; si hay otro programa de notificaciones, los
avisos siguen llegándole a ese.

## La primera barra

La config vive en `~/.config/bloodshell/init.lua`:

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return row { h = 30, pad_x = 12, bg = "#2e3440", text { "Hola" }, spacer(), text { time.format("%H:%M") } }
  end,
}
```

Con `bloodshell run`, sin carpeta, corre esa. No hace falta reiniciarla: al guardar se recarga sola. Si algo
está mal sigue la anterior y aparece un cartel con el archivo y la línea.

Ahora un botón con estado. `ui` es una tabla vigilada: cuando cambia, se vuelve a dibujar lo que la leyó.

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }
local ui = state { long = false }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 12, bg = "#2e3440",
      left = text { wm.window.title, max_w = 400 },
      center = button {
        text = time.format(ui.long and "%d/%m/%Y %H:%M" or "%H:%M"), h = 22, pad_x = 8, radius = 5, hover_bg = "#3b4252",
        on_click = function() ui.long = not ui.long end,
      },
      right = battery.available and text { battery.percent .. "%" } or nil,
    }
  end,
}
```

Desde acá conviene copiar algo de `examples/` y cambiarlo, con la [API](api.md) al lado: primero
[nodos](api/nodos.md) y [widgets](api/widgets.md).

## Que arranque con el escritorio

| | |
| --- | --- |
| Hyprland, en `hyprland.conf` | `exec-once = bloodshell run` |
| Sway | `exec bloodshell run` |
| niri | `spawn-at-startup "bloodshell" "run"` |

Lo que la config registra con `ipc.on` se llama desde un atajo del compositor. Con el ejemplo completo, en Sway:

```
bindsym $mod+d exec bloodshell ipc call launcher toggle
```

## Cuando algo no sale

| | |
| --- | --- |
| `bloodshell check carpeta` | Revisa la config sin abrir ventanas. |
| `bloodshell inspect` | El árbol de cada ventana abierta, con la medida y el lugar de cada nodo. |
| `bloodshell stats` | Cuadros, memoria y tiempo de Lua por ventana. |
| `bloodshell reload` | Vuelve a leer la config. |

Los errores, y lo que la config escriba con `print`, salen en la terminal donde corre.
