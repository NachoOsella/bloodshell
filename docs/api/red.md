# Red

Cómo se usan todos: [servicios](servicios.md).

## `network`

El Wi-Fi por iwd y el resto por el kernel.

```lua
row {
  gap = 8,
  text { network.wifi_connected and network.ssid or network.wired_connected and "Cable" or "Sin red" },
  button { text = "Buscar redes", on_click = function() network.scan() end },
}
```

| | |
| --- | --- |
| `available`, `enabled` | Hay placa Wi-Fi, y está prendida. |
| `wifi_connected`, `wired_connected`, `ssid`, `strength` | La fuerza va de 0 a 1 (-100 a -50 dBm). |
| `state` | El estado de iwd: `connected`, `connecting`, `roaming`, `disconnected`... |
| `interface`, `address` | Interfaz en uso (el cable primero) y su IPv4. |
| `networks` | `{ path, name, type, known, connected, strength }`, de más a menos señal. `type` es `psk`, `open` u `8021x`. |
| `busy`, `scanning` | Hay un pedido en curso; está buscando. |
| `down`, `up`, `down_history`, `up_history`, `gateway` | Bits por segundo de la interfaz por la que se sale, las últimas 30 medidas y la puerta de enlace. |
| `set_enabled(sí)`, `scan()`, `disconnect()` | |
| `connect(path, contraseña)`, `forget(path)` | Con el `path` de una red. |
| `on("error", f)` | |

Va un pedido por vez: otro mientras tanto da `"error"`. La contraseña se le entrega solo a iwd, solo para
esa red, y se olvida al terminar. Las redes `8021x` hay que darlas de alta en iwd.

El tráfico se mide cada 2 segundos, solo mientras se muestra. Para dejarlo prendido, `network.keep("traffic")`;
`network.keep()` no lo incluye.

## `bluetooth`

Por BlueZ.

```lua
window {
  name = "bluetooth",
  view = function()
    local out = { gap = 4, switch { on = bluetooth.enabled, on_toggle = bluetooth.set_enabled } }
    for _, d in ipairs(bluetooth.devices) do
      if d.paired then out[#out + 1] = button { key = d.id, text = d.name, on_click = function() bluetooth.connect(d.id) end } end
    end
    return col(out)
  end,
}
```

| | |
| --- | --- |
| `available`, `enabled`, `discovering` | Hay adaptador, está prendido y está buscando. |
| `devices` | `{ id, name, address, icon, paired, connected, trusted, pairing, busy, battery }`. `name` es `""` si el aparato no dijo cómo se llama, y `battery` falta si no la informa. |
| `set_enabled(sí)`, `scan(sí)` | |
| `connect(id)`, `disconnect(id)`, `pair(id)`, `forget(id)` | |
| `on("error", f)` | `f(mensaje, id)`. |

No hay agente para escribir un PIN: se vinculan los aparatos que no lo piden, o los que resuelva otro agente
que ya esté corriendo.
