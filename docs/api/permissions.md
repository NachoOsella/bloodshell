# Permisos

## `polkit`

bloodshell es el agente de la sesión mientras alguien lea `polkit` o llame a `polkit.keep()`: cuando un
programa necesita permisos, el pedido llega acá. Puede haber uno solo por sesión; si ya hay otro (por
ejemplo `hyprpolkitagent`), `available` queda en falso y llega el evento `"error"(texto)`. Hay que cerrar
el otro antes de arrancar bloodshell.

`polkit.request` es `nil` cuando no hay nada que contestar. Si llegan varios, espera cada uno su turno.

| | |
| --- | --- |
| `available` | Este es el agente de la sesión. |
| `request` | El pedido de ahora, o `nil`. |
| `respond(texto)`, `cancel()` | Contesta, o lo rechaza. |
| `on("error", f)` | Por qué no se pudo ser el agente. |

Qué trae `request`:

- `id` y `action`: un número distinto por pedido, y el nombre de la acción de polkit.
- `message` e `icon`: para qué hace falta, en el idioma de la sesión, y un ícono que puede ser `""`.
- `user`: quién se identifica. La persona si alcanza con ella, si no el primer administrador.
- `prompt` y `echo`: qué escribir y si se puede mostrar. `prompt` es `""` mientras se comprueba.
- `error` e `info`: lo último que avisó PAM. Con una contraseña equivocada vuelve a preguntar.

```lua
polkit.keep()
overlay {
  name = "polkit", width = 380, keyboard = "exclusive",
  visible = function() return polkit.request ~= nil end,
  view = function()
    local r = polkit.request
    if not r then return col {} end
    return col { pad = 16, gap = 8, bg = "#282828",
      text { r.message, lines = 4 }, text { r.error, color = "#ea6962" },
      input { key = "clave" .. r.id, focus = true, password = not r.echo, placeholder = r.prompt, on_submit = polkit.respond },
      button { text = "Cancelar", on_click = function() polkit.cancel() end },
    }
  end,
}
```

La contraseña va por una tubería a `polkit-agent-helper-1`, el programa de polkit que la comprueba con PAM, o
al socket `/run/polkit/agent-helper.socket` que lo reemplaza desde polkit 127. No aparece en `stats`,
`inspect`, registros ni argumentos, no se puede copiar desde el campo, y un `input` con `password` sin
`text` se borra al enviarlo. El motor pisa con ceros la copia que escribe; las de la máquina de Lua se
liberan pero no se pisan, así que conviene pasarla directo a `respond` y no guardarla en un `state`.
