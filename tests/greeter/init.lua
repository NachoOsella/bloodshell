window { name = "login", height = 30, anchor = { "top", "left", "right" }, view = function() return row { text { greetd.stage } } end }
local seen = {}
watch(function() return greetd.stage end, function(v) seen[#seen + 1] = v end)
ipc.on("t", "get", function(k) return tostring(greetd[k]) end)
ipc.on("t", "login", function(user) greetd.login(user) end)
ipc.on("t", "respond", function(text) greetd.respond(text) end)
ipc.on("t", "cancel", function() greetd.cancel() end)
-- Changes their mind before it answers.
ipc.on("t", "twice", function(a, b) greetd.login(a); greetd.login(b) end)
ipc.on("t", "launch", function() greetd.launch({ "my-session", "--flag" }, { LANGUAGE = "ñ" }) end)
ipc.on("t", "seen", function() return table.concat(seen, " ") end)
