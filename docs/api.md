# API de Lua

La config es una carpeta con `init.lua`. `require("theme")` carga `theme.lua` de esa carpeta y
`require("bar.clock")`, `bar/clock.lua`; con `require("menus." .. nombre)` entra la carpeta entera. Es Lua 5.1 sin `io`, `os` ni corrutinas. Al guardar se
recarga sola; si algo falla sigue la anterior y el error sale en pantalla con archivo y línea.

## Ventanas

```lua
window {                          -- pegada al borde, con wlr-layer-shell
  name = "bar", namespace = "bloodshell:bar",
  each = "monitor",               -- una por monitor; o monitor = "eDP-1"; sin ninguna, el primero
  anchor = { "top", "left", "right" }, width = 0, height = 30, margin = { top = 5, right = 5 },
  reserve = true,                 -- aparta el lugar para que las ventanas no lo tapen
  layer = "top",                  -- background, bottom, top u overlay
  keyboard = "none",              -- none, on_demand o exclusive
  visible = function(monitor) return true end,
  view = function(monitor) return row {} end,
}
popup {                           -- menú colgado de otra ventana
  name = "menu", parent = "bar",
  anchor_to = "clock",            -- key del nodo bajo el que se abre; puede ser función(monitor)
  offset = 4, width = 420,        -- sin height mide lo que ocupa
  keyboard = true,                -- toma el teclado mientras está abierto
  visible = function(monitor) return ui.open end,
  on_close = function() ui.open = false end,   -- clic afuera, o Escape si no hay on_key
  on_key = function(tecla) end,   -- "Escape", "ctrl+n"
  view = function(monitor) return col {} end,
}
overlay { ... }                   -- window con layer = "overlay"
toast_stack {                     -- pila de avisos: entran, salen y se acomodan animados
  name = "toasts", each = "monitor", anchor = { "top", "right" }, width = 420, gap = 6, ms = 200,
  items = function(monitor) return ui.toasts end,   -- lista; cada elemento con id
  render = function(aviso, monitor) return row {} end,
}
```

`monitor` tiene `name`, `width` y `height`. `visible` y `view` se vuelven a ejecutar solo cuando
cambia algo que leyeron. `click_through = true` deja pasar los clics a lo que está detrás.

## Estado

| | |
| --- | --- |
| `state { a = 1 }` | Tabla vigilada. Leerla en una vista la suscribe; escribir un valor distinto la vuelve a ejecutar. Para cambiar una lista hay que asignar una nueva. |
| `component(function(props) ... end)` | Una parte que se reejecuta sola, sin la ventana que la contiene. `props.key` la identifica en una lista. |
| `remember(function() return ... end)` | Un valor propio de esta instancia, que sobrevive a que se vuelva a ejecutar. |
| `watch(leer, f)` | Llama a `f(nuevo, anterior)` cuando cambia lo que devuelve `leer`. Tiene `stop()`. |
| `defaults { font, size, color }` | Letra de los textos que no digan otra. |

## Nodos

Los hijos van numerados adentro de la tabla. `nil`, `false` y las listas anidadas se aceptan.

| Diseño | |
| --- | --- |
| `row`, `col`, `stack` | En fila, en columna, uno sobre otro. |
| `grid { cols = 4 }` | Columnas iguales. |
| `bar_layout { left, center, right }` | El centro queda centrado mientras los lados lo dejen. |
| `scroll { h = 300 }` | Contenido con rueda. |
| `list { items, row = 32, h = 300, render = f(elemento, i), gap, selected }` | Solo arma las filas que se ven. `row` puede ser función(elemento). |
| `spacer()`, `spacer(8)` | Ocupa lo que sobra, o un tamaño fijo. |

| Contenido | |
| --- | --- |
| `text { "hola" }` | `markup = true` entiende `<b>`, `<i>` y entidades. `reserve = "100%"` aparta ese ancho. `lines`, `elide`, `tnum`. |
| `icon { "󰥔", size = 16 }` | Un símbolo centrado en su cuadrado. |
| `image { src = "/ruta", w, h, fit = "cover" }` | PNG, JPEG, WebP, GIF y SVG. |
| `button { text = "x", on_click = f }` | Fila centrada que atiende clics. |
| `slider { value = 0.4, on_change, on_done, step, color, track, knob }` | De 0 a 1. Atiende arrastre y rueda. |
| `switch { on = true, on_toggle = f(nuevo) }` | |
| `input { text, placeholder, password, focus, on_change, on_submit }` | |
| `meter { value = 0.4, color, track, vertical }` | |
| `graph { points = {0..1}, color, fill }` | |
| `canvas { draw = { {"line", x1, y1, x2, y2, color, grosor}, {"rect", x, y, w, h, color, radio}, {"circle", x, y, r, color}, {"arc", x, y, r, desde, hasta, color, grosor} } }` | |

Propiedades de cualquier nodo: `key`, `w`, `h`, `min_w`, `max_w`, `min_h`, `max_h`, `w_frac`,
`h_frac`, `grow`, `shrink`, `gap`, `pad` (número o `{arriba, derecha, abajo, izquierda}`), `pad_x`,
`pad_y`, `pad_left`..., `align`, `align_self`, `justify`, `bg`, `hover_bg`, `press_bg`, `hover_color`,
`border`, `hover_border`, `border_width`, `radius`, `clip`, `opacity`, `x`, `y`, `cursor`,
`show = "hover" | "idle"`, `hit_left`, `hit_right`, `hit_top`, `hit_bottom` (agrandan la zona de clic), `valign` (dentro de un `stack`), `wrap` (en un
`row`, sigue abajo lo que no entra) `leading` (alto de renglón) y
`tracking` (espacio entre letras). `align = "baseline"` apoya los textos de una fila en la misma línea.

Animación: `animate = 120` hace que color, tamaño, posición y opacidad lleguen a su valor nuevo en
esos milisegundos. `enter = { opacity = 0, y = -6 }` y `exit = {...}` son de dónde viene y a dónde va.
`ease` es `"out"`, `"in"` o `"linear"`. `slide = 200` lleva de a poco un nodo cuyo lugar cambió porque un
vecino apareció o se fue. `countdown = 4000` baja `w_frac` hasta 0 en ese tiempo, se detiene bajo el
puntero y al terminar llama a `on_expire`. Hover y animaciones no ejecutan Lua.

Eventos: `on_click`, `on_right_click`, `on_middle_click`, `on_wheel(pasos)`, `on_hover(adentro)`,
`on_drag(x, y, etapa)` (de 0 a 1 dentro del nodo; etapa es `start`, `move` o `end`), `on_move(x, y)`, `on_change(texto)`, `on_submit(texto)`, `on_scroll(y)`.

## Base

| | |
| --- | --- |
| `exec(cmd)`, `exec(cmd, f(salida, código, errores))` | `cmd` es una lista de argumentos o una línea de shell. |
| `spawn { cmd, on_line, on_exit, input, stdin }` | Devuelve algo con `write`, `close` y `signal`. |
| `timer(ms, f)`, `timer { every = ms, run = f }` | Tiene `stop()`. |
| `animate { from, to, ms, ease, step = f(valor), done }` | Un número que avanza una vez por cuadro. Tiene `stop()`. |
| `file.read(ruta, f)`, `file.write(ruta, texto)`, `file.watch(ruta, f)` | |
| `ipc.on(grupo, función, f)` | `bloodshell ipc call grupo función args...` |
| `env.HOME` | |
| `json.decode(texto)` | |
| `image_size(ruta)` | Ancho y alto de una imagen, o 0, 0. |
| `capture(monitor, ruta, f(ok))` | Guarda en PPM lo que se ve en un monitor. |
| `idle_inhibit(true)` | Mientras tanto la pantalla no se apaga. |
| `time.format("%H:%M")`, `time.date()`, `time.now()`, `time.epoch(año, mes, día)` | En una vista se actualizan solas. |

Batería, energía, red, Bluetooth, medios, notificaciones y bandeja: [servicios de D-Bus](api/servicios-dbus.md).

## Servicios

`system`, `audio` y los demás están en [su página](api/servicios.md).

## Bloqueo de pantalla

`lock_screen` y `session_lock`, experimentales y apagados por defecto: [leer antes de usarlos](api/bloqueo.md).
