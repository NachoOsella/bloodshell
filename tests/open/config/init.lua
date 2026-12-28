-- What the config can do on its own: D-Bus on both sides, HTTP, and services written here.
local log = {}
local function note(...)
  local out = {}
  for i = 1, select("#", ...) do
    local v = (select(i, ...))
    out[i] = type(v) == "table" and json.encode(v) or tostring(v)
  end
  log[#log + 1] = table.concat(out, ":")
end
ipc.on("t", "log", function() return table.concat(log, " ") end)
ipc.on("t", "clear", function() log = {} end)
local seen = state { on = false, props = false }
ipc.on("t", "look", function(k, on) seen[k] = on == "true" end)

---------------------------------------------------------------- D-Bus
local fake = dbus.session("test.Fake", "/fake", "test.Fake")
ipc.on("t", "ask", function(member, ...) fake.call(member, { ... }, function(v, why) note(member, v, why) end) end)
ipc.on("t", "blind", function() fake.call("Nothing") end)
ipc.on("t", "typed", function()
  fake.call("Echo", { { 1, 2 }, { a = true }, { 7, "x" }, sig = "aya{sv}(us)" }, function(v, why) note("typed", v, why) end)
end)
ipc.on("t", "wrong", function() fake.call("Echo", { -1, sig = "u" }, function(v, why) note("wrong", v, why) end) end)
ipc.on("t", "slow", function() fake.call("Slow", { ms = 200 }, function(v, why, name) note("slow", v, name) end) end)
local ear
ipc.on("t", "hear", function() ear = fake.on("Changed", function(a, b) note("signal", a, b) end) end)
ipc.on("t", "deaf", function() ear.stop() end)
ipc.on("t", "volume", function(v) fake.set("Volume", tonumber(v), "u", function(_, why) note("set", why) end) end)
window { name = "props", anchor = { "top" }, width = 100, height = 20, visible = function() return seen.props end,
  view = function() note("view", fake.available, fake.props.Volume); return text { "x" } end }
local mine
ipc.on("t", "serve", function()
  mine = dbus.serve { name = "test.Mine", props = { Mood = "good" }, methods = {
    Add = { takes = "ii", gives = "i", run = function(a, b) return a + b end },
    Two = { gives = "si", run = function() return "a", 2 end },
    Bad = function() return nil, "not today" end,
    Broken = function() local t; return t.x end,
  } }
end)
ipc.on("t", "owned", function() return mine.owned end)
ipc.on("t", "shout", function() mine.emit("Shout", { "hey", 3, sig = "sq" }); mine.change { Mood = "better" } end)
ipc.on("t", "unserve", function() mine.stop() end)

---------------------------------------------------------------- services
local clock = service {
  name = "clock", defaults = { n = 0, twice = 0 }, every = 100,
  start = function() note("start") end,
  stop = function() note("stop") end,
  run = function(self)
    self.n = self.n + 1
    if self.n == 3 then self.emit("three", "!") end
  end,
  methods = { reset = function(self, n) self.n = n end },
}
local double = service { name = "double", defaults = { n = 0 }, every = "50ms", run = function(self) self.n = clock.n * 2 end }
window { name = "s", anchor = { "bottom" }, width = 100, height = 20, visible = function() return seen.on end,
  view = function() return text { clock.n .. " " .. double.n } end }
ipc.on("t", "clock", function() return clock.n > 2 and clock.n < 40 end)
ipc.on("t", "reset", function() clock.reset(-1000); return clock.n .. tostring(pcall(function() clock.n = 1 end)) end)
ipc.on("t", "three", function() clock.on("three", function(x) note("three", x) end) end)

---------------------------------------------------------------- HTTP
local base
ipc.on("t", "base", function(b) base = b end)
local function told(name) return function(r) note(name, r.ok, r.status, r.json and r.json.path or r.text, r.error) end end
ipc.on("t", "get", function(path) http.get(base .. path, told("get")) end)
ipc.on("t", "post", function()
  http.post(base .. "/echo", { json = { a = 'x"\\y\n' }, headers = { ["X-Key"] = "s3cret", Empty = "" }, query = { q = "a b&c", n = 1 } }, function(r)
    note(r.json.method, r.json.path, r.json.body, r.json.key, r.json.type, r.headers["x-one"])
  end)
end)
ipc.on("t", "stream", function()
  http.get(base .. "/lines", { on_line = function(l) note("line", l) end }, function(r) note("end", r.ok) end)
end)
ipc.on("t", "stop", function() http.get(base .. "/slow", told("never")).stop() end)
ipc.on("t", "file", function() note(http.file(base .. "/a.png")) end)
ipc.on("t", "bad", function(url) return (tostring(select(2, pcall(http.get, url, told("bad")))):gsub(" ", "_")) end)
