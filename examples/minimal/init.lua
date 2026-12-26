-- A short bar to start with: workspaces, time, volume and battery. Copy it to ~/.config/bloodshell
-- and change what you like: it reloads by itself on save.
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }

local dim, accent = "#7b8494", "#88c0d0"

local function workspaces(monitor)
  local out = { gap = 2 }
  for _, w in ipairs(wm.workspaces) do
    if w.monitor == monitor.name then
      out[#out + 1] = button {
        key = tostring(w.id), text = w.name, min_w = 24, h = 22, pad_x = 6, radius = 5,
        color = w.visible and "#2e3440" or w.urgent and "#ebcb8b" or dim,
        bg = w.visible and accent, hover_bg = not w.visible and "#3b4252" or nil, animate = 120,
        on_click = function() wm.focus_workspace(w.id) end,
      }
    end
  end
  return row(out)
end

local function volume()
  if not audio.available then return end
  return button {
    text = audio.muted and "muted" or "vol " .. math.floor(audio.volume * 100 + 0.5) .. "%",
    color = audio.muted and dim or nil,
    on_click = function() audio.set_muted(not audio.muted) end,
    on_wheel = function(steps) audio.set_volume(math.min(audio.volume - steps * 0.05, 1)) end,
  }
end

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 6, bg = "#2e3440",
      left = workspaces(monitor),
      center = text { time.format("%d/%m  %H:%M"), weight = 600, tnum = true },
      right = row {
        gap = 14, pad_right = 6,
        volume(),
        battery.available and text { "bat " .. math.floor(battery.percent) .. "%", color = battery.percent < 15 and "#bf616a" or nil } or nil,
      },
    }
  end,
}
