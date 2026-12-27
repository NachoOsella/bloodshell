-- A button that opens a program, another one that answers a notification, and an icon of the tray.
window { name = "bar", anchor = { "top", "left" }, width = 300, height = 40, view = function()
  local n, i = notifications.list[1], tray.items[1]
  return row {
    row { w = 100, h = 40, on_click = function() apps.launch("test") end },
    row { w = 100, h = 40, on_click = function() if n then notifications.invoke(n.id, "open") end end },
    row { w = 100, h = 40, on_click = function() if i then tray.activate(i.id, 0, 0) end end },
  }
end }
ipc.on("t", "launch", function() apps.launch("test") end)
ipc.on("t", "ready", function() return #notifications.list .. " " .. #tray.items end)
