local out = {}
local function try(name, f) local ok, why = pcall(f); out[#out + 1] = name .. (ok and ":yes" or ":no") end
ipc.on("try", function()
  out = {}
  try("exec", function() exec("true") end)
  try("listed", function() exec({ "true" }) end)
  try("clipboard", function() clipboard.copy("x") end)
  try("theme", function() theme { base = "#000000" } end)
  try("file", function() file.write(env.HOME .. "/x", "x") end)
  try("dots", function() file.write(paths.state .. "/../../x", "x") end)
  try("own", function() file.write(paths.state .. "/x", "x") end)
  try("http", function() http.get("https://example.org", function() end) end)
  try("trick", function() http.get("http://localhost@example.org/", function() end) end)
  try("host", function() http.get("http://localhost:1/", function() end) end)
  try("setting", function() http.get("http://far.example:1/", function() end) end)
  try("dbus", function() dbus.session("org.a.C").call("x") end)
  try("env", function() return env.SECRET end)
  try("proxy", function() setmetatable(battery, {}) end)
  try("raw", function() rawset(battery, "percent", 3) end)
  try("mine", function() local t = setmetatable({}, { __index = { a = 1 } }); setmetatable(t, nil); assert(not getmetatable) end)
  return table.concat(out, " ")
end)
return plugin { id = "bad/late", api = 1, settings = { url = { type = "text", default = "http://far.example:1" } },
  needs = { exec = { "true" }, http = { "localhost", "$url" }, dbus = { "org.a.B" }, services = { "battery" } } }
