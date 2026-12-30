# Login screen

With [greetd](https://sr.ht/~kennylevinsen/greetd/), bloodshell can be the screen that asks for the user and the
password before the session. greetd is the one that checks them; the config only draws and carries the answers.

```lua
overlay {
  name = "login", keyboard = "exclusive",
  view = function()
    return col { align = "center", justify = "center", gap = 12, bg = "#1d2021",
      text { time.format("%H:%M"), size = 64 },
      input {
        key = greetd.stage .. greetd.prompt, w = 280, h = 36, grow = 0, bg = "#282828", focus = true,
        placeholder = greetd.stage == "asking" and greetd.prompt or "User", password = greetd.secret,
        on_submit = function(value)
          if greetd.stage == "asking" then greetd.respond(value) else greetd.login(value) end
        end,
      },
      text { greetd.busy and "Checking..." or greetd.error ~= "" and greetd.error or greetd.info, color = "#ea6962" },
    }
  end,
}
watch(function() return greetd.stage end, function(stage)
  if stage == "ready" then greetd.launch { "start-hyprland" } end
end)
```

It has been tested with greetd's own `fakegreet`, and not yet on a real login.

## `greetd`

| Field | What it is |
| --- | --- |
| `available` | greetd started this: `$GREETD_SOCK` exists |
| `stage` | `idle`, `asking` if it waits for an answer, `ready` if it was accepted, and `started` |
| `prompt` | What it asks for, almost always `Password:`. It can ask for several things, one after another |
| `secret` | The answer must not be shown |
| `busy` | It was asked something and has not answered |
| `user` | The one that is logging in |
| `info`, `error` | The last thing reported |

| Function | What it does |
| --- | --- |
| `login(user)` | Begins. If there was another one halfway, it cancels it. |
| `respond(text)` | Answers what it asks for. |
| `cancel()` | Goes back to the beginning. |
| `launch(cmd, vars)` | Starts the session, once it is `ready`: `cmd` is a list, or a text for `sh`, and `vars` the variables, `{ NAME = "value" }`. bloodshell closes, because greetd starts the session when the login screen ends. |

After a mistake it goes back to `idle`, with the reason in `error`.

greetd joins `cmd` with spaces and gives it to a shell. `launch` quotes each argument, so they arrive whole: do not quote
them again, and use a text, not a list, for what needs a shell.

## Setting it up

It needs a compositor of its own, which has to close when bloodshell does. For example, with Sway, in
`/etc/greetd/config.toml`:

```toml
[default_session]
command = "sway --config /etc/greetd/sway"
user = "greeter"
```

And in `/etc/greetd/sway`:

```
exec "systemd-cat -t bloodshell-greeter bloodshell run /etc/greetd/bloodshell; swaymsg exit"
```

In Hyprland with its config in Lua, what closes it is `hyprctl dispatch 'hl.dsp.exit()'`: `hyprctl dispatch exit` is
an error there. If the compositor does not close, greetd waits 5 seconds and ends it.

## If the login screen comes back

The session started and ended at once. With `systemd-cat`, `journalctl -b -t bloodshell-greeter` has the command that was
sent to greetd, and what greetd refused. It never has the answers. For what the session itself says, start it with
`systemd-cat` too, and look with `journalctl -b -t login-session`:

```lua
local function start()
  greetd.launch({ "systemd-cat", "-t", "login-session", "uwsm", "start", "hyprland.desktop" }, { XDG_SESSION_TYPE = "wayland" })
end
```

Unlike with the [screen lock](lock.md), here the password does go through Lua, so use only a config you trust. Keep a
terminal open on another TTY the first time.
