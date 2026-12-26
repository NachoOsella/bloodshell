-- The list of programs and an icon looked up while drawing, as in a menu.
window { name = "menu", anchor = { "top" }, width = 200, height = 20, view = function()
  local names = {}
  for i, a in ipairs(apps.list) do names[i] = a.name end
  return row { apps.icon("own") and image { src = apps.icon("own"), w = 16, h = 16 }, text { table.concat(names, ",") } }
end }
ipc.on("t", "names", function() local out = {} for i, a in ipairs(apps.list) do out[i] = a.name end return table.concat(out, ",") end)
ipc.on("t", "icon", function(name) return apps.icon(name) or "not found" end)
ipc.on("t", "find", function(name) local a = apps.find(name) return a and a.id or "not found" end)
ipc.on("t", "launch", function(id, action) apps.launch(id, action) end)
ipc.on("t", "about", function(name)
  local a, out = apps.find(name), {}
  for i, x in ipairs(a.actions) do out[i] = x.id .. "=" .. x.name end
  return table.concat(a.categories, ",") .. " " .. table.concat(out, ",")
end)
local failed = ""
apps.on("error", function(id) failed = id end)
ipc.on("t", "failed", function() return failed end)
ipc.on("t", "bench", function(name)
  local t = __clock()
  for i = 1, 200 do apps.icon(name .. i) end
  return string.format("%.0f µs per icon that is not found", (__clock() - t) * 1000 / 200)
end)
