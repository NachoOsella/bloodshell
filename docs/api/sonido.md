# Sonido

Cómo se usan todos: [servicios](servicios.md).

## `audio`

PipeWire, con los volúmenes de 0 a 1,5 en la escala de `wpctl` y de los controles.

```lua
button {
  text = audio.muted and "Mudo" or "Vol " .. math.floor(audio.volume * 100 + 0.5) .. "%",
  on_click = function() audio.set_muted(not audio.muted) end,
  on_wheel = function(steps) audio.set_volume(audio.volume - steps * 0.05) end,
}
```

| | |
| --- | --- |
| `available` | `false` si PipeWire no está. Se conecta solo cuando aparece. |
| `volume`, `muted` | De la salida predeterminada. |
| `mic_volume`, `mic_muted` | Del micrófono predeterminado. |
| `sink`, `source` | `id` de esos dos nodos, o `nil`. |
| `nodes` | `{ id, kind, name, description, nick, app, volume, muted, virtual }`. `kind` es `sink`, `source`, `stream` (un programa que suena), `capture` (uno que graba) o `video` (pantalla o cámara compartida). |
| `error` | Por qué falló el último pedido. |
| `set_volume(v)`, `set_muted(sí)` | La salida predeterminada. |
| `set_mic_volume(v)`, `set_mic_muted(sí)` | El micrófono predeterminado. |
| `set_node_volume(id, v)`, `set_node_muted(id, sí)` | Cualquier nodo. |
| `set_default(id)` | Lo elige como salida o micrófono. |

Los pedidos los hace `wpctl`, que viene con WirePlumber.

## `media`

Los reproductores que hablan MPRIS.

```lua
window {
  name = "player",
  view = function()
    local p = media.players[1]
    if not p then return text { "Silencio" } end
    return button { text = p.artist .. " - " .. p.title, on_click = function() media.play_pause(p.id) end }
  end,
}
```

| | |
| --- | --- |
| `players` | La lista de reproductores. `playerctld` también aparece, repitiendo a otro. |
| `position(reproductor)` | Los segundos por donde va; en una vista avanza sola mientras suena. |
| `play_pause(id)`, `stop(id)`, `next(id)`, `previous(id)` | |
| `seek(id, segundos)` | Va a ese lugar. |
| `set_shuffle(id, sí)`, `set_loop(id, modo)` | El modo es `None`, `Track` o `Playlist`. |

Cada reproductor tiene:

- `id`, lo que piden los métodos, y `name`, su nombre en el bus;
- `identity` y `desktop_entry`: nombre para mostrar y archivo `.desktop`;
- `title`, `artist` (todos, con comas), `album` y `art`, una dirección para `image`;
- `status` (`Playing`, `Paused` o `Stopped`), `rate`, `shuffle` y `loop`;
- `length` y `position`, en segundos; la segunda es la que tenía en `position_at`;
- `can_play`, `can_next`, `can_previous`, `can_seek`, `can_shuffle` y `can_loop`: qué acepta.
