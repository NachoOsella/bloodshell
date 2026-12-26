-- A normal window that opens and closes by itself, with a menu inside, and another one that belongs to it.
defaults { font = "sans-serif", size = 14, color = "#d4be98" }
local s = state { title = "Settings", menu = false, ask = false, key = "" }
settings = app_window {
  name = "settings", title = function() return s.title end, app_id = "bloodshell.settings", width = 500, height = 300, min_width = 200, min_height = 100,
  on_key = function(key) s.key = key end,
  view = function(self)
    return col { bg = self.focused and "#00ff00" or "#ff0000", h_frac = 1,
      row { h = 40, bg = "#0000ff", on_drag = function(_, _, stage) if stage == "start" then self:move() end end },
      row { key = "menu", w = 100, h = 30, bg = "#ffff00", on_click = function() s.menu = not s.menu end } }
  end,
}
popup {
  name = "menu", parent = "settings", anchor_to = "menu", align = "start", side = "bottom", keyboard = true, width = 80, height = 50,
  visible = function() return s.menu end, on_close = function() s.menu = false end, view = function() return row { bg = "#ff00ff" } end,
}
app_window {
  name = "ask", title = "Sure?", parent = "settings", width = 120, height = 60, visible = function() return s.ask end,
  on_close = function() s.ask = false end, view = function() return row { bg = "#ffffff" } end,
}
ipc.on("t", "show", function() settings:show() end)
ipc.on("t", "hide", function() settings:hide() end)
ipc.on("t", "ask", function() s.ask = true end)
ipc.on("t", "title", function(t) s.title = t end)
ipc.on("t", "full", function(on) settings:set_fullscreen(on == "true") end)
ipc.on("t", "now", function() return (settings.open and "open" or "closed") .. " " .. settings.width .. "x" .. settings.height .. (settings.focused and " focused" or "") .. (settings.fullscreen and " full" or "") end)
ipc.on("t", "menu", function() return tostring(s.menu) end)
ipc.on("t", "key", function() return s.key end)
ipc.on("t", "asking", function() return tostring(s.ask) end)
