local theme = require("theme")
local tray_icons = require("tray")

local function workspaces(monitor)
  local out = { gap = 6 }
  for _, w in ipairs(wm.workspaces) do
    if w.monitor == monitor.name then
      -- One dot per workspace; the visible one is stretched. The click area is bigger than the dot.
      out[#out + 1] = row {
        key = tostring(w.id), w = w.visible and 28 or 10, h = 10, radius = 5, animate = 160, cursor = "pointer",
        hit_left = 3, hit_right = 3, hit_top = 12, hit_bottom = 12, hover_bg = not w.visible and theme.dim or nil,
        bg = w.visible and theme.accent or w.urgent and theme.alert or w.windows > 0 and "#56636f" or theme.line,
        on_click = function() wm.focus_workspace(w.id) end,
      }
    end
  end
  return row(out)
end

local function status()
  local out = { gap = 12 }
  if network.wifi_connected then out[#out + 1] = text { network.ssid, max_w = 120 }
  elseif network.wired_connected then out[#out + 1] = text { "Cable" }
  elseif network.available then out[#out + 1] = text { "No network", color = theme.dim } end
  if audio.available then
    out[#out + 1] = text { audio.muted and "Muted" or "Vol " .. math.floor(audio.volume * 100 + 0.5) .. "%", tnum = true, color = audio.muted and theme.dim or nil }
  end
  if battery.available then
    local low = battery.percent < 15 and not battery.charging
    out[#out + 1] = row {
      gap = 6,
      meter { value = battery.percent / 100, w = 22, h = 10, radius = 3, track = theme.line, color = low and theme.alert or battery.charging and "#8fbf7f" or theme.dim },
      text { math.floor(battery.percent) .. "%", tnum = true },
    }
  end
  if #out == 0 then out[1] = text { "Settings" } end
  return out
end

return function(ui)
  window {
    name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = theme.bar, reserve = true,
    view = function(monitor)
      local open = ui.menu == monitor.name
      return bar_layout {
        h = theme.bar, pad_x = 12, bg = theme.bg,
        left = row { gap = 14, shrink = 1, workspaces(monitor), text { wm.window.title, color = theme.dim, max_w = 420 } },
        center = text { time.format("%H:%M"), weight = 600, size = 14, tnum = true },
        right = row {
          gap = 8, tray_icons(monitor),
          button {
            key = "status", h = 24, pad_x = 10, radius = 7, animate = 120, bg = open and theme.hover or nil, hover_bg = theme.hover,
            on_click = function() ui.menu = open and "" or monitor.name end,
            on_wheel = function(steps) audio.set_volume(math.max(0, math.min(audio.volume - steps * 0.05, 1))) end,
            row(status()),
          },
        },
      }
    end,
  }
end
