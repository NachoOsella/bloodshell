# Servicios de D-Bus

Siguen las reglas de [los demás servicios](../api.md#servicios): arrancan cuando alguien los lee, se
detienen cuando nadie los usa y nunca consultan cada tanto. Hay una sola
conexión por bus. Si el bus se cae o manda algo mal formado, se cierra esa conexión, los campos vuelven
a su valor vacío y se reintenta a 1, 2, 4… hasta 60 segundos.

Los buses salen de `DBUS_SESSION_BUS_ADDRESS` y `DBUS_SYSTEM_BUS_ADDRESS`. Para probar sin tocar los
propios alcanza con apuntarlas a otro bus. Todos los servicios con evento `"error"` pasan un texto para
mostrar: `power.on("error", function(mensaje) ... end)`.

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

## Pruebas

`tests/dbus.sh` levanta los dos buses y un programa falso por servicio, y prueba en los dos sentidos, con
mensajes cortados y mal formados. `tests/dbus.sh battery power` corre solo esas.
