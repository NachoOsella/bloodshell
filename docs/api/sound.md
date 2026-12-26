# Sound

How to use all of them: [services](services.md).

## `audio`

PipeWire, with volumes from 0 to 1.5 on the scale of `wpctl` and of the controls.

```lua
button {
  text = audio.muted and "Muted" or "Vol " .. math.floor(audio.volume * 100 + 0.5) .. "%",
  on_click = function() audio.set_muted(not audio.muted) end,
  on_wheel = function(steps) audio.set_volume(audio.volume - steps * 0.05) end,
}
```

| | |
| --- | --- |
| `available` | `false` if PipeWire is not running. It connects by itself when it appears. |
| `volume`, `muted` | Of the default output. |
| `mic_volume`, `mic_muted` | Of the default microphone. |
| `sink`, `source` | The `id` of those two nodes, or `nil`. |
| `nodes` | `{ id, kind, name, description, nick, app, volume, muted, virtual }`. `kind` is `sink`, `source`, `stream` (a program that is playing sound), `capture` (one that records) or `video` (a shared screen or camera). |
| `error` | Why the last request failed. |
| `set_volume(v)`, `set_muted(on)` | The default output. |
| `set_mic_volume(v)`, `set_mic_muted(on)` | The default microphone. |
| `set_node_volume(id, v)`, `set_node_muted(id, on)` | Any node. |
| `set_default(id)` | Sets it as the default output or microphone. |

Requests are made by `wpctl`, which comes with WirePlumber.

## `media`

Players that speak MPRIS.

```lua
window {
  name = "player",
  view = function()
    local p = media.players[1]
    if not p then return text { "Nothing playing" } end
    return button { text = p.artist .. " - " .. p.title, on_click = function() media.play_pause(p.id) end }
  end,
}
```

| | |
| --- | --- |
| `players` | The list of players. `playerctld` also appears, repeating another one. |
| `position(player)` | The seconds it is at; in a view it moves on by itself while playing. |
| `play_pause(id)`, `stop(id)`, `next(id)`, `previous(id)` | |
| `seek(id, seconds)` | Jumps to that position. |
| `set_shuffle(id, on)`, `set_loop(id, mode)` | The mode is `None`, `Track` or `Playlist`. |

Each player has:

- `id`, what the methods take, and `name`, its name on the bus;
- `identity` and `desktop_entry`: display name and `.desktop` file;
- `title`, `artist` (all of them, comma-separated), `album` and `art`, an address for `image`;
- `status` (`Playing`, `Paused` or `Stopped`), `rate`, `shuffle` and `loop`;
- `length` and `position`, in seconds; the second is the one it had at `position_at`;
- `can_play`, `can_next`, `can_previous`, `can_seek`, `can_shuffle` and `can_loop`: what it accepts.
