# Compositor: escritorios y ventanas

`wm` y `windows` sirven para una config que ande en cualquier compositor. `hypr` da lo propio de Hyprland,
con más detalle. Cómo se usan todos: [servicios](servicios.md).

## `wm`

Escritorios y ventana activa en Hyprland, Sway y niri.

```lua
window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30,
  view = function(monitor)
    local out = { gap = 4 }
    for _, w in ipairs(wm.workspaces) do
      if w.monitor == monitor.name then
        out[#out + 1] = button { key = tostring(w.id), text = w.name, opacity = w.visible and 1 or 0.6, on_click = function() wm.focus_workspace(w.id) end }
      end
    end
    return row { gap = 12, row(out), text { wm.window.title } }
  end,
}
```

| | |
| --- | --- |
| `kind` | `"hyprland"`, `"sway"`, `"niri"`, o `""` si no es ninguno. |
| `workspaces` | `{ id, name, monitor, focused, visible, urgent, windows }`. `visible` es el que se ve en su monitor, aunque el foco esté en otro, y `windows` cuántas ventanas tiene. En niri, los que no tienen nombre llevan su posición. |
| `monitors` | `{ name, workspace, focused }`. `workspace` es el `id` del que se está viendo. |
| `window` | `{ title, app }` de la ventana activa; vacíos si no hay. |
| `focus_workspace(id)` | Va a ese escritorio. Con un texto va por nombre (en niri, `"2"` es la posición) y, en Hyprland y Sway, lo crea si no existe. |

Si un compositor corre adentro de otro, manda el que diga `XDG_CURRENT_DESKTOP`.

## `windows`

Las ventanas de los demás programas, en cualquier compositor con `wlr-foreign-toplevel-management`
(Hyprland, Sway, niri y otros).

```lua
window {
  name = "tasks",
  view = function()
    local out = { gap = 4 }
    for i, w in ipairs(windows.list) do
      out[i] = button { key = w.id, text = w.title, on_click = function() windows.focus(w.id) end, on_middle_click = function() windows.close(w.id) end }
    end
    return row(out)
  end,
}
```

| | |
| --- | --- |
| `available` | `false` si el compositor no lo ofrece. |
| `list` | `{ id, title, app, active, monitors }`, en el orden en que se abrieron. `app` es la clase, y `monitors` una lista de nombres. Sway 1.12 la deja vacía mientras la ventana está en un escritorio que no se ve. |
| `focus(id)`, `close(id)` | Le da el foco, o le pide que se cierre. |

## `hypr`

Solo Hyprland, por sus dos sockets.

```lua
button { text = hypr.window.title, on_click = function() hypr.dispatch("togglefloating") end }
```

| | |
| --- | --- |
| `available` | Está corriendo y contestó. |
| `monitors` | `{ name, x, y, width, height, scale, workspace, focused, fullscreen }`. `workspace` es el `id` del que se ve, y `fullscreen`, que ahí hay una ventana en pantalla completa. |
| `workspaces` | `{ id, name, monitor, windows, fullscreen }`, por `id`. |
| `window` | `{ title, class, address }` de la activa. |
| `active_workspace`, `focused_monitor` | El `id` del escritorio y el nombre del monitor con el foco. |
| `urgent` | Los `id` de los escritorios con una ventana que pide atención. |
| `submap` | El mapa de teclas en uso, o `nil` si todavía no cambió. |
| `dispatch(orden)` | Como `hyprctl dispatch`. |
| `query(pedido, f)` | Manda el pedido tal cual al socket (`"j/clients"`) y llama a `f(texto)`. |
| `on(evento, f)` | Cualquier evento del [socket 2](https://wiki.hypr.land/IPC/), por su nombre: `f(datos)`. |
