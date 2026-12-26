-- A menu that copies and closes, and a bar that shows what was copied only while `shown`.
local s = state { shown = true }
window { name = "bar", anchor = { "top" }, width = 200, height = 20, view = function()
  return text { s.shown and clipboard.text:sub(1, 20) or "-" }
end }
window { name = "menu", anchor = { "bottom" }, width = 50, height = 20, visible = function() return s.menu end, view = function() return text { "menu" } end }
ipc.on("t", "get", function() return clipboard.text end)
ipc.on("t", "length", function() return #clipboard.text end)
ipc.on("t", "copy", function(what) s.menu = true; clipboard.copy(what); s.menu = false end)
ipc.on("t", "copy_big", function(n) clipboard.copy(("0123456789"):rep(tonumber(n) / 10)) end)
ipc.on("t", "show", function(on) s.shown = on == "true" end)
local got
ipc.on("t", "ask", function() got = nil; clipboard.read(function(what) got = what end) end)
ipc.on("t", "asked", function() return got or "nothing" end)
