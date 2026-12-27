-- A bar, a program that is still open when the shell crashes, and a process of its own.
window { name = "bar", anchor = { "top" }, width = 100, height = 20, view = function() return text { "bar" } end }
ipc.on("t", "ready", function() return "yes" end)
ipc.on("t", "launch", function() apps.launch("test") end)
