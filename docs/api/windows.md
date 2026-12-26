# Ventanas

Se declaran al cargar la config, una vez cada una. `visible` y `view` se vuelven a ejecutar solo cuando
cambia algo que leyeron.

## Propiedades de todas

| | |
| --- | --- |
| `name` | Nombre para `bloodshell inspect`, y para que un menú diga de quién cuelga. |
| `view` | `función(monitor)` que devuelve el nodo a dibujar. `monitor` tiene `name`, `width` y `height`. |
| `visible` | `función(monitor)` o un valor fijo. Sin ella está siempre a la vista. |
| `each` | `"monitor"`: una por monitor. |
| `monitor` | O el nombre de uno. Sin `each` ni `monitor` va en el primero. |
| `width`, `height` | En píxeles lógicos, o `función(monitor)`, que se mira al abrir. La que falte se mide por el contenido. |

## `window`

Pegada a un borde, con `wlr-layer-shell`.

```lua
window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor) return row { h = 30, pad_x = 10, bg = "#1d2021", text { monitor.name } } end,
}
```

| | |
| --- | --- |
| `anchor` | Lista de bordes: `top`, `bottom`, `left`, `right`. Con dos opuestos se estira y esa medida la pone el compositor; sin ninguno queda en el centro. |
| `margin` | Un número o `{ top, right, bottom, left }`. Se cuenta desde lo que otra barra ya apartó. |
| `reserve` | `true` aparta su alto para que las ventanas no la tapen. Un número aparta esa medida: sirve para una barra al costado. |
| `layer` | `background`, `bottom`, `top` (la de siempre) u `overlay`. |
| `keyboard` | `none` (la de siempre), `on_demand` o `exclusive`. |
| `on_key` | `función(tecla, texto)`: `"a"`, `"Escape"`, `"Return"`, `"ctrl+n"`, `"shift+Tab"`. No le llega lo que edita un `input`. |
| `click_through` | Los clics pasan a lo que hay detrás. |
| `namespace` | Con qué nombre la ven las reglas del compositor. Si no, `bloodshell`. |

## `overlay`

Lo mismo que `window`, con `layer = "overlay"`: por encima de todo, incluso de una ventana en pantalla completa.

```lua
overlay {
  name = "cartel", anchor = { "bottom" }, margin = { bottom = 90 }, click_through = true,
  view = function() return row { pad = 12, radius = 8, bg = "#1d2021", text { "Volumen 50%" } } end,
}
```

## `popup`

Un menú que cuelga de otra ventana, centrado bajo uno de sus nodos. Si no entra en la pantalla se corre.

```lua
local ui = state { open = false }
window {
  name = "bar", anchor = { "top", "left", "right" }, height = 30,
  view = function()
    return row { button { key = "menu", text = "Menú", on_click = function() ui.open = not ui.open end } }
  end,
}
popup {
  name = "menu", parent = "bar", anchor_to = "menu", offset = 4, width = 240, keyboard = true,
  visible = function() return ui.open end,
  on_close = function() ui.open = false end,
  view = function() return col { pad = 12, bg = "#1d2021", text { "Hola" } } end,
}
```

| | |
| --- | --- |
| `parent` | El `name` de la ventana de la que cuelga. Tiene que estar en el mismo monitor: si la barra es `each`, el menú también. |
| `anchor_to` | La `key` del nodo bajo el que se abre, o `función(monitor)`. Sin ella, el centro. |
| `offset` | Distancia al borde de la barra. |
| `keyboard` | `true`: las teclas van al menú mientras está abierto, y un clic afuera lo cierra. |
| `on_close` | Hubo un clic afuera, o Escape si no hay `on_key`. Cerrarlo es cosa de la config: hay que cambiar lo que lee `visible`. |
| `on_key` | Como en `window`. Con ella, Escape también hay que atenderlo. |

## `toast_stack`

Una pila de avisos: entran, salen y se acomodan animados. Acepta lo de `window`, y `visible` la esconde entera.

```lua
local ui = state { toasts = { { id = 1, text = "Hola" } } }
toast_stack {
  name = "toasts", anchor = { "top", "right" }, width = 320,
  items = function(monitor) return ui.toasts end,
  render = function(toast, monitor) return row { pad = 12, bg = "#1d2021", text { toast.text } } end,
}
```

| | |
| --- | --- |
| `items` | `función(monitor)` con la lista a mostrar. Cada elemento lleva un `id` propio. |
| `render` | `función(elemento, monitor)` que arma uno. |
| `gap` | Espacio entre avisos: 6. |
| `ms` | Cuánto tardan en entrar, salir y acomodarse: 200. |
| `slide` | Desde cuántos píxeles a la derecha entran: 24. |
