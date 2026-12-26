# Permissions

## `polkit`

bloodshell is the session's agent while someone reads `polkit` or calls `polkit.keep()`: when a program needs
permissions, the request arrives here. There can be only one per session; if there is already another one (for
example `hyprpolkitagent`), `available` is false and the `"error"(text)` event arrives. The other one has to be
closed before starting bloodshell.

`polkit.request` is `nil` when there is nothing to answer. If several arrive, each waits its turn.

| | |
| --- | --- |
| `available` | This is the session's agent. |
| `request` | The current request, or `nil`. |
| `respond(text)`, `cancel()` | Answers it, or rejects it. |
| `on("error", f)` | Why it could not be the agent. |

What `request` contains:

- `id` and `action`: a number different for each request, and the polkit action name.
- `message` and `icon`: what it is needed for, in the session's language, and an icon that can be `""`.
- `user`: who is authenticating. The person themselves if that is enough, otherwise the first administrator.
- `prompt` and `echo`: what to type and whether it can be shown. `prompt` is `""` while it is being checked.
- `error` and `info`: the last thing PAM reported. With a wrong password it asks again.

```lua
polkit.keep()
overlay {
  name = "polkit", width = 380, keyboard = "exclusive",
  visible = function() return polkit.request ~= nil end,
  view = function()
    local r = polkit.request
    if not r then return col {} end
    return col { pad = 16, gap = 8, bg = "#282828",
      text { r.message, lines = 4 }, text { r.error, color = "#ea6962" },
      input { key = "password" .. r.id, focus = true, password = not r.echo, placeholder = r.prompt, on_submit = polkit.respond },
      button { text = "Cancel", on_click = function() polkit.cancel() end },
    }
  end,
}
```

The password goes through a pipe to `polkit-agent-helper-1`, the polkit program that checks it with PAM, or to the
socket `/run/polkit/agent-helper.socket` that replaces it since polkit 127. It does not appear in `stats`,
`inspect`, logs or arguments, it cannot be copied from the field, and an `input` with `password` and no `text` is
cleared when submitted. The engine overwrites with zeros the copy it writes; the ones in the Lua machine are freed
but not overwritten, so it is best to pass the password straight to `respond` and not keep it in a `state`.
