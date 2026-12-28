-- What the compositor knows about the whole session: whether anybody is there, and its keys.
defaults { font = "sans-serif", size = 14, color = "#d4be98" }
local s = state { log = "", hold = false, fade = 0.5, veil = false }
local function note(what) s.log = s.log == "" and what or s.log .. " " .. what end
local away = idle { after = 0.4, run = function(on) note(on and "away" or "back") end }
shortcut { name = "menu", key = "Ctrl+Alt+m", description = "Opens the menu", on_press = function() note("down") end, on_release = function() note("up") end }
shortcut { name = "other", on_press = function() note("other") end }
window { name = "bar", anchor = { "top" }, width = 200, height = 30, view = function() return row { bg = away.idle and "#ff0000" or "#00ff00" } end }
overlay {
  name = "keys", width = 100, height = 100, keyboard = "exclusive", inhibit_shortcuts = true, visible = function() return s.hold end,
  on_key = function(key) note(key) end, view = function() return row { bg = "#0000ff" } end,
}
window { name = "veil", anchor = { "bottom" }, width = 50, height = 50, visible = function() return s.veil end,
  opacity = function() return s.fade end, view = function() return row { bg = "#ffffff" } end }
ipc.on("t", "veil", function(on) s.veil = on == "true" end)
ipc.on("t", "fade", function(to) s.fade = tonumber(to) end)
ipc.on("t", "log", function() return s.log end)
ipc.on("t", "clear", function() s.log = "" end)
ipc.on("t", "hold", function(on) s.hold = on == "true" end)
ipc.on("t", "stop", function() away:stop() end)
