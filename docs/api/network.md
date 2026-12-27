# Network

How to use all of them: [services](services.md).

## `network`

Wi-Fi through iwd or NetworkManager, and the rest through the kernel. If NetworkManager is running and manages the
card, it is the one that is asked; the config is the same.

```lua
row {
  gap = 8,
  text { network.wifi_connected and network.ssid or network.wired_connected and "Cable" or "No network" },
  button { text = "Scan networks", on_click = function() network.scan() end },
}
```

| | |
| --- | --- |
| `available`, `enabled` | Whether there is a Wi-Fi card, and whether it is on. |
| `wifi_connected`, `wired_connected`, `ssid`, `strength` | Strength goes from 0 to 1 (-100 to -50 dBm). |
| `state` | `connected`, `connecting`, `disconnecting`, `disconnected`, and with iwd also `roaming`. |
| `connectivity` | What NetworkManager found on the other side: `full`, `portal` if there is a page to accept first, `limited` or `none`. Without it, `unknown`. |
| `interface`, `address` | Interface in use (wired first) and its IPv4. |
| `speed` | What the cable goes at, in megabits per second. 0 without a cable, or if the card does not say. |
| `networks` | `{ path, name, type, known, connected, strength }`, from strongest to weakest signal. `type` is `psk`, `open`, `8021x` or `wep`. |
| `busy`, `scanning` | A request is in progress; it is scanning. |
| `down`, `up`, `down_history`, `up_history`, `gateway` | Bits per second of the interface traffic leaves through, the last 30 readings, and the gateway. |
| `set_enabled(on)`, `scan()`, `disconnect()` | |
| `connect(path, password)`, `forget(path)` | With a network's `path`. |
| `on("error", f)` | |

Only one request runs at a time: another one meanwhile gives `"error"`. The password is handed only to iwd or
NetworkManager, only for that network, and it is forgotten when it finishes. `8021x` networks have to be added
there first.

Traffic is measured every 2 seconds, only while it is shown. To keep it on, use `network.keep("traffic")`;
`network.keep()` does not include it.

## `bluetooth`

Through BlueZ.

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
| `available`, `enabled`, `discovering` | There is an adapter, it is on, and it is scanning. |
| `name`, `discoverable`, `pairable` | What the others call this computer, whether they can see it, and whether they can ask to pair. |
| `adapters`, `use(id)` | If there are several: `{ id, name, address, enabled, used }`. Everything else here is about the one in use, which is the first one until `use` chooses another. |
| `devices` | `{ id, name, address, icon, paired, connected, trusted, blocked, pairing, busy, battery }`. `name` is `""` if the device did not say what it is called, and `battery` is missing if it does not report it. |
| `set_enabled(on)`, `scan(on)`, `set_discoverable(on)`, `set_pairable(on)` | |
| `connect(id)`, `disconnect(id)`, `pair(id)`, `cancel_pair(id)`, `forget(id)` | |
| `set_trusted(id, on)`, `set_blocked(id, on)` | A trusted one connects by itself; a blocked one cannot. |
| `rename(id, name)` | What it is called here. With `""`, it goes back to its own name. |
| `on("error", f)` | `f(message, id)`. |

There is no agent for typing a PIN: only devices that do not ask for one get paired, or those handled by another
agent that is already running.
