# Compositor: escritorios y ventanas

`wm` sirve para una config que ande en cualquier compositor. `hypr` da lo propio de Hyprland, con más
detalle. `windows` lista las ventanas ajenas.

## `wm`: Hyprland, Sway y niri

```lua
view = function(monitor)
  local buttons = { gap = 4 }
  for i, w in ipairs(wm.workspaces) do
    buttons[i] = button { text = w.name, opacity = w.focused and 1 or 0.6, on_click = function() wm.focus_workspace(w.id) end }
  end
  return row(buttons)
end
```

| | |
| --- | --- |
| `kind` | `"hyprland"`, `"sway"`, `"niri"`, o `""` si no es ninguno. |
| `workspaces` | `{ id, name, monitor, focused, visible, urgent, windows }`. `visible` es el que se ve en su monitor, aunque el foco esté en otro, y `windows` cuántas ventanas tiene. En niri, los que no tienen nombre llevan su posición. |
| `monitors` | `{ name, workspace, focused }`. `workspace` es el `id` del que se está viendo. |
| `window` | `{ title, app }` de la ventana activa; vacíos si no hay. |
| `focus_workspace(id)` | Va a ese escritorio. Con un texto va por nombre (en niri, `"2"` es la posición) y, en Hyprland y Sway, lo crea si no existe. |

Si un compositor corre adentro de otro, manda el que diga `XDG_CURRENT_DESKTOP`.
