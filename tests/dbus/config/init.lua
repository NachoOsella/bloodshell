-- Test config: shows over IPC what each service publishes.
local names = { "battery", "power", "media", "notifications", "bluetooth", "network", "tray", "polkit", "session" }
local services = {}
for _, n in ipairs(names) do services[n] = _G[n]; services[n].keep() end
network.keep("traffic")
notifications.support { "inline-reply", "action-icons" }

local function dump(v)
  if type(v) == "table" then
    local out = {}
    if #v > 0 or next(v) == nil then
      for i = 1, #v do out[i] = dump(v[i]) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do out[#out + 1] = string.format("%q:", tostring(k)) .. dump(x) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  if type(v) == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
  end
  return tostring(v)
end

local events = {}
for _, n in ipairs { "error", "added", "closed", "updated", "sleep", "lock" } do
  for name, s in pairs(services) do
    -- For a notification, the number is enough.
    s.on(n, function(v, ...) events[#events + 1] = { name, n, type(v) == "table" and v.id or v, ... } end)
  end
end

ipc.on("t", "get", function(service, field) return dump(services[service][field]) end)
local answer = nil
ipc.on("t", "metadata", function(id) media.metadata(id, function(all) answer = all end) end)
ipc.on("t", "answer", function() return dump(answer) end)
ipc.on("t", "events", function() local e = events; events = {}; return dump(e) end)
-- Arguments arrive as text: "#12" is a number and "?true" a boolean.
ipc.on("t", "call", function(service, method, ...)
  local args = { ... }
  for i, a in ipairs(args) do
    if a:sub(1, 1) == "#" then args[i] = tonumber(a:sub(2)) elseif a:sub(1, 1) == "?" then args[i] = a == "?true" end
  end
  services[service][method](unpack(args))
end)
window { name = "w", anchor = { "top" }, width = 200, height = 20, view = function() return text { "test" } end }
local held
ipc.on("t", "inhibit", function(what) if what then held = session.inhibit(what, "Copying") else held.stop() end end)
-- The Bluetooth agent is there while somebody reads the request.
local agent
ipc.on("t", "agent", function(stop)
  if stop then agent.stop() else agent = watch(function() return bluetooth.request end, function() end) end
end)
