-- Built-in lock screen example: an integrated alternative to hyprlock.
-- Preview without locking:
--   bloodshell shot --lock examples/lock lock.png
--   bloodshell shot --lock --type "password" --eval 'fake("lock", { caps_lock = true })' examples/lock lock-typed.png
--   bloodshell shot --lock --eval 'fake("lock", { error = "Wrong password", attempts = 2 })' examples/lock lock-error.png

defaults { font = "sans-serif", size = 14, color = "ink" }
theme {
  bg = "#14161b",
  card = "#1e222a",
  field = "#13161c",
  line = "#323846",
  ink = "#e6ebf5",
  muted = "#939cb0",
  accent = "#89b4fa",
  warn = "#f9e2af",
  danger = "#f38ba8",
}

-- Optional wallpaper path. Leave nil to use the gradient backdrop.
local wallpaper = nil

lock_screen {
  view = function(monitor)
    local status = lock.checking and "Verifying..."
      or lock.error ~= "" and (lock.attempts > 1 and (lock.error .. " (" .. lock.attempts .. ")") or lock.error)
      or lock.info
    local status_color = lock.error ~= "" and "danger" or "muted"
    local border_color = lock.error ~= "" and "danger" or lock.checking and "accent" or "line"

    return stack {
      w_frac = 1, h_frac = 1,
      wallpaper and image { src = wallpaper, w_frac = 1, h_frac = 1, fit = "cover", blur = 22 }
        or col { w_frac = 1, h_frac = 1, bg = { "#10131a", "#1b2333", "#141824", angle = 145 } },
      col {
        w_frac = 1, h_frac = 1, pad = 36, justify = "between", align = "center", bg = "#00000048",
        -- Top bar: monitor and status
        row {
          align_self = "stretch", align = "center",
          text { monitor.name, size = 12, color = "muted" },
          spacer(),
          row {
            gap = 12, align = "center",
            #keyboard.layouts > 1 and text { keyboard.code:upper(), size = 12, weight = 600, color = "muted" },
            battery.available and text { math.floor(battery.percent) .. "%", size = 12, color = battery.percent < 15 and "danger" or "muted" },
          },
        },
        -- Center: clock and password card
        col {
          align = "center", gap = 24,
          col {
            align = "center", gap = 4,
            text { time.format("%H:%M"), size = 84, weight = 700, color = "ink" },
            text { time.format("%A, %B %d"), size = 18, color = "muted" },
          },
          col {
            w = 340, pad = 22, gap = 12, radius = 16, align = "center",
            bg = "card/88", border = "line", shadow = { y = 12, blur = 28, color = "#00000080" },
            text { env.USER or "Session locked", size = 15, weight = 600, color = "ink" },
            input {
              w = 296, h = 42, grow = 0, pad_x = 14, radius = 10,
              bg = "field", border = border_color, color = "ink",
              placeholder = lock.prompt ~= "" and lock.prompt or "Password",
              placeholder_color = "muted",
            },
            lock.caps_lock and text { "Caps Lock is on", size = 12, weight = 600, color = "warn" },
            text { status ~= "" and status or " ", size = 12, color = status_color },
          },
        },
        -- Bottom: optional suspend action
        row {
          gap = 10, align = "center",
          session.can.suspend and button {
            key = "suspend", text = "Suspend", h = 30, pad_x = 14, radius = 8,
            bg = "card/75", hover_bg = "card", border = "line", color = "muted",
            on_click = function() session.suspend() end,
          },
        },
      },
    }
  end,
}

session.on("lock", session_lock)
session.on("sleep", function(starts) if starts then session_lock() end end)
ipc.on("lock", "now", session_lock)
