-- A list of windows, visible only while `shown`.
local s = state { shown = true }
local function names()
  local out = {}
  for i, w in ipairs(windows.list) do out[i] = w.app .. ":" .. w.title .. (w.active and "*" or "") .. "@" .. table.concat(w.monitors, "+") end
  return table.concat(out, " ")
end
local function id(app) for _, w in ipairs(windows.list) do if w.app == app then return w.id end end return 0 end
window { name = "bar", anchor = { "top" }, width = 400, height = 20, view = function() return text { s.shown and names() or "-" } end }
ipc.on("t", "names", names)
ipc.on("t", "focus", function(app) windows.focus(id(app)) end)
ipc.on("t", "close", function(app) windows.close(id(app)) end)
ipc.on("t", "fullscreen", function(app, on) windows.set_fullscreen(id(app), on == "true") end)
ipc.on("t", "maximize", function(app, on) windows.set_maximized(id(app), on == "true") end)
ipc.on("t", "minimize", function(app, on) windows.set_minimized(id(app), on == "true") end)
ipc.on("t", "states", function(app)
  for _, w in ipairs(windows.list) do if w.app == app then return ("%s %s %s %s"):format(w.maximized, w.minimized, w.fullscreen, w.parent) end end
end)
ipc.on("t", "show", function(on) s.shown = on == "true" end)
