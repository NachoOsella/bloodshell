# Screen lock

Built-in session locker using Wayland's `ext-session-lock-v1` and PAM: an integrated alternative to `hyprlock` and
`swaylock` that shares your theme, fonts, widgets and services.

```lua
lock_screen {
  view = function(monitor)                       -- one per monitor, full screen
    return stack {
      -- Optional blurred wallpaper: image { src = "/path/to/wallpaper.jpg", w_frac = 1, h_frac = 1, fit = "cover", blur = 20 },
      col {
        w_frac = 1, h_frac = 1, align = "center", justify = "center", gap = 12, bg = "#1d2021",
        text { time.format("%H:%M"), size = 64, weight = 700 },
        input { w = 280, h = 36, grow = 0, pad_x = 12, radius = 8, bg = "#282828", placeholder = lock.prompt },
        lock.caps_lock and text { "Caps Lock is on", color = "#fabd2f" },
        text { lock.checking and "Checking..." or lock.error ~= "" and lock.error or lock.info },
      },
    }
  end,
}

session.on("lock", session_lock)                 -- loginctl lock-session
session.on("sleep", function(starts) if starts then session_lock() end end)
```

Lock from anywhere with `bloodshell lock`, or call `session_lock()` from Lua (for example on a key binding, an idle
timer, `session.on("sleep", ...)` or a button). Even without a `lock_screen` in the config, `bloodshell lock` and
`session_lock()` still work with the engine's built-in lock view.

There is no function to unlock the session: it unlocks only when PAM accepts the password.

## Options of `lock_screen`

| Option | What it is |
| --- | --- |
| `view` | `function(monitor)` returning the full-screen tree for each monitor |
| `pam` | PAM service name to authenticate against (defaults to `"login"`) |
| `pam_dir` | Absolute path to a directory of PAM service files, used with `pam_start_confdir` (defaults to PAM's system directories) |

## PAM configuration

By default the verifier uses PAM's `login` service from the system's PAM directories (`/etc/pam.d`,
`/usr/lib/pam.d` and `/usr/share/pam.d`). `pam` chooses another service by name. To keep a service file outside `/etc`,
give a directory with `pam_dir` and put the service file name in `pam`:

```lua
lock_screen {
  pam_dir = "/path/to/pam.d",
  pam = "custom-lock",
  view = function(monitor) return text { "Locked" } end,
}
```

- `pam` must be 1 to 63 bytes of letters, digits, `.`, `_` or `-` and may not start with `.`; it defaults to
  `"login"`.
- With `pam_dir`, Linux-PAM's `pam_start_confdir` opens `<pam_dir>/<pam>` exactly: it does not add `.conf`, and
  Linux-PAM lowercases service names when looking up the file. A service `custom-lock` reads
  `<pam_dir>/custom-lock`.
- `pam_dir` must be an absolute path to an existing directory, and the service file must be a readable regular file.
  Both must be owned by the session user or root (`st_uid == geteuid() || st_uid == 0`), and neither may be writable
  by group or others (`mode & 022 == 0`). Symlinks are followed and the target is checked.
- A custom `pam_dir` requires `pam_start_confdir` in `libpam.so.0`. Without it, locking with a custom directory
  refuses; `pam` alone still works.
- `session_lock()` / `bloodshell lock` refuses to lock, and sets `lock.error` and the log, if the service name,
  directory, service file, ownership or permissions are wrong. The verifier checks them again before asking PAM.

## `lock`

| Field | What it is |
| --- | --- |
| `active` | Locking was requested: from then until it unlocks |
| `locked` | The compositor confirmed it covered all monitors |
| `checking` | Enter was pressed and it is being checked |
| `prompt` | What PAM asks for, almost always `Password:` |
| `error`, `info` | The last thing reported. Also why locking failed |
| `attempts` | Number of failed password attempts since the session was locked |
| `caps_lock` | Whether Caps Lock is currently active, straight from the keyboard |

Locking takes a moment and can fail. To suspend only after the compositor confirms all monitors are covered:

```lua
watch(function() return lock.locked end, function(now) if now and want_suspend then session.suspend() end end)
```

## Replacing `hyprlock` / `swaylock`

- **Key binding:** bind your shortcut to `bloodshell lock` (e.g. `bind = SUPER, L, exec, bloodshell lock` in Hyprland).
- **Idle & sleep:** in `hypridle` or `swayidle`, set `lock_cmd = bloodshell lock`, or handle it inside your config with
  `idle` and `session.on("sleep", ...)`.
- **Blurred wallpaper:** because a lock surface is drawn over opaque black, compositor `blur = true` does not show the
  desktop behind it. Use `blur = 20` on an `image` widget instead to blur your wallpaper directly.
- **Custom PAM stack:** if you already have `/etc/pam.d/hyprlock` or `/etc/pam.d/swaylock` (for example with
  `pam_fprintd`), pass `pam = "hyprlock"` to `lock_screen`. To use a service file outside `/etc/pam.d`, also pass
  `pam_dir = "/path/to/pam.d"`.
- **Check prerequisites:** `bloodshell doctor` checks `ext-session-lock-v1`, `libpam.so.0`, the PAM `login` service
  and whether `pam_start_confdir` is available for `pam_dir`, without locking the screen.

## Testing without locking

You (or an agent) can validate and render the lock screen without ever locking the real session:

```sh
bloodshell check --json .
bloodshell shot --lock . lock.png
bloodshell shot --lock --type "password" . lock-typed.png
bloodshell shot --lock --eval 'fake("lock", { checking = true })' . lock-checking.png
bloodshell shot --lock --eval 'fake("lock", { error = "Wrong password", attempts = 2, caps_lock = true })' --tree . lock-error.png
```

- `bloodshell check` automatically runs and checks `lock_screen.view` when declared, catching Lua errors, unknown
  properties, missing theme colors and bad service fields.
- `bloodshell shot --lock` opens the lock screen full-screen over opaque black, with masked password dots via `--type`
  and full `--tree` / `--json` inspection.
- Any `--click` or `--ipc` step that calls `session_lock()` also opens the simulated lock screen in `bloodshell shot`,
  so you can verify the whole lock trigger without touching Wayland.

## The field

Inside `lock_screen`, any `input` shows the password as dots, one per letter. It does not call `on_change` or
`on_submit`, it cannot be copied or pasted, and the config never receives the text. It does not need focus: while
locked, all keys go there, on any monitor, even if the view has no field. Enter checks it, and Escape and `Ctrl+U`
clear it all.

- A monitor that connects while the session is locked gets its view. Until it is drawn, the compositor covers it.
- If the view fails, or `lock_screen` disappears when reloading, a black screen with the field is shown.
- The view is drawn over black: a transparent background does not show what is behind it.
- The view's buttons work without a password. Anyone can press whatever you put there.

## How it checks

A separate process (`bloodshell verify-password`) uses PAM's `login` service (or the `pam` service configured in
`lock_screen`) with the session's user, and unlocks only if it exits with code 0. With `pam_dir`, it calls
`pam_start_confdir` with that directory instead of `pam_start`. Nothing in `/etc` is created or touched. The service's
rules apply: if it counts failed attempts (`pam_faillock`), mistakes here count too. An account without a password
unlocks by itself.

The password goes through a pipe and is cleared as soon as it is sent. It is not in `stats`, `inspect`, logs,
arguments or variables, and it does not reach Lua.

`session_lock()` / `bloodshell lock` does not lock, and it says so in `lock.error` and in the log, if the compositor
lacks `ext-session-lock-v1` or fractional scaling, if `libpam.so.0` or the PAM service is missing, if `pam_dir` is not
an absolute directory or its service file is missing, unreadable, not a regular file, writable by group or others, or
owned by another user, if `pam_start_confdir` is missing for a custom directory, or if another program is already
locking.

## If bloodshell crashes

**The session stays locked.** The protocol requires it, on purpose: a program that crashes must not become a way
in. bloodshell [opens again by itself](../getting-started.md#if-it-crashes) and locks again, with an empty password
field: where the compositor accepts that, type it as usual. If it crashed twice in 10 seconds, or if the compositor
rejects the new one, log in with your user on another TTY and:

- **Sway** accepts another locker in place of the one that died. Using the number from
  `ls $XDG_RUNTIME_DIR/wayland-*`: `WAYLAND_DISPLAY=wayland-1 swaylock`, and unlock there. bloodshell also works: if
  it did not start again, `WAYLAND_DISPLAY=wayland-1 bloodshell run &`, and then
  `WAYLAND_DISPLAY=wayland-1 bloodshell lock`.
- **Hyprland** rejects it unless `misc:allow_session_lock_restore` is on. It can be turned on from the TTY:
  `hyprctl --instance 0 'keyword misc:allow_session_lock_restore 1'`, and then
  `hyprctl --instance 0 'dispatch exec "bloodshell lock"'` (or `hyprlock`).
- If none of that works, `loginctl terminate-session ID` ends the session, and anything unsaved is lost.

## Limits

- It protects against someone sitting at the machine, not against a program already running as your user: that one
  can read the process's keyboard input or replace bloodshell.
- With a fingerprint reader, PAM may not ask for the password until the reader's timeout expires. Anything you type
  in the meantime is sent when it asks.
- `pam_dir` and its service file are checked before locking and again in the verifier. Symlinks are followed, so the
  target's ownership and permissions are what count. A program already running as your user can still replace them
  between that check and PAM reading them, as it could replace the config itself.

## Tests

`tests/lock/run.sh` runs in a headless Sway with the real PAM and a fake policy mounted over `/etc/pam.d` in its own
namespace (`unshare`): the system does not notice, and the binary has no option or variable that enables a fake
checker.
