# Servicios de D-Bus

Siguen las reglas de [los demás servicios](../api.md#servicios): arrancan cuando alguien los lee, se
detienen cuando nadie los usa y nunca consultan cada tanto (salvo el tráfico, que se mide). Hay una sola
conexión por bus. Si el bus se cae o manda algo mal formado, se cierra esa conexión, los campos vuelven
a su valor vacío y se reintenta a 1, 2, 4… hasta 60 segundos.

Los buses salen de `DBUS_SESSION_BUS_ADDRESS` y `DBUS_SYSTEM_BUS_ADDRESS`. Para probar sin tocar los
propios alcanza con apuntarlas a otro bus. Todos los servicios con evento `"error"` pasan un texto para
mostrar: `network.on("error", function(mensaje) ... end)`.

## battery (UPower)

| Campo | Qué es |
| --- | --- |
| `available`, `percent` | Hay batería, y su carga de 0 a 100 |
| `state` | `unknown`, `charging`, `discharging`, `empty`, `full`, `pending-charge` o `pending-discharge` |
| `charging`, `full`, `plugged`, `on_battery` | Verdadero o falso |
| `to_full`, `to_empty` | Segundos; 0 si no se sabe |
| `rate`, `energy`, `capacity` | W, Wh y Wh con la carga completa |
| `health` | De 0 a 100 respecto de la capacidad de fábrica; -1 si no se sabe |
| `devices` | Periféricos con batería: `name`, `percent`, `kind` (`mouse`, `headset`...) |

## power (power-profiles-daemon)

Campos `available`, `profile` y `profiles` (lista de nombres). `power.set_profile(nombre)`. Evento
`"error"`. Usa el nombre nuevo del servicio y, si no está, `net.hadess.PowerProfiles`.

## network (iwd y el kernel)

| Campo | Qué es |
| --- | --- |
| `available`, `enabled` | Hay placa Wi-Fi, y está prendida |
| `wifi_connected`, `wired_connected`, `ssid`, `strength` | La fuerza va de 0 a 1 (-100 a -50 dBm) |
| `state` | El estado de iwd: `connected`, `connecting`, `roaming`, `disconnected`... |
| `interface`, `address` | Interfaz en uso (el cable primero) y su IPv4 |
| `networks` | `path`, `name`, `type` (`psk`, `open`, `8021x`), `known`, `connected`, `strength`; de más a menos señal |
| `busy`, `scanning` | Hay un pedido en curso; está buscando |
| `down`, `up`, `down_history`, `up_history`, `gateway` | Bits por segundo de la interfaz por la que se sale, y las últimas 30 muestras |

`set_enabled(b)`, `scan()`, `connect(path, contraseña)`, `disconnect()`, `forget(path)`. Va un pedido por
vez: otro mientras tanto da `"error"`. La contraseña se le entrega solo a iwd, solo para esa red, y se
olvida al terminar el pedido. Las redes `8021x` hay que darlas de alta en iwd.

El tráfico se lee cada 2 segundos y solo mientras se muestra. Para dejarlo siempre prendido,
`network.keep("traffic")`; `network.keep()` no lo incluye.

## bluetooth (BlueZ)

Campos `available`, `enabled`, `discovering` y `devices`: `id`, `name`, `address`, `icon`, `paired`,
`connected`, `trusted`, `pairing`, `busy` y `battery` (`nil` si no la informa). `name` es `""` si el
aparato no dijo cómo se llama.

`set_enabled(b)`, `scan(b)`, y con el `id`: `connect`, `disconnect`, `pair`, `forget`. El evento
`"error"` pasa también el `id`. No hay agente para escribir un PIN: se vinculan los aparatos que no lo
piden, o los que resuelva otro agente que ya esté corriendo.

## media (MPRIS)

`media.players` es una lista. Cada uno tiene:

| Campo | Qué es |
| --- | --- |
| `id`, `name` | Lo que piden los métodos, y el nombre completo en el bus |
| `identity`, `desktop_entry` | Nombre para mostrar y archivo `.desktop` |
| `title`, `artist`, `album`, `art` | `artist` junta a todos con comas; `art` es una dirección |
| `status`, `rate`, `shuffle`, `loop` | `Playing`, `Paused` o `Stopped`; `None`, `Track` o `Playlist` |
| `length`, `position`, `position_at` | Segundos; `position` es la que tenía en `position_at` |
| `can_play`, `can_next`, `can_previous`, `can_seek`, `can_shuffle`, `can_loop` | Qué acepta |

`play_pause(id)`, `stop(id)`, `next(id)`, `previous(id)`, `seek(id, segundos)`, `set_shuffle(id, b)`,
`set_loop(id, modo)`. `media.position(player)` da la posición de ahora; en una vista avanza cada segundo
mientras suena. `playerctld` también aparece en la lista, repitiendo a otro.

## notifications

bloodshell es el servidor de `org.freedesktop.Notifications` mientras alguien use el servicio: conviene
`notifications.keep()`. Si otro programa ya lo es, `available` queda en falso, no se le saca el nombre y
se ocupa su lugar cuando termine.

`notifications.list` va de la más nueva a la más vieja (300 como mucho):

| Campo | Qué es |
| --- | --- |
| `id`, `app`, `desktop_entry`, `summary`, `category` | |
| `body` | Con el marcado de la especificación (`<b>`, `<i>`, `<a>`, `<img>`), sin tocar |
| `icon`, `image` | Nombre o ruta para `image { src = ... }`; `image` puede ser `"mem:..."` si llegaron los píxeles |
| `urgency` | 0 baja, 1 normal, 2 crítica |
| `actions` | Lista de `{ id, label }`; `"default"` es el clic en el aviso |
| `timeout` | Lo que pidió el programa en ms: -1 lo decide la config, 0 no vence |
| `time` | Cuándo llegó, en segundos desde 1970 |
| `resident`, `transient` | No se cierra al usar una acción; no hay que guardarla |

`dismiss(id)` la cierra porque la persona quiso, `expire(id)` porque venció, `invoke(id, acción)` avisa al
programa y la cierra si no es `resident`. El motor no la vence solo: eso es de la config. Eventos
`"added"(aviso)`, `"updated"(aviso)` cuando un programa la reemplaza, y `"closed"(id)`.

## tray (StatusNotifierItem y dbusmenu)

`tray.items`: `id`, `name`, `title`, `tooltip`, `icon`, `pixmap`, `status` (`Active`, `Passive`,
`NeedsAttention`), `menu` (tiene) y `only_menu` (el clic tiene que abrir el menú). `icon` ya considera el
de atención y la carpeta propia del programa; si solo mandó píxeles, es igual a `pixmap`.

`activate(id, x, y)`, `secondary(id, x, y)`, `context_menu(id, x, y)`, `scroll(id, pasos)`, con pasos
positivos hacia abajo.

`open_menu(id)` pide el menú y lo deja en `tray.menus[id]`, al día hasta `close_menu(id)`. Es un árbol de
`{ id, label, enabled, visible, separator, toggle, checked, icon, submenu, children }`, con `toggle`
`""`, `"checkmark"` o `"radio"`. `menu_click(id, item)` elige. `open_submenu(id, item)` avisa que se abrió
uno: hay programas que lo llenan recién ahí.

Si ya hay otro `StatusNotifierWatcher` se usa su lista, y se ocupa su lugar cuando termine.

## polkit

bloodshell es el agente de la sesión mientras alguien lea `polkit` o llame a `polkit.keep()`: cuando un
programa necesita permisos, el pedido llega acá. Puede haber uno solo por sesión; si ya hay otro (por
ejemplo `hyprpolkitagent`), `available` queda en falso y llega el evento `"error"(texto)`. Hay que cerrar
el otro antes de arrancar bloodshell.

`polkit.request` es `nil` cuando no hay nada que contestar. Si llegan varios, espera cada uno su turno.

| Campo | Qué es |
| --- | --- |
| `id`, `action` | Un número distinto por pedido, y el nombre de la acción de polkit |
| `message`, `icon` | Para qué hace falta, en el idioma de la sesión, y un ícono que puede ser `""` |
| `user` | Quién se identifica: la persona si alcanza con ella, si no el primer administrador |
| `prompt`, `echo` | Qué escribir y si se puede mostrar. `prompt` es `""` mientras se comprueba |
| `error`, `info` | Lo último que avisó PAM. Con una contraseña equivocada vuelve a preguntar |

`respond(texto)` contesta y `cancel()` rechaza el pedido.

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

## Pruebas

`tests/dbus/run.sh` levanta los dos buses y un programa falso por servicio, y prueba en los dos sentidos, con
mensajes cortados y mal formados. `tests/dbus/run.sh media tray` corre solo esas. La de `polkit` pone un
ayudante falso en `/run` y tapa el verdadero, todo adentro de un espacio de montaje propio (`unshare`):
el sistema no se entera.
