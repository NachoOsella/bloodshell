defaults { font = "monospace", size = 13, color = "ink" }
theme { back = "#202830", ink = "#f0f0f0", hot = "#e08040", soft = "ink/20" }
styles { box = { bg = "back", border = "hot", border_width = 2, radius = 10 } }

local ui = state { open = false, loop = false, at = 1, hidden = false }
local icon = env.XDG_RUNTIME_DIR .. "/icon.svg"

window {
  name = "bar", anchor = { "top", "left", "right" }, height = 40, reserve = true,
  view = function()
    return row { h = 40, pad_x = 10, gap = 12, bg = "back",
      button { key = "menu", text = "Menu", on_click = function() ui.open = not ui.open end },
      row { style = "box", w = 40, h = 30, corners = "top" }, row { style = "box", w = 40, h = 30, corners = "top_left", bg = "hot/40" },
      row { style = "box", w = 40, h = 30, corners = "right", clip = true, row { w = 40, h = 30, bg = "#3060a0" } },
      image { src = icon, w = 24, h = 24, tint = "hot" }, image { src = icon, w = 24, h = 24, rotate = 30 },
      canvas { w = 30, h = 30, rotate = 40, draw = { { "arc", 15, 15, 12, 0, 0.6, "hot", 3 }, { "path", "M 8 15 L 22 15 L 15 22 Z", "ink" } } },
      ring { value = 0.6, size = 30, thick = 4, color = "hot", track = "soft", round = true }, corner { size = 20, color = "hot" },
      tabs { items = { "One", "Two" }, selected = ui.at, w = 120, on_select = function(i) ui.at = i end },
      text { battery.available and battery.percent .. "%" or "no battery" } }
  end,
}
popup {
  name = "menu", parent = "bar", anchor_to = "menu", offset = 6, width = 160,
  visible = function() return ui.open end,
  view = function() return col { style = "box", pad = 12, gap = 6, enter = { opacity = 0, y = -8 }, animate = 100, text { "Inside" }, divider {}, badge { 7 } } end,
}
window {
  name = "loop", anchor = { "bottom", "left" }, visible = function() return ui.loop end,
  view = function() return row { w = 60, h = 60, bg = "back", row { w = 60, h = 60, bg = "#ffffff", opacity = ui.hidden and 0 or 1, loop = { opacity = 0, time = 400, fps = 10 } } } end,
}
ipc.on("t", "set", function(k, v) ui[k] = v == "true" end)
ipc.on("t", "theme", function(c) theme { back = c } end)
