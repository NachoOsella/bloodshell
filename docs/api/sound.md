# Sound

How to use all of them: [services](services.md).

## `audio`

PipeWire, with volumes from 0 to 1.5 on the scale of the controls, where the middle sounds like half.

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
| `nodes` | `{ id, kind, name, description, nick, app, title, icon, volume, muted, virtual, channels, links }`. `kind` is `sink`, `source`, `stream` (a program that is playing sound), `capture` (one that records) or `video` (a shared screen or camera). `title` is what it plays, if it says so; `channels` the volume of each one, left first; and `links` the `id`s of what it is connected to: the output of a program, or the programs that listen to the microphone. |
| `error` | Why the last request failed. |
| `set_volume(v)`, `set_muted(on)` | The default output. |
| `set_mic_volume(v)`, `set_mic_muted(on)` | The default microphone. |
| `set_node_volume(id, v)`, `set_node_muted(id, on)` | Any node. |
| `set_channels(id, { left, right })` | One volume per channel, for the balance. |
| `set_default(id)` | Sets it as the default output or microphone. |
| `listen(id, f)` | How loud it sounds: `f({ left, right })`, from 0 to 1, about 30 times per second. `f(nil)` if the node is gone. Returns something with `stop()`. |

What a config asks for shows at once, before PipeWire confirms it, so a control that is dragged does not jump back.
Changing the volume keeps the balance. Listening opens a second
connection with a thread for the sound, and keeps the card awake: stop it when it is not on screen.

```lua
local level = state { value = 0 }
local ear
watch(function() return audio.source end, function(id)
  if ear then ear.stop() end
  ear = id and audio.listen(id, function(peaks) level.value = peaks and peaks[1] or 0 end)
end)
window {
  name = "meter", anchor = { "bottom" }, width = 200, height = 6,
  view = function() return row { w = 200 * level.value, h = 6, bg = "#a9b665" } end,
}
```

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
| `set_volume(id, v)`, `set_rate(id, speed)` | Its own volume, from 0 to 1, and its speed, where 1 is normal. |
| `raise(id)`, `set_fullscreen(id, on)`, `quit(id)` | Shows its window, puts it in full screen, closes it. |
| `open(id, address)` | Plays that file or page. |
| `metadata(id, f)` | `f(table)` with everything it says about the track, under its MPRIS names, such as `xesam:genre`. |

Each player has:

- `id`, what the methods take, and `name`, its name on the bus;
- `identity` and `desktop_entry`: display name and `.desktop` file;
- `title`, `artist` (all of them, comma-separated), `album`, `url` and `art`, an address for `image`;
- `status` (`Playing`, `Paused` or `Stopped`), `volume`, `shuffle`, `loop` and `fullscreen`;
- `rate`, and the `min_rate` and `max_rate` it accepts;
- `length` and `position`, in seconds; the second is the one it had at `position_at`;
- `can_play`, `can_next`, `can_previous`, `can_seek`, `can_shuffle`, `can_loop`, `can_volume`, `can_raise`, `can_fullscreen`
  and `can_quit`: what it accepts.
