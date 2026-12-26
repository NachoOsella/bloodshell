# Programas

Lo que instalan, copian, avisan y dejan en la bandeja los demás programas. Cómo se usan todos:
[servicios](servicios.md).

## `apps`

Los programas instalados, por sus archivos `.desktop`. Se actualiza solo cuando se instala o se borra uno.

```lua
window {
  name = "dock",
  view = function()
    local app = apps.find("foot")
    return app and button { on_click = function() apps.launch(app.id) end, image { src = apps.icon(app.icon), w = 24, h = 24 } }
  end,
}
```

| | |
| --- | --- |
| `list` | `{ id, name, generic, comment, icon, exec, terminal, keywords, class }`, por orden alfabético y en el idioma del sistema. `class` es la clase de sus ventanas, si la declara. |
| `launch(id)` | Lo abre. Los de terminal usan `$TERMINAL` o la primera que encuentre. |
| `icon(nombre)` | La ruta del ícono, o `nil`. Responde en el acto. Una ruta completa también vale. |
| `find(nombre)` | El programa de una ventana o una notificación: compara id, clase, nombre y orden. `nil` si no hay. |
| `on("error", f)` | `f(id)`: ese no se pudo abrir. |

El tema de íconos sale de `qt6ct`, `qt5ct`, `gtk-3.0` o `gtk-4.0`, el primero que nombre uno instalado,
y si no, Adwaita. Cambiarlo se nota al recargar la config. Buscar un ícono que falta cuesta hasta
2 ms con Papirus; las respuestas se guardan, hasta 512.

## `clipboard`

```lua
button { text = "Copiar la fecha", on_click = function() clipboard.copy(time.format("%F")) end }
```

| | |
| --- | --- |
| `text` | El texto copiado, hasta 1 MB. Vacío si es una imagen. |
| `copy(texto)` | Sigue disponible aunque se cierre el menú que lo pidió, mientras corra bloodshell. |
| `read(f)` | Llama una vez a `f(texto)`, sin quedarse mirando los cambios. |
| `on("error", f)` | |

## `notifications`

bloodshell es el servidor de `org.freedesktop.Notifications` mientras alguien use el servicio: conviene
`notifications.keep()`. Si otro programa ya lo es, `available` queda en falso, no se le saca el nombre y
se ocupa su lugar cuando termine.

```lua
notifications.keep()
notifications.on("added", function(n) print(n.app, n.summary) end)
window {
  name = "last",
  view = function()
    local n = notifications.list[1]
    return n and button { text = n.summary, on_click = function() notifications.dismiss(n.id) end }
  end,
}
```

| | |
| --- | --- |
| `available` | El servidor es bloodshell. |
| `list` | De la más nueva a la más vieja, 300 como mucho. |
| `dismiss(id)` | La cierra porque la persona quiso. |
| `expire(id)` | La cierra porque venció. El motor no la vence solo: eso es de la config. |
| `invoke(id, acción)` | Avisa al programa, y la cierra si no es `resident`. |
| `on("added", f)`, `on("updated", f)` | `f(aviso)`: llegó uno, o un programa lo reemplazó. |
| `on("closed", f)` | `f(id)`. |

Cada aviso tiene:

- `id`, `app`, `desktop_entry`, `summary`, `category` y `time`, cuándo llegó en segundos desde 1970;
- `body`, con el marcado de la especificación (`<b>`, `<i>`, `<a>`, `<img>`) sin tocar;
- `icon` e `image`: un nombre, una ruta o, en `image`, un `"mem:..."` si llegaron los píxeles. Con
  `image { src = apps.icon(n.image) or n.image }` andan los tres;
- `urgency`: 0 baja, 1 normal, 2 crítica;
- `actions`: lista de `{ id, label }`. `"default"` es el clic en el aviso;
- `timeout`: lo que pidió el programa en ms. -1 lo decide la config, 0 no vence;
- `resident`, no se cierra al usar una acción, y `transient`, no hay que guardarla.

## `tray`

La bandeja: StatusNotifierItem, con sus menús.

```lua
window {
  name = "tray",
  view = function()
    local out = { gap = 4 }
    for i, item in ipairs(tray.items) do
      out[i] = button {
        key = item.id, image { src = apps.icon(item.icon) or item.icon, w = 16, h = 16 },
        on_click = function() tray.activate(item.id, 0, 0) end,
        on_right_click = function() tray.open_menu(item.id) end,
      }
    end
    return row(out)
  end,
}
```

| | |
| --- | --- |
| `items` | `{ id, name, title, tooltip, icon, pixmap, status, menu, only_menu }`. |
| `menus` | Los menús pedidos, por `id` del ícono. |
| `activate(id, x, y)`, `secondary(id, x, y)`, `context_menu(id, x, y)` | Los clics izquierdo, del medio y derecho. |
| `scroll(id, pasos)` | Positivo hacia abajo. |
| `open_menu(id)`, `close_menu(id)` | Pide el menú y lo deja en `tray.menus[id]`, al día hasta que se cierra. |
| `menu_click(id, item)` | Elige, con el `id` del renglón. |
| `open_submenu(id, item)` | Avisa que se abrió uno: hay programas que lo llenan recién ahí. |

En un ícono, `status` es `Active`, `Passive` o `NeedsAttention`; `menu` dice si tiene, y `only_menu`, que el
clic tiene que abrirlo. `icon` es un nombre, una ruta o un `"mem:..."`: ya considera el de atención y la carpeta
propia del programa, y si solo mandó píxeles es igual a `pixmap`.

Un menú es `{ id, label, enabled, visible, separator, toggle, checked, icon, submenu, children }`, con otros
iguales en `children`. `toggle` es `""`, `"checkmark"` o `"radio"`.

Si ya hay otro `StatusNotifierWatcher` se usa su lista, y se ocupa su lugar cuando termine. Un menú dibujado
entero está en [`examples/completa/tray.lua`](../../examples/completa/tray.lua).
