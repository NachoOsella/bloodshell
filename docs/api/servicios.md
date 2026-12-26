# Servicios

Leer un campo en una vista o en un `watch` arranca el servicio; cuando nadie lo lee se detiene.
`servicio.keep()` lo deja siempre prendido. Los pedidos no devuelven nada: el resultado se ve
cuando cambia el campo.

## `system`

Cada fila se mide por separado, solo mientras alguien la lee. `system.keep("cpu")` mantiene una
prendida, por ejemplo para que el gráfico tenga historia al abrir el menú. Tamaños en bytes.

| Parte | Campos | Cada |
| --- | --- | --- |
| `cpu` | `cpu` (0 a 100), `cores` (lista), `cpu_history` (últimas 60) | 2 s |
| `load` | `load`: `{ 1 min, 5 min, 15 min }` | 2 s |
| `memory` | `memory`: `used`, `total`, `ratio`, `swap_used`, `swap_total` | 10 s, o 2 s si además se lee `load` |
| `uptime` | `uptime`, en segundos | 1 min |
| `kernel` | `kernel` | una vez |
| `sensors` | `sensors`: `cpu`, `nvme`, `board`, `wifi` en °C y `mhz`. Falta el que la máquina no tenga | 2 s |
| `disk` | `disk`: `used`, `total` de `/` | 4 s |
| `processes` | `processes`: `{ pid, name, cpu, memory }`, con `cpu` en % de toda la máquina, ordenados por `cpu` | 4 s |

`processes` trae los 30 que más memoria usan y, de los demás, los 30 que más CPU.
`system.top_memory(function(lista) end)` suma el PSS de los procesos por programa y entrega los diez
mayores como `{ name, memory }`.

## `brightness`

`available`, `percent` (0 a 100) y `error`, con el motivo si el último pedido no se pudo cumplir.
`brightness.set(50)` acepta de 1 a 100: escribe directo si hay permiso y si no usa `brightnessctl`.

## `audio`

PipeWire, con los volúmenes de 0 a 1,5 en la escala de `wpctl` y de los controles.

| Campo | |
| --- | --- |
| `available` | `false` si PipeWire no está. Se conecta solo cuando aparece. |
| `volume`, `muted` | De la salida predeterminada. |
| `mic_volume`, `mic_muted` | Del micrófono predeterminado. |
| `sink`, `source` | `id` de esos dos nodos, o `nil`. |
| `nodes` | `{ id, kind, name, description, nick, app, volume, muted, virtual }`. `kind` es `sink`, `source`, `stream` (un programa que suena), `capture` (uno que graba) o `video` (pantalla o cámara compartida). |
| `error` | Por qué falló el último pedido. |

Pedidos: `set_volume(v)`, `set_muted(b)`, `set_mic_volume(v)`, `set_mic_muted(b)`,
`set_node_volume(id, v)`, `set_node_muted(id, b)` y `set_default(id)`. Los hace `wpctl`, que viene con
WirePlumber.

## `apps`

Los programas instalados, por sus archivos `.desktop`. Se actualiza solo cuando se instala o se borra
uno.

| | |
| --- | --- |
| `list` | `{ id, name, generic, comment, icon, exec, terminal, keywords, class }`, por orden alfabético y en el idioma del sistema. `class` es la clase de sus ventanas, si la declara. |
| `launch(id)` | Lo abre. Los de terminal usan `$TERMINAL` o la primera que encuentre. Si no puede, avisa con `apps.on("error", f(id))`. |
| `icon(nombre)` | La ruta del ícono, o `nil`. Responde en el acto. Una ruta completa también vale. |
| `find(nombre)` | El programa de una ventana o una notificación: compara id, clase, nombre y orden. `nil` si no hay. |

El tema de íconos sale de `qt6ct`, `qt5ct`, `gtk-3.0` o `gtk-4.0`, el primero que nombre uno instalado,
y si no, Adwaita. Cambiarlo se nota al recargar la config. Buscar un ícono que falta cuesta hasta
2 ms con Papirus; las respuestas se guardan, hasta 512.

## `clipboard`

| | |
| --- | --- |
| `text` | El texto copiado, hasta 1 MB. Vacío si es una imagen. |
| `copy(texto)` | Copia. Sigue disponible aunque se cierre el menú que lo pidió, mientras corra bloodshell. |
| `read(f)` | Llama una vez a `f(texto)`, sin quedarse mirando los cambios. |

## `windows`

Las ventanas de los demás programas, en cualquier compositor con `wlr-foreign-toplevel-management`
(Hyprland, Sway, niri y otros).

| | |
| --- | --- |
| `available` | `false` si el compositor no lo ofrece. |
| `list` | `{ id, title, app, active, monitors }`, en el orden en que se abrieron. `app` es la clase, y `monitors` una lista de nombres. |
| `focus(id)`, `close(id)` | Le da el foco, o le pide que se cierre. |
