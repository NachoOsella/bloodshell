-- One window of each kind, to open and close them over IPC.
defaults { font = "monospace", size = 14, color = "#d4be98" }
local ui = state { popup = false, overlay = false, toasts = {}, tween = 0, extra = 0 }
local n = 0

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(m)
    return bar_layout { bg = "#1d2021", left = text { m.name }, center = text { time.format("%H:%M") },
      right = row { button { key = "menu", text = "menu", hover_bg = "#504945", pad_x = 8, on_click = function() ui.popup = not ui.popup end } } }
  end,
}
popup {
  name = "menu", parent = "bar", anchor_to = "menu", offset = 4, width = 320, keyboard = true, each = "monitor",
  visible = function() return ui.popup end, on_close = function() ui.popup = false end,
  view = function()
    return col { bg = "#1d2021", border = "#3c3836", radius = 3, pad = 10, gap = 8, animate = 120, enter = { opacity = 0, y = -6 }, exit = { opacity = 0, y = -6 },
      text { "A menu with an icon 🔔 and text 🎉" }, input { placeholder = "type here" },
      row { wrap = true, gap = 6, button { text = "Reply", bg = "#333e34", pad = 6 }, button { text = "Mark as read", bg = "#32302f", pad = 6 }, button { text = "Archive", bg = "#32302f", pad = 6 } },
      meter { value = ui.tween, color = "#a9b665", track = "#3c3836" },
      ui.extra > 0 and row { key = "extra", h = ui.extra, bg = "#32302f" } or nil }
  end,
}
overlay {
  name = "osd", anchor = { "bottom" }, margin = { bottom = 96 }, width = 300, height = 42, click_through = true,
  visible = function() return ui.overlay end,
  view = function() return row { bg = "#1d2021", border = "#3c3836", radius = 3, pad = 10, text { "50%" } } end,
}
toast_stack {
  name = "toasts", anchor = { "top", "right" }, margin = { top = 35, right = 5 }, width = 420, gap = 6,
  items = function() return ui.toasts end,
  render = function(t)
    local function close()
      local left = {}
      for _, o in ipairs(ui.toasts) do if o.id ~= t.id then left[#left + 1] = o end end
      ui.toasts = left
    end
    return stack { bg = "#1d2021", hover_bg = "#282828", border = "#3c3836", radius = 3, on_click = close,
      col { pad = 10, gap = 2, text { "Notification " .. t.id % 20, weight = 600 }, text { t.body, lines = 4, leading = 1.1, color = "#a89984" } },
      row { valign = "end", h = 2, bg = "#a9b665", countdown = t.ms, on_expire = close } }
  end,
}

ipc.on("t", "popup", function() ui.popup = not ui.popup end)
ipc.on("t", "extra", function(h) ui.extra = tonumber(h) end)
ipc.on("t", "close", function() ui.popup = false end)
ipc.on("t", "overlay", function() ui.overlay = not ui.overlay end)
ipc.on("t", "toast", function(ms)
  n = n + 1
  local list = { { id = n, body = "A notification body that takes more than one line, to see how the text breaks. " .. n % 20, ms = tonumber(ms) or 4000 } }
  for i, t in ipairs(ui.toasts) do if i < 3 then list[#list + 1] = t end end
  ui.toasts = list
end)
ipc.on("t", "toasts", function() return #ui.toasts end)
ipc.on("t", "animate", function() animate { ms = 300, step = function(v) ui.tween = v end } end)
ipc.on("t", "tween", function() return ui.tween end)
