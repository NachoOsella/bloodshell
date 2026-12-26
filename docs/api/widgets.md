# Widgets

Todos aceptan además las propiedades de [cualquier nodo](nodos.md).

## `row`, `col` y `stack`

En fila, en columna y uno encima del otro.

```lua
col { gap = 4, row { gap = 8, text { "a" }, text { "b" } }, stack { row { h = 20, bg = "#333333" }, text { "encima" } } }
```

## `grid`

```lua
grid { cols = 7, gap = 2, text { "L" }, text { "M" }, text { "M" } }
```

| | |
| --- | --- |
| `cols` | Cuántas columnas, todas del mismo ancho. |

## `bar_layout`

Tres partes, con la del medio centrada de verdad mientras los lados lo dejen.

```lua
bar_layout { h = 30, bg = "#1d2021", left = text { "izquierda" }, center = text { "centro" }, right = row { text { "derecha" } } }
```

| | |
| --- | --- |
| `left`, `center`, `right` | Un nodo cada una. Puede faltar cualquiera. |

## `spacer`

`spacer()` ocupa lo que sobra; `spacer(8)` mide eso.

```lua
row { w = 200, text { "a" }, spacer(), text { "b" }, spacer(8), text { "c" } }
```

## `text`

`text { "hola" }`. Un renglón que se corta con puntos suspensivos si no entra.

```lua
text { "<b>Título</b> y texto", markup = true, lines = 3, size = 13, weight = 500, color = "#ebdbb2", max_w = 240 }
```

| | |
| --- | --- |
| `text` | El texto, si no va como hijo. |
| `font`, `size`, `weight`, `italic` | Letra. `weight` va de 100 a 900. |
| `text_align` | `start`, `center` o `end`. |
| `lines` | Hasta cuántos renglones usa: 1. |
| `elide` | `false` lo corta sin puntos suspensivos. |
| `markup` | Entiende `<b>`, `<i>`, `<br>` y entidades; las demás marcas se sacan. |
| `reserve` | Aparta el ancho de este texto, para que los vecinos no se muevan: `reserve = "100%"`. |
| `tnum` | Los números miden todos lo mismo. Ya viene puesto. |
| `leading`, `tracking` | Alto de renglón, en veces el de la letra, y espacio entre letras en píxeles. |

## `icon`

Un símbolo de una fuente de íconos, centrado en un cuadrado para que no mueva a los vecinos. Es un `text`.

```lua
icon { "󰥔", size = 16, font = "Symbols Nerd Font" }
```

## `image`

PNG, JPEG, WebP, GIF, SVG y el PPM que escribe `capture`. Con una sola medida, la otra sale de la proporción.

```lua
image { src = "/usr/share/pixmaps/debian-logo.png", w = 24, h = 24, radius = 4 }
```

| | |
| --- | --- |
| `src` | Una ruta, `file://` o el `"mem:..."` que dan los servicios. Para un ícono por su nombre: `apps.icon("firefox")`. |
| `fit` | `"cover"` llena el lugar y recorta lo que sobra. Si no, entra entera. |

## `button`

Una fila centrada, con el puntero de la mano. Para el resto es un `row`.

```lua
button { text = "Aceptar", h = 26, pad_x = 10, radius = 6, bg = "#32302f", hover_bg = "#45403d", on_click = function() print("sí") end }
```

| | |
| --- | --- |
| `text` | Lo que dice. También puede llevar hijos. |
| `color`, `font`, `size`, `weight` | Letra de ese texto. |

## `slider`

De 0 a 1. Atiende arrastre y rueda. Los hijos van encima del relleno.

```lua
slider { value = audio.volume, on_change = audio.set_volume, w = 160, h = 10, radius = 5, color = "#a9b665", track = "#3c3836" }
```

| | |
| --- | --- |
| `value` | Dónde está. No se mueve solo: la config tiene que cambiarlo en `on_change`. |
| `on_change`, `on_done` | `f(valor)` mientras se mueve, y al soltarlo. |
| `step` | Cuánto cambia con cada paso de la rueda: 0.05. |
| `snap` | Redondea a múltiplos de este valor. |
| `color`, `track` | Relleno y fondo. |
| `knob`, `knob_color` | Ancho y color de una perilla al final del relleno. |
| `fill_animate` | Milisegundos que tarda en moverse el relleno. |

## `switch`

```lua
switch { on = bluetooth.enabled, on_toggle = bluetooth.set_enabled, color = "#a9b665" }
```

| | |
| --- | --- |
| `on` | Si está prendido. |
| `on_toggle` | `f(nuevo)`. |
| `color`, `track`, `knob_color` | Prendido, apagado y perilla. |

## `input`

Un campo de un renglón. Entiende lo habitual: `ctrl+a`, `ctrl+c`, `ctrl+v`, `ctrl+w`, flechas, Inicio y Fin. Su
ventana necesita `keyboard`.

```lua
input { placeholder = "Buscar", focus = true, w = 200, h = 32, pad_x = 10, bg = "#282828", on_submit = function(t) print(t) end }
```

| | |
| --- | --- |
| `text` | Lo que tiene escrito. Si se da, manda la config: hay que actualizarlo en `on_change`. |
| `placeholder`, `placeholder_color` | Lo que se ve vacío. |
| `password` | Muestra puntos y no deja copiar. |
| `focus` | Toma el teclado al aparecer. |
| `on_change`, `on_submit` | `f(texto)` con cada cambio, y con Enter. |
| `selection_color` | Fondo del texto seleccionado. |

## `meter`

Una barra de progreso.

```lua
meter { value = battery.percent / 100, w = 80, h = 6, radius = 3, color = "#a9b665", track = "#3c3836" }
```

| | |
| --- | --- |
| `value` | De 0 a 1. |
| `color`, `track` | Relleno y fondo. |
| `vertical` | De pie. |

## `graph`

```lua
graph { points = { 0.1, 0.4, 0.3, 0.8, 0.6 }, w = 120, h = 30, color = "#7daea3", fill = "#7daea340" }
```

| | |
| --- | --- |
| `points` | Alturas de 0 a 1, repartidas a lo ancho. |
| `color`, `fill` | Línea, y relleno por debajo. |

## `canvas`

Formas sueltas, en píxeles desde su esquina. Necesita medida.

```lua
canvas { w = 40, h = 40, draw = {
  { "arc", 20, 20, 16, 0, 1, "#3c3836", 4 }, { "arc", 20, 20, 16, 0, 0.7, "#a9b665", 4 }, { "circle", 20, 20, 3, "#ffffff" },
} }
```

| | |
| --- | --- |
| `draw` | La lista de formas, en orden: `{ "line", x1, y1, x2, y2, color, grosor }`, `{ "rect", x, y, ancho, alto, color, radio }`, `{ "circle", x, y, radio, color }` y `{ "arc", x, y, radio, desde, hasta, color, grosor }`. Los arcos van de 0 a 1 vuelta, desde arriba y como el reloj. |

## `scroll`

Contenido más alto que su lugar, que se mueve con la rueda. Necesita `h` o `max_h`.

```lua
scroll { h = 40, text { "uno" }, text { "dos" }, text { "tres" }, text { "cuatro" } }
```

| | |
| --- | --- |
| `on_scroll` | `f(y)`: hasta dónde bajó, en píxeles. |
| `scroll_step` | Llama a `on_scroll` recién al cruzar un múltiplo de esta medida. |
| `reveal` | `{ y, alto }`: cuando cambia, se corre lo justo para que ese tramo quede a la vista. |

## `list`

Para listas largas: arma solo las filas que se ven.

```lua
list { items = apps.list, row = 32, h = 320, selected = 1, render = function(app, i) return row { h = 32, text { app.name } } end }
```

| | |
| --- | --- |
| `items` | La lista. Si los elementos tienen `key` o `id`, cada fila conserva su lugar. |
| `render` | `f(elemento, i)` arma una fila. |
| `row` | Alto de cada fila, o `f(elemento, i)` si no son iguales. |
| `h` | Alto máximo; con pocas filas mide menos. |
| `gap` | Espacio entre filas. |
| `selected` | El número de la elegida, que se mantiene a la vista. |
| `w`, `grow` | Ancho. Las demás propiedades de los nodos no las toma: van en lo que la rodea. |
