local ui = state { all = false }
window { name = "bar", anchor = { "top" }, width = 100, height = 20, view = function() return text { brightness.percent } end }
local seen = {}
window { name = "all", anchor = { "bottom" }, width = 100, height = 20, visible = function() return ui.all end, view = function()
  seen = {}
  for i, b in ipairs(brightness.list) do seen[i] = b.kind .. " " .. b.id .. " " .. b.name .. " " .. b.percent end
  return text { #seen }
end }
ipc.on("t", "get", function() return tostring(brightness.available) .. " " .. brightness.percent .. " " .. brightness.error end)
ipc.on("t", "set", function(p, id) brightness.set(tonumber(p), id) end)
ipc.on("t", "drag", function(id) for p = 10, 60 do brightness.set(p, id) end end)
ipc.on("t", "all", function(on) if on then ui.all = on == "1" end; return table.concat(seen, ", ") end)
