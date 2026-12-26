# Servicios

Lo que pasa en la computadora, como tablas que se leen. Los servicios no se prenden a mano:

- Leer un campo en una vista o en un `watch` arranca el servicio y suscribe la vista. Cuando nadie lo lee, se
  detiene. Leerlo en otro lado, como un `on_click`, da el último valor y no arranca nada.
- `keep()` lo deja siempre prendido. Tener un `on` también.
- Los pedidos no devuelven nada: el resultado se ve cuando cambia el campo.
- `on("error", f)` avisa de un pedido que falló, con un texto para mostrar. Cada página dice qué
  servicios lo tienen.
- Los campos son de solo lectura.

```lua
network.on("error", function(message) print(message) end)
battery.keep()
watch(function() return battery.percent < 10 and not battery.charging end, function(low)
  if low then exec({ "notify-send", "Queda poca batería" }) end
end)
```

| Página | Servicios |
| --- | --- |
| [Sistema](system.md) | `system`, `brightness`, `battery`, `power` |
| [Sonido](sound.md) | `audio`, `media` |
| [Red](network.md) | `network`, `bluetooth` |
| [Programas](programs.md) | `apps`, `clipboard`, `notifications`, `tray` |
| [Compositor](compositor.md) | `wm`, `windows`, `hypr` |
| [Permisos](permissions.md) | `polkit` |

## Los que van por D-Bus

`battery`, `power`, `media`, `network`, `bluetooth`, `notifications` y `tray` se enteran de los cambios por
avisos, sin consultar cada tanto. Hay una sola conexión por bus. Si el bus se cae o manda algo mal formado,
se cierra, los campos vuelven a su valor vacío y se reintenta a 1, 2, 4… hasta 60 segundos.

Los buses salen de `DBUS_SESSION_BUS_ADDRESS` y `DBUS_SYSTEM_BUS_ADDRESS`: para probar sin tocar los propios
alcanza con apuntarlas a otro. `tests/dbus/run.sh` hace eso, con un programa falso por servicio. La de `polkit` tapa su ayudante
adentro de un espacio de montaje propio: el sistema no se entera.
