window { name = "bar", anchor = { "top" }, width = 100, height = 20, view = function() return text { brightness.percent } end }
ipc.on("t", "get", function() return tostring(brightness.available) .. " " .. brightness.percent .. " " .. brightness.error end)
ipc.on("t", "set", function(p) brightness.set(tonumber(p)) end)
ipc.on("t", "drag", function() for p = 10, 60 do brightness.set(p) end end)
