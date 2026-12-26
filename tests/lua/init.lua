-- What a config can do besides drawing: remember, talk to other programs and close itself.
local dir = env.XDG_RUNTIME_DIR
local p = persist("test", { count = 0, list = {} })
local k = keep("test", { loads = 0 })
k.loads = k.loads + 1
local s = state { log = "", tween = 0 }
local function note(what) s.log = s.log == "" and what or s.log .. " " .. what end

window { name = "bar", anchor = { "top" }, width = 100, height = 20, view = function() return row { bg = "#ff0000", w = 100, h = 20, x = s.tween, animate = 100, ease = { 0.2, 1.4, 0.4, 1 } } end }
shown = app_window { name = "shown", title = "Shown", view = function() return row { bg = "#00ff00", w = 50, h = 50 } end }

local all = {}
socket_server {
  path = dir .. "/served",
  on_open = function(c) all[#all + 1] = c; note("open") end,
  on_line = function(line, c) note("got:" .. line); c:write("you said " .. line .. "\n") end,
  on_close = function() note("close") end,
}
local mine
ipc.on("t", "connect", function(path)
  mine = socket { path = path, on_open = function(c) c:write("hello\n") end, on_line = function(line) note("heard:" .. line) end, on_close = function() note("gone") end }
end)
ipc.on("t", "say", function(text) mine:write(text .. "\n") end)
ipc.on("t", "hang_up", function() mine:close() end)
ipc.on("t", "connected", function() return tostring(mine.connected) end)
ipc.on("t", "log", function() return s.log end)
ipc.on("t", "clear", function() s.log = "" end)
ipc.on("t", "count", function(n) for i = 1, tonumber(n) do p.count = p.count + 1 end; p.list = { "a", { b = true } }; return tostring(p.count) end)
ipc.on("t", "loads", function() return k.loads .. " " .. p.count end)
ipc.on("t", "emit", function(...) ipc.emit("t", "changed", ...) end)
ipc.on("t", "reload", reload)
ipc.on("t", "quit", quit)
ipc.on("t", "show", function() shown:show() end)
ipc.on("t", "json", function() return json.encode { 1, 2.5, "a\"b", { x = false } } end)
ipc.on("t", "paths", function() return (paths.config:match("[^/]+$")) .. " " .. paths.state:sub(#dir + 1) end)
ipc.on("t", "run", function() spawn { cmd = "echo $PWD $GREETING ${HOME:-none}", dir = "/usr", env = { GREETING = "good morning" }, clear_env = true, on_exit = function(out) note(out:gsub("%s+$", "")) end } end)
ipc.on("t", "colors", function(path) image_colors(path, 3, function(list) note(#list .. ":" .. table.concat(list, ",")) end) end)
ipc.on("t", "file", function(path) file.write(path, "x") end)
