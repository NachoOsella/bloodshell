-- Config de prueba: muestra por IPC lo que publica cada servicio.
local names = { "battery", "power", "media", "notifications", "bluetooth", "network", "tray" }
local services = {}
for _, n in ipairs(names) do services[n] = _G[n]; services[n].keep(n == "network" and "traffic" or nil) end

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
for _, n in ipairs { "error", "added", "closed", "updated" } do
  for name, s in pairs(services) do
    -- De un aviso alcanza con el número.
    s.on(n, function(v, ...) events[#events + 1] = { name, n, type(v) == "table" and v.id or v, ... } end)
  end
end

ipc.on("t", "get", function(service, field) return dump(services[service][field]) end)
ipc.on("t", "events", function() local e = events; events = {}; return dump(e) end)
-- Los argumentos llegan como texto: "#12" es un número y "?true" un booleano.
ipc.on("t", "call", function(service, method, ...)
  local args = { ... }
  for i, a in ipairs(args) do
    if a:sub(1, 1) == "#" then args[i] = tonumber(a:sub(2)) elseif a:sub(1, 1) == "?" then args[i] = a == "?true" end
  end
  services[service][method](unpack(args))
end)
window { name = "w", anchor = { "top" }, width = 200, height = 20, view = function() return text { "prueba" } end }
