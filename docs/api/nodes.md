# Nodos

Una vista arma un árbol de tablas: `row { gap = 8, text { "a" }, text { "b" } }`. Las propiedades van con
nombre y los hijos, numerados. Se aceptan `nil`, `false` y listas anidadas como hijos, así que
`cond and text { "x" }` anda. Un texto o un número suelto es un `text`. Una misma tabla no puede estar en
dos lugares del árbol.

Estas propiedades valen para cualquier nodo. Las de cada uno están en [widgets](widgets.md).

```lua
row {
  pad_x = 12, h = 32, radius = 8, bg = "#282828", hover_bg = "#3c3836", border = "#504945", animate = 120,
  on_click = function() exec("foot") end,
  text { "Terminal" }, text { "abrir", show = "hover" },
}
```

## Medidas

En píxeles lógicos. Lo que no se dice sale del contenido.

| | |
| --- | --- |
| `w`, `h`, `width`, `height` | Ancho y alto fijos. Los largos son otro nombre de los cortos. |
| `min_w`, `max_w`, `min_h`, `max_h` | Topes. |
| `w_frac`, `h_frac` | Una parte del padre, de 0 a 1. |
| `grow` | Se queda con lo que sobra, en proporción a los que también crecen. |
| `shrink` | Cuánto cede si no entra. Los textos ceden solos; una fila que los tenga necesita `shrink = 1`. |
| `gap` | Espacio entre hijos. |
| `pad` | Espacio adentro: un número o `{ arriba, derecha, abajo, izquierda }`. |
| `pad_x`, `pad_y`, `pad_left`, `pad_right`, `pad_top`, `pad_bottom` | De a uno o de a dos lados. |
| `x`, `y` | Lo corre sin mover a los demás. |

## Alineación

| | |
| --- | --- |
| `align` | Los hijos, en el otro sentido: `start`, `center`, `end`, `stretch` o `baseline`, que apoya los textos de una fila en la misma línea. Una fila arranca en `center`; lo demás, en `stretch`. |
| `justify` | Los hijos, a lo largo: `start`, `center`, `end` o `between`. |
| `align_self` | Lo mismo que `align`, para este nodo solo. |
| `valign` | En vertical adentro de un `stack`. |
| `wrap` | Una fila que sigue abajo cuando no entra. |

## Aspecto

Los colores son `"#rgb"`, `"#rrggbb"`, `"#rrggbbaa"` o `"transparent"`.

| | |
| --- | --- |
| `bg`, `border`, `color` | Fondo, borde y letra. `color` no pasa a los hijos. |
| `border_width` | 1 si hay `border`. El borde va por dentro y se dibuja antes que los hijos: uno pegado al filo lo tapa. |
| `radius` | Esquinas redondeadas. |
| `hover_bg`, `hover_border`, `hover_color` | Con el puntero encima. Lo que está adentro de algo que atiende clics se resalta junto con eso. |
| `press_bg` | Mientras se aprieta. |
| `show` | `"hover"`: se ve solo con el puntero encima. `"idle"`: solo sin él. El lugar lo ocupa siempre. |
| `opacity` | De 0 a 1, con todo lo de adentro. |
| `clip` | No deja que los hijos se dibujen afuera. |
| `cursor` | `default`, `pointer`, `text`, `crosshair`, `grab`, `move`, `ew` o `ns`. |

## Animación

El puntero y las animaciones no ejecutan Lua.

| | |
| --- | --- |
| `animate` | Milisegundos que tardan en llegar los cambios de color, ancho, opacidad, `x` e `y`. |
| `ease` | `"out"` (la de siempre), `"in"` o `"linear"`. |
| `enter` | De dónde viene al aparecer: `{ opacity = 0, x = 0, y = -6 }`. Necesita `animate`. |
| `exit` | A dónde va cuando se cierra su ventana. |
| `slide` | Milisegundos que tarda en acomodarse cuando un vecino aparece o se va. |
| `countdown` | Baja `w_frac` hasta 0 en esos milisegundos. Se detiene con el puntero encima. |

## Eventos

| | |
| --- | --- |
| `on_click`, `on_right_click`, `on_middle_click` | `f(x, y, ancho, alto)`: dónde fue adentro del nodo y cuánto mide. |
| `on_wheel` | `f(pasos, pasos_horizontales)`; positivo hacia abajo. |
| `on_hover` | `f(adentro)`, al entrar y al salir. |
| `on_move` | `f(x, y)`, de 0 a 1. |
| `on_drag` | `f(x, y, etapa)`, de 0 a 1. La etapa es `"start"`, `"move"` o `"end"`. |
| `on_expire` | Terminó su `countdown`. |
| `hit_left`, `hit_right`, `hit_top`, `hit_bottom` | Píxeles que se agranda la zona de clic hacia cada lado. |

## Identidad

| | |
| --- | --- |
| `key` | Quién es, aunque cambie de lugar. Va en los elementos de una lista, para que cada uno conserve su animación, y en el nodo del que cuelga un `popup`. |
