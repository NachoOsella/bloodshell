# Estado

Una vista es una función que devuelve lo que hay que mostrar. El motor anota qué datos leyó y la vuelve a
ejecutar cuando cambia alguno: nunca hay que pedir que se redibuje.

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }
local ui = state { count = 0 }

local counter = component(function(props)
  local mine = remember(function() return state { clicks = 0 } end)
  return button {
    text = props.name .. ": " .. mine.clicks,
    on_click = function() mine.clicks = mine.clicks + 1; ui.count = ui.count + 1 end,
  }
end)

window {
  name = "bar", anchor = { "top", "left", "right" }, height = 30,
  view = function() return row { gap = 12, counter { name = "Uno" }, counter { name = "Dos" }, text { ui.count } } end,
}
watch(function() return ui.count end, function(now, before) print(before, now) end)
```

| | |
| --- | --- |
| `state { a = 1 }` | Una tabla vigilada. Escribir un valor igual al que había no despierta a nadie. Una lista de adentro no se vigila: para cambiarla hay que asignar una nueva. |
| `component(función(props))` | Una parte que se vuelve a ejecutar sola, sin la vista que la contiene. Conviene para lo que cambia seguido. En una lista, `props.key` dice cuál es cuál. |
| `remember(función)` | Un valor propio de esta instancia, que sobrevive a que la vista se vuelva a ejecutar. Hay que llamarlo siempre en el mismo orden. |
| `watch(leer, función(nuevo, anterior))` | Avisa cuando cambia lo que devuelve `leer`. No llama al arrancar. Devuelve algo con `stop()`. |
| `defaults { font, size, color }` | La letra de los textos que no digan otra. Va una vez, al principio. |

`state` se vacía al recargar la config.
