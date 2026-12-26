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
