-- La lista de programas y un ícono buscado mientras se dibuja, como en un menú.
window { name = "menu", anchor = { "top" }, width = 200, height = 20, view = function()
  local names = {}
  for i, a in ipairs(apps.list) do names[i] = a.name end
  return row { apps.icon("propio") and image { src = apps.icon("propio"), w = 16, h = 16 }, text { table.concat(names, ",") } }
end }
ipc.on("t", "names", function() local out = {} for i, a in ipairs(apps.list) do out[i] = a.name end return table.concat(out, ",") end)
ipc.on("t", "icon", function(name) return apps.icon(name) or "no está" end)
ipc.on("t", "find", function(name) local a = apps.find(name) return a and a.id or "no está" end)
ipc.on("t", "launch", function(id) apps.launch(id) end)
local failed = ""
apps.on("error", function(id) failed = id end)
ipc.on("t", "failed", function() return failed end)
ipc.on("t", "bench", function(name)
  local t = __clock()
  for i = 1, 200 do apps.icon(name .. i) end
  return string.format("%.0f µs por ícono que no está", (__clock() - t) * 1000 / 200)
end)
