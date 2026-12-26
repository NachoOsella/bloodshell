-- Una lista de ventanas, visible solo mientras `shown`.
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
ipc.on("t", "show", function(on) s.shown = on == "true" end)
