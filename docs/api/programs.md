# Programs

What other programs install, copy, notify and leave in the tray. How to use all of them: [services](services.md).

## `apps`

Installed programs, from their `.desktop` files. It updates by itself when one is installed or removed.

```lua
window {
  name = "dock",
  view = function()
    local app = apps.find("foot")
    return app and button { on_click = function() apps.launch(app.id) end, image { src = apps.icon(app.icon), w = 24, h = 24 } }
  end,
}
```

| | |
| --- | --- |
| `list` | `{ id, name, generic, comment, icon, exec, terminal, keywords, class, categories, actions }`, in alphabetical order and in the system language. `class` is the class of its windows, if it declares one. |
| `launch(id, action)` | Opens it, or one of its `actions`, which are `{ id, name, icon }`: a private window, a new note. Terminal programs use `$TERMINAL` or the first one it finds. After a click or a key, the program gets a permission to take the focus (`XDG_ACTIVATION_TOKEN`). |
| `icon(name)` | The icon path, or `nil`. It answers right away. A full path works too. |
| `find(name)` | The program of a window or a notification: compares id, class, name and command. `nil` if there is none. |
| `on("error", f)` | `f(id)`: that one could not be opened. |

The icon theme comes from `qt6ct`, `qt5ct`, `gtk-3.0` or `gtk-4.0`: the first one that names an installed theme,
and otherwise Adwaita. A change takes effect when the config is reloaded. Looking up a missing icon takes up to
2 ms with Papirus; the answers are cached, up to 512.

## `clipboard`

```lua
button { text = "Copy the date", on_click = function() clipboard.copy(time.format("%F")) end }
```

| | |
| --- | --- |
| `text` | The copied text, up to 1 MB. Empty if it is an image. |
| `copy(text)` | Stays available even after the menu that asked for it closes, as long as bloodshell is running. |
| `read(f)` | Calls `f(text)` once, without watching for changes. |
| `history` | What was copied, from newest to oldest: see below. |
| `pick(id)` | Copies one from the history again, whole. |
| `remove(id)`, `clear()` | Forgets one, or all of them. |
| `on("error", f)` | |

The history is kept while someone reads it, and `clipboard.keep("history")` keeps it always: a menu that is closed reads
nothing.

```lua
clipboard.keep("history")
window {
  name = "history",
  view = function()
    local out = { gap = 4 }
    for i, e in ipairs(clipboard.history) do
      out[i] = button {
        key = tostring(e.id), on_click = function() clipboard.pick(e.id) end,
        e.image ~= "" and image { src = e.image, h = 60 } or text { e.text, max_w = 300 },
      }
    end
    return col(out)
  end,
}
```

Each entry has:

- `id`, a number, and `time`, when it was copied, in seconds since 1970;
- `type`: `"text/plain"`, or the one of the image, which can be PNG, WebP, JPEG or GIF;
- `text`: its first 500 bytes, to show and to search. Empty if it is an image;
- `image`: the path of the image, for [`image`](widgets.md#image). Empty if it is a text;
- `size`: how many bytes it has.

It keeps 100 entries, with up to 8 MB of text and 64 MB of images; the oldest ones make room. A text of 1 MB or an image
of 32 MB is not kept, and neither is what a password manager marks as secret. Copying the same thing twice leaves one entry.
It survives a reload, but nothing is written to disk: the images are in `XDG_RUNTIME_DIR`, which is in memory, and all of it
is forgotten when bloodshell closes.

## `notifications`

bloodshell is the `org.freedesktop.Notifications` server while someone uses the service: `notifications.keep()` is
a good idea. If another program already is one, `available` is false, bloodshell does not take the name from it,
and bloodshell takes its place when that program exits.

```lua
notifications.keep()
notifications.on("added", function(n) print(n.app, n.summary) end)
window {
  name = "last",
  view = function()
    local n = notifications.list[1]
    return n and button { text = n.summary, on_click = function() notifications.dismiss(n.id) end }
  end,
}
```

| | |
| --- | --- |
| `available` | bloodshell is the server. |
| `list` | From newest to oldest, 300 at most. |
| `dismiss(id)` | Closes it because the user chose to. |
| `expire(id)` | Closes it because it expired. The engine does not expire it by itself: that is up to the config. |
| `invoke(id, action)` | Tells the program, and closes it unless it is `resident`. After a click or a key, it also gets a permission to bring its window to the front. |
| `on("added", f)`, `on("updated", f)` | `f(notification)`: one arrived, or a program replaced one. |
| `on("closed", f)` | `f(id, why)`, with `why` `"dismissed"`, `"expired"`, or `"closed"` by the program. |
| `reply(id, text)` | Answers a message, if `can_reply`. Closes it unless it is `resident`. |
| `support(list)` | What else your config shows, so the programs send it: see below. |

Each notification has:

- `id`, `app`, `desktop_entry`, `summary`, `category` and `time`, when it arrived, in seconds since 1970;
- `body`, with the specification's markup (`<b>`, `<i>`, `<a>`, `<img>`) untouched;
- `icon` and `image`: a name, a path or, in `image`, a `"mem:..."` if the pixels arrived. With
  `image { src = apps.icon(n.image) or n.image }` all three work;
- `urgency`: 0 low, 1 normal, 2 critical;
- `actions`: a list of `{ id, label }`. `"default"` is the click on the notification;
- `timeout`: what the program asked for, in ms. -1 leaves it to the config, 0 never expires;
- `resident`, it does not close when an action is used, and `transient`, it does not need to be kept;
- `can_reply`, it accepts an answer in text, and `placeholder`, what the empty field should say;
- `action_icons`: the `id` of each action is also the name of an icon;
- `hints`: whatever else the program sent, such as `["sound-name"]` or `value`, for a progress bar.

The programs only send some things if the server says it understands them. The engine announces what always works;
the rest depends on what your config draws:

```lua
notifications.support { "inline-reply", "action-icons", "body-hyperlinks" }
```

## `tray`

The tray: StatusNotifierItem, with its menus.

```lua
window {
  name = "tray",
  view = function()
    local out = { gap = 4 }
    for i, item in ipairs(tray.items) do
      out[i] = button {
        key = item.id, image { src = apps.icon(item.icon) or item.icon, w = 16, h = 16 },
        on_click = function() tray.activate(item.id, 0, 0) end,
        on_right_click = function() tray.open_menu(item.id) end,
      }
    end
    return row(out)
  end,
}
```

| | |
| --- | --- |
| `items` | `{ id, name, title, tooltip, icon, pixmap, status, menu, only_menu }`. |
| `menus` | The requested menus, by the icon's `id`. |
| `activate(id, x, y)`, `secondary(id, x, y)`, `context_menu(id, x, y)` | Left, middle and right clicks. The program also gets the permission to bring its window to the front. |
| `scroll(id, steps)` | Positive is down. |
| `open_menu(id)`, `close_menu(id)` | Requests the menu and leaves it in `tray.menus[id]`, kept up to date until it closes. |
| `menu_click(id, item)` | Selects the item, using its `id`. |
| `open_submenu(id, item)` | Reports that a submenu was opened: some programs fill it only at that point. |

On an icon, `status` is `Active`, `Passive` or `NeedsAttention`; `menu` says whether it has one, and `only_menu`
says the click has to open it. `icon` is a name, a path or a `"mem:..."`: it already takes into account the
attention icon and the program's own icon folder, and if it only sent pixels it equals `pixmap`.

An entry is `{ id, label, enabled, visible, separator, toggle, checked, icon, submenu, children }`, with more of
the same in `children`. `toggle` is `""`, `"checkmark"` or `"radio"`.

If another `StatusNotifierWatcher` already exists, its list is used, and bloodshell takes its place when it exits.
A fully drawn menu is in [`examples/full/tray.lua`](../../examples/full/tray.lua).
