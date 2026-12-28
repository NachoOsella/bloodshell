-- What is not loaded unless the config names it: each piece goes apart, and one that uses none does not pay for
-- them. The names are found by tools/embed.py.

---------------------------------------------------------------- colors

local named, all_named = state {}

-- Red, green, blue and opacity, from 0 to 255, of a color written in any of the ways a node accepts.
local function parts_of(c, depth)
  local name, part = tostring(c):match("^(.-)/([%d.]+)$")
  name = name or tostring(c)
  local r, g, b, a
  local hex = name:match("^#(%x+)$")
  if hex and #hex == 3 then
    r, g, b, a = tonumber(hex:sub(1, 1), 16) * 17, tonumber(hex:sub(2, 2), 16) * 17, tonumber(hex:sub(3, 3), 16) * 17, 255
  elseif hex and (#hex == 6 or #hex == 8) then
    r, g, b = tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
    a = #hex == 8 and tonumber(hex:sub(7, 8), 16) or 255
  elseif name == "transparent" then
    r, g, b, a = 0, 0, 0, 0
  elseif named[name] and (depth or 0) < 20 then
    r, g, b, a = parts_of(named[name], (depth or 0) + 1)
  else
    error("there is no color '" .. name .. "' in the theme", 0)
  end
  return r, g, b, part and a * tonumber(part) / 100 or a
end
local function join(r, g, b, a)
  local out = string.format("#%02x%02x%02x", math.floor(r + 0.5), math.floor(g + 0.5), math.floor(b + 0.5))
  return a >= 254.5 and out or out .. string.format("%02x", math.floor(a + 0.5))
end

-- theme { bg = "#1e1e2e", accent = "#89b4fa", hot = "accent" }: colors with a name, for any property. Called again,
-- it changes the ones it brings, and the windows are painted again without running their views.
function theme(t)
  if t then
    for k, v in pairs(t) do named[k] = v end
    -- All of them: one may be the name of another that has just changed.
    __theme = {}
    for k, v in pairs(all_named) do __theme[k] = join(parts_of(v)) end
  end
  return named
end
function mix(a, b, k)
  local r, g, bl, al = parts_of(a)
  local r2, g2, b2, a2 = parts_of(b)
  k = k or 0.5
  return join(r + (r2 - r) * k, g + (g2 - g) * k, bl + (b2 - bl) * k, al + (a2 - al) * k)
end
function lighten(c, k) return mix(c, "#ffffff", k or 0.1) end
function darken(c, k) return mix(c, "#000000", k or 0.1) end

---------------------------------------------------------------- widgets

local function pick(n, k, default)
  local v = n[k]
  n[k] = nil
  if v == nil then return default end
  return v
end
local function unit(v) return v ~= v and 0 or v < 0 and 0 or v > 1 and 1 or v end

-- ring { value = 0..1, size, thick, color, track, from, to, round }: progress around a circle, with its content in
-- the middle. `from` and `to` are turns from the top: from -0.35 to 0.35 it is a gauge.
function ring(n)
  local value, size, thick = unit(pick(n, "value", 0)), pick(n, "size", 32), pick(n, "thick", 4)
  local color, track = pick(n, "color", "#ffffff"), pick(n, "track", "#ffffff22")
  local from, to, round = pick(n, "from", 0), pick(n, "to", 1), pick(n, "round")
  local mid, radius, stop = size / 2, (size - thick) / 2, from + (to - from) * value
  local draw = {}
  local function stretch(a, b, c)
    draw[#draw + 1] = { "arc", mid, mid, radius, a, b, c, thick }
    if round and b - a < 1 then
      for _, at in ipairs { a, b } do
        local angle = at * 2 * math.pi
        draw[#draw + 1] = { "circle", mid + math.sin(angle) * radius, mid - math.cos(angle) * radius, thick / 2, c }
      end
    end
  end
  if track then stretch(from, to, track) end
  if value > 0 then stretch(from, stop, color) end
  n.w, n.h = size, size
  local inside = { align = "center", justify = "center", w_frac = 1, h_frac = 1 }
  for i = 1, #n do inside[i], n[i] = n[i], nil end
  n[1], n[2] = canvas { w = size, h = size, draw = draw }, #inside > 0 and row(inside) or nil
  return stack(n)
end

-- spinner { size, thick, color, time }: something is being waited for. The engine turns it: Lua does not run.
function spinner(n)
  local size, thick = pick(n, "size", 16), pick(n, "thick", 2)
  n.w, n.h = size, size
  n.draw = { { "arc", size / 2, size / 2, (size - thick) / 2, 0, 0.7, pick(n, "color", "#ffffff"), thick } }
  n.loop = { rotate = 360, time = pick(n, "time", 900), back = false }
  return canvas(n)
end

-- bars { values = { 0..1, ... }, w, h, gap, color, radius, align = "end" | "center" | "start" }
function bars(n)
  local values, gap, color = pick(n, "values", {}), pick(n, "gap", 2), pick(n, "color", "#ffffff")
  local side, radius = pick(n, "align", "end"), pick(n, "radius", 1)
  n.w, n.h = n.w or #values * (3 + gap) - gap, n.h or 16
  local each, draw = (n.w - gap * (#values - 1)) / math.max(#values, 1), {}
  for i, v in ipairs(values) do
    local h = math.max(unit(v) * n.h, 1)
    local y = side == "center" and (n.h - h) / 2 or side == "start" and 0 or n.h - h
    draw[i] = { "rect", (i - 1) * (each + gap), y, each, h, color, radius }
  end
  n.draw = draw
  return canvas(n)
end

-- corner { at = "top_left", size, color }: what is missing for a bar and the edge of the screen to join in a curve.
local CORNERS = {
  top_left = "M 0 0 L 1 0 C .4477 0 0 .4477 0 1 Z", top_right = "M 1 0 L 1 1 C 1 .4477 .5523 0 0 0 Z",
  bottom_right = "M 1 1 L 0 1 C .5523 1 1 .5523 1 0 Z", bottom_left = "M 0 1 L 0 0 C 0 .5523 .4477 1 1 1 Z",
}
function corner(n)
  local at, size = pick(n, "at", "top_left"), pick(n, "size", 12)
  local path = CORNERS[at]
  if not path then error("`at` of a corner is top_left, top_right, bottom_right or bottom_left, not '" .. tostring(at) .. "'", 2) end
  n.w, n.h = size, size
  n.draw = { { "path", (path:gsub("[%d.]+", function(v) return string.format("%.4f", v * size) end)), pick(n, "color", "#000000") } }
  return canvas(n)
end

-- divider { vertical, thick, color }: a line between two things, across the parent.
function divider(n)
  local thick, vertical = pick(n, "thick", 1), pick(n, "vertical")
  n.bg, n.align_self = pick(n, "color", "#ffffff22"), n.align_self or "stretch"
  if vertical then n.w = thick else n.h = thick end
  return row(n)
end

-- badge { "3", bg, color, size }: a number or a word in a pill. Without text there is nothing.
function badge(n)
  if type(n) ~= "table" then n = { n } end
  if n[1] == nil or n[1] == "" or n[1] == 0 then return nil end
  local size = pick(n, "size", 10)
  local high = math.ceil(size * 1.6)
  n[1] = text { n[1], size = size, weight = pick(n, "weight", 700), color = pick(n, "color", "#ffffff") }
  n.bg, n.h, n.min_w, n.radius = n.bg or "#e64553", n.h or high, n.min_w or high, n.radius or high / 2
  n.pad_x, n.justify = n.pad_x or math.ceil(size * 0.45), n.justify or "center"
  return row(n)
end

-- tabs { items = { "Day", "Week" }, selected = 1, on_select = f(i), w, h, bg, color, active_bg, active_color }
-- The mark of the chosen one slides from one to the other.
function tabs(n)
  local items, selected, choose = pick(n, "items", {}), pick(n, "selected", 1), pick(n, "on_select")
  local size, color, hot = pick(n, "size"), pick(n, "color"), pick(n, "active_color")
  local mark, ms = pick(n, "active_bg", "#ffffff22"), pick(n, "animate", 160)
  n.w, n.h, n.radius = n.w or #items * 80, n.h or 28, n.radius or 8
  local each, radius = (n.w - 4) / math.max(#items, 1), math.max(n.radius - 2, 0)
  local all = { w = n.w - 4, h = n.h - 4 }
  for i, item in ipairs(items) do
    all[i] = button { key = i, w = each, h = n.h - 4, radius = radius, on_click = choose and function() choose(i) end,
      type(item) == "table" and item or text { item, size = size, color = i == selected and hot or color, animate = ms } }
  end
  n.bg, n.pad = n.bg or "#ffffff11", 2
  n[1], n[2] = row { w = each, h = n.h - 4, radius = radius, bg = mark, x = (selected - 1) * each, animate = ms }, row(all)
  return stack(n)
end

-- calendar { year, month, today = { year, month, day }, on_pick = f(day), cell, days, color, weak, active_bg, active_color }
-- One month, by weeks that start on Monday; with `sunday`, on Sunday.
function calendar(n)
  local year, month, now = pick(n, "year"), pick(n, "month"), pick(n, "today", time.date())
  year, month = year or now.year, month or now.month
  local cell, choose, sunday = pick(n, "cell", 28), pick(n, "on_pick"), pick(n, "sunday")
  local color, weak, size = pick(n, "color"), pick(n, "weak", "#ffffff66"), pick(n, "size", 12)
  local mark, hot = pick(n, "active_bg", "#ffffff33"), pick(n, "active_color")
  local names = pick(n, "days", sunday and { "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa" } or { "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" })
  -- At noon, so that a change of hour does not move the day.
  local first = time.date(time.epoch(year, month, 1, 12)).weekday
  local total = time.date(time.epoch(month == 12 and year + 1 or year, month == 12 and 1 or month + 1, 1, 12) - 86400).day
  n.cols, n.w = 7, n.w or cell * 7
  for i = 1, 7 do n[i] = row { w = cell, h = cell, justify = "center", text { names[i], size = size, color = weak } } end
  for _ = 1, sunday and first % 7 or first - 1 do n[#n + 1] = row { w = cell, h = cell } end
  for day = 1, total do
    local on = now.year == year and now.month == month and now.day == day
    n[#n + 1] = row { key = "day-" .. day, w = cell, h = cell, radius = cell / 2, justify = "center", bg = on and mark or nil,
      on_click = choose and function() choose(day) end, cursor = choose and "pointer" or nil,
      text { day, size = size, color = on and hot or color } }
  end
  return grid(n)
end

---------------------------------------------------------------- bus

local effect, outside, release = __inner.effect, __inner.outside, __inner.release

dbus = {}
local PROPS, followed = "org.freedesktop.DBus.Properties", 0
local function send(bus, method, e) effect { op = "call", service = "dbus." .. bus, method = method, args = { e } } end

-- dbus.system(name, path, interface) and dbus.session(...): an object of another program. Nothing is asked until it is
-- used. Without a path it is the name with slashes, which is what most of them use.
local function object(bus, dest, path, iface)
  path = path or "/" .. dest:gsub("%.", "/"):gsub("-", "_")
  local known = {}
  -- call("Method", { arguments, sig = "types" }, f(reply, error)): one value comes alone, several in a list.
  function known.call(member, args, f)
    if type(args) == "function" then args, f = {}, args end
    args = args or {}
    local id
    id = outside(function(all, why, name)
      release(id)
      -- An error that nobody waits for is still seen.
      if not f then return all or effect { op = "error", message = "dbus: " .. dest .. " " .. member .. ": " .. why } end
      if not all then return f(nil, why, name) end
      if #all > 1 then f(all) elseif all[1] == nil then f(true) else f(all[1]) end
    end)
    local values = {}
    for i, v in ipairs(args) do values[i] = v end
    send(bus, "call", { handler = id, dest = dest, path = path, iface = args.interface or iface, member = member, sig = args.sig, args = values, ms = args.ms and __inner.span(args.ms) })
  end
  -- on("Signal", f(...)). "*" hears all of them, with the name first.
  function known.on(member, f)
    local all = member == "*"
    local id = outside(function(kind, name, args)
      if kind ~= "signal" then return end
      if all then f(name, unpack(args)) else f(unpack(args)) end
    end)
    send(bus, "watch", { handler = id, dest = dest, path = path, iface = iface, member = not all and member or nil })
    return { stop = function()
      if not id then return end
      send(bus, "stop", { handler = id })
      release(id)
      id = nil
    end }
  end
  function known.get(name, f) known.call("Get", { iface or dest, name, sig = "ss", interface = PROPS }, f) end
  function known.set(name, value, sig, f)
    known.call("Set", { iface or dest, name, sig and { sig = sig, value = value } or value, sig = "ssv", interface = PROPS }, f)
  end
  function known.at(other, face) return object(bus, dest, other, face or iface) end

  -- `available` and `props` are a service: they are followed while somebody reads them.
  local live
  local function follow()
    if live then return live end
    local ear
    followed = followed + 1
    live = __inner.own {
      name = "dbus " .. dest .. " " .. path .. " " .. followed, loose = true,
      defaults = { available = false, all = {} },
      start = function(self)
        local function put(values)
          local all = {}
          for k, v in pairs(self.all) do all[k] = v end
          for k, v in pairs(values) do all[k] = v; self["." .. k] = v end
          self.all = all
        end
        ear = outside(function(kind, member, args)
          if kind == "owner" then
            self.available = member
            if member then
              known.call("GetAll", { iface or dest, sig = "s", interface = PROPS }, function(all) if all and all ~= true then put(all) end end)
            else
              for k in pairs(self.all) do self["." .. k] = nil end
              self.all = {}
            end
          elseif kind == "signal" and args[1] == (iface or dest) then
            put(args[2] or {})
            for _, name in ipairs(args[3] or {}) do known.get(name, function(v) if v ~= nil then put { [name] = v } end end) end
          end
        end)
        send(bus, "watch", { handler = ear, dest = dest, path = path, iface = PROPS, member = "PropertiesChanged" })
      end,
      stop = function(self)
        send(bus, "stop", { handler = ear })
        release(ear)
        self.available = false
      end,
    }
    return live
  end
  -- props.Name is one of them, and props() all of them in a table.
  known.props = setmetatable({}, {
    __index = function(_, k) return follow()["." .. k] end,
    __call = function() return follow().all end,
    __newindex = function(_, k) error("to change '" .. tostring(k) .. "', use set", 2) end,
  })
  function known.keep() follow().keep() end
  return setmetatable({}, {
    __index = function(_, k) if k == "available" then return follow().available end; return known[k] end,
    __newindex = function(_, k) error("dbus: " .. tostring(k) .. " is read-only", 2) end,
  })
end
function dbus.system(dest, path, interface) return object("system", dest, path, interface) end
function dbus.session(dest, path, interface) return object("session", dest, path, interface) end

local function escape(s) return (tostring(s):gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" })) end
-- "sa{sv}" as { "s", "a{sv}" }.
local function types(sig)
  local out, at = {}, 1
  while at <= #sig do
    local from, depth = at, 0
    while sig:sub(at, at) == "a" do at = at + 1 end
    repeat
      local c = sig:sub(at, at)
      depth = depth + ((c == "(" or c == "{") and 1 or (c == ")" or c == "}") and -1 or 0)
      at = at + 1
    until depth <= 0 or at > #sig
    out[#out + 1] = sig:sub(from, at - 1)
  end
  return out
end

-- dbus.serve { name, path, interface, methods = { Hello = { takes = "s", gives = "s", run = f } }, props = { ... } }:
-- the other way around, other programs ask here. What `run` returns is the answer, and `nil, "why"` an error.
function dbus.serve(spec)
  local bus = spec.bus or "session"
  local path = spec.path or "/" .. spec.name:gsub("%.", "/"):gsub("-", "_")
  local face, methods, props = spec.interface or spec.name, spec.methods or {}, {}
  for k, v in pairs(spec.props or {}) do props[k] = v end
  local now = state { owned = false }
  local function introspect()
    local out = { '<node><interface name="' .. escape(face) .. '">' }
    for name, m in pairs(methods) do
      out[#out + 1] = '<method name="' .. escape(name) .. '">'
      if type(m) == "table" then
        for _, t in ipairs(types(m.takes or "")) do out[#out + 1] = '<arg direction="in" type="' .. escape(t) .. '"/>' end
        for _, t in ipairs(types(m.gives or "")) do out[#out + 1] = '<arg direction="out" type="' .. escape(t) .. '"/>' end
      end
      out[#out + 1] = "</method>"
    end
    return table.concat(out) .. "</interface></node>"
  end
  local id
  id = outside(function(kind, member, args, from, token)
    if kind == "name" then now.owned = member; return end
    if kind ~= "call" then return end
    local function answer(sig, ...) send(bus, "answer", { token = token, sig = sig, args = { ... } }) end
    local function refuse(why, name) send(bus, "answer", { token = token, error = name or "org.freedesktop.DBus.Error.Failed", why = tostring(why) }) end
    local m = methods[member]
    if from == "org.freedesktop.DBus.Introspectable" then return answer("s", introspect()) end
    if from == PROPS then
      if member == "GetAll" then return answer("a{sv}", props) end
      if member == "Get" and props[args[2]] ~= nil then return answer("v", props[args[2]]) end
      return refuse("it cannot be read or changed", "org.freedesktop.DBus.Error.InvalidArgs")
    end
    if not m or from ~= "" and from ~= face then return refuse("there is no " .. member, "org.freedesktop.DBus.Error.UnknownMethod") end
    local run, takes = m, nil
    if type(m) == "table" then run, takes = m.run, m.takes end
    if takes and #args ~= #types(takes) then return refuse(member .. " expects " .. takes, "org.freedesktop.DBus.Error.InvalidArgs") end
    local out = { pcall(run, unpack(args)) }
    if not out[1] then
      effect { op = "error", message = tostring(out[2]) }
      return refuse(out[2])
    end
    if out[2] == nil and out[3] ~= nil then return refuse(out[3]) end
    answer(type(m) == "table" and m.gives or nil, unpack(out, 2))
  end)
  send(bus, "serve", { handler = id, name = spec.name, path = path })
  local self = {}
  function self.emit(member, args)
    args = args or {}
    local values = {}
    for i, v in ipairs(args) do values[i] = v end
    send(bus, "emit", { path = path, iface = face, member = member, sig = args.sig, args = values })
  end
  -- change { Name = value }: a new value, that whoever follows it hears about.
  function self.change(values)
    for k, v in pairs(values) do props[k] = v end
    send(bus, "emit", { path = path, iface = PROPS, member = "PropertiesChanged", sig = "sa{sv}as", args = { face, values, {} } })
  end
  function self.stop()
    if not id then return end
    send(bus, "stop", { handler = id })
    release(id)
    id, now.owned = nil, false
  end
  return setmetatable({}, { __index = function(_, k) if k == "owned" then return now.owned end; return self[k] end })
end

---------------------------------------------------------------- web

http = {}

-- A value inside the options that curl reads: it goes through its input, so no other program sees it in the list of
-- processes, where the arguments are.
local function quoted(v)
  v = tostring(v)
  if v:find("%z") then error("http: a zero inside a text", 0) end
  return '"' .. v:gsub('[\\"\n\r\t]', { ["\\"] = "\\\\", ['"'] = '\\"', ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }) .. '"'
end
local function hexed(c) return string.format("%%%02X", c:byte()) end
-- http.escape("a b&c") for what goes inside an address.
function http.escape(s) return (tostring(s):gsub("[^%w%-._~]", hexed)) end
-- http.query { q = "a b", n = 2 }: "n=2&q=a%20b", in order.
function http.query(t)
  local names, out = {}, {}
  for k in pairs(t) do names[#names + 1] = tostring(k) end
  table.sort(names)
  for _, k in ipairs(names) do out[#out + 1] = http.escape(k) .. "=" .. http.escape(t[k]) end
  return table.concat(out, "&")
end

-- The headers come before the body, one block for each redirection; the last one is the good one.
local function split(out, size)
  local headers = {}
  for line in out:sub(1, size):gmatch("([^\r\n]*)\r?\n") do
    if line:find("^HTTP/") then headers = {} end
    local k, v = line:match("^([^:]+):%s*(.-)%s*$")
    if k then headers[k:lower()] = headers[k:lower()] and headers[k:lower()] .. ", " .. v or v end
  end
  return headers, out:sub(size + 1)
end

-- `json` is read only if somebody asks for it.
local lazy = { __index = function(r, k)
  if k ~= "json" then return nil end
  local v = json.decode(rawget(r, "text") or "")
  rawset(r, "json", v)
  return v
end }

-- http.request { url, method, headers, query, json, form, body, timeout, save, on_line, run = f(reply) }
-- `reply` has ok, status, text, json, headers and error. Returns something with stop().
function http.request(spec)
  local url = spec.url
  if type(url) ~= "string" or not url:find("^https?://[^%s%c]+$") then error("http: '" .. tostring(url) .. "' is not an address: it starts with http:// or https://", 2) end
  if spec.query then url = url .. (url:find("?", 1, true) and "&" or "?") .. http.query(spec.query) end
  local headers = {}
  for k, v in pairs(spec.headers or {}) do headers[k] = tostring(v) end
  local body = spec.body
  local function default(name, value)
    for k in pairs(headers) do if k:lower() == name:lower() then return end end
    headers[name] = value
  end
  if spec.json ~= nil then
    body = json.encode(spec.json)
    default("Content-Type", "application/json")
  elseif spec.form then body = http.query(spec.form) end
  local options = { "url = " .. quoted(url) }
  if spec.method then options[#options + 1] = "request = " .. quoted(spec.method:upper()) end
  if body then
    if not spec.json and not spec.form then default("Content-Type", "application/octet-stream") end
    options[#options + 1] = "data-raw = " .. quoted(body)
  end
  for k, v in pairs(headers) do
    if (k .. v):find("[\r\n]") then error("http: a header has a line break", 2) end
    options[#options + 1] = "header = " .. quoted(v == "" and k .. ";" or k .. ": " .. v)
  end
  local seconds = spec.timeout and __inner.span(spec.timeout) / 1000 or not spec.on_line and 30 or nil
  local cmd = { "curl", "-q", "--config", "-", "--silent", "--show-error", "--globoff", "--compressed", "--suppress-connect-headers",
    "--proto", "=http,https", "--proto-redir", "=http,https", "--connect-timeout", "15", "--write-out", "%{stderr}\n%{http_code} %{size_header}" }
  local function option(...) for _, v in ipairs { ... } do cmd[#cmd + 1] = v end end
  -- `follow` is for the ones that are only allowed some addresses: each one is looked at before going there.
  if not spec.follow then option("--location", "--max-redirs", "10") end
  if seconds then option("--max-time", string.format("%.3f", seconds)) end
  if spec.save then option("--output", spec.save, "--create-dirs") end
  if spec.on_line then option("--no-buffer") else option("--dump-header", "-") end
  local job
  job = spawn { cmd = cmd, input = table.concat(options, "\n"), on_line = spec.on_line, on_exit = function(out, code, err)
    local notes, status, size = (err or ""):match("^(.-)\n?(%d+) (%d+)%s*$")
    local reply = setmetatable({ status = tonumber(status) or 0, headers = {}, text = "" }, lazy)
    if not spec.on_line then reply.headers, reply.text = split(out, tonumber(size) or 0) end
    if code ~= 0 then
      reply.error = code == 127 and "curl is not installed" or (notes or err or ""):gsub("^curl: %(%d+%) ", ""):gsub("%s+$", "")
      if reply.error == "" then reply.error = "curl ended with " .. tostring(code) end
    elseif reply.status >= 400 then reply.error = "the server answered " .. reply.status end
    reply.ok = code == 0 and reply.status >= 200 and reply.status < 300
    if spec.follow and code == 0 and reply.status >= 300 and reply.status < 400 and reply.headers.location then return spec.follow(reply, job) end
    if spec.run and not job.stopped then spec.run(reply) end
  end }
  return { stop = function() job.stopped = true; job:signal() end }
end

local function short(method, url, options, f)
  if type(options) == "function" then options, f = {}, options end
  local spec = {}
  for k, v in pairs(options or {}) do spec[k] = v end
  spec.url, spec.run = url, f or spec.run
  spec.method = spec.method or method
  return http.request(spec)
end
-- http.get(url, options, f(reply)), and the same with post, put, patch and delete. The options are the ones of request.
function http.get(url, options, f) return short(nil, url, options, f) end
function http.post(url, options, f) return short("POST", url, options, f) end
function http.put(url, options, f) return short("PUT", url, options, f) end
function http.patch(url, options, f) return short("PATCH", url, options, f) end
function http.delete(url, options, f) return short("DELETE", url, options, f) end

-- http.file(url): the path of a file that is brought once, or nil until it is here. In a view it appears by itself.
local files = state {}
local function named(url)
  local a, b = 5381, 52711
  for i = 1, #url do
    local c = url:byte(i)
    a, b = (a * 33 + c) % 4294967296, (b * 31 + c) % 4294967296
  end
  return string.format("%08x%08x", a, b) .. (url:match("^[^?#]*(%.%w%w%w?%w?)$") or url:match("^[^?#]*(%.%w%w%w?%w?)[?#]") or "")
end
function http.file(url)
  if not url or url == "" then return end
  local path = files[url]
  if path == nil then
    path = paths.cache .. "/http/" .. named(url)
    if __read(path) then files[url] = path; return path end
    files[url] = false
    http.get(url, { save = path .. ".part" }, function(r)
      if not r.ok then return end
      exec({ "mv", "-f", path .. ".part", path }, function(_, code) if code == 0 then files[url] = path end end)
    end)
    return nil
  end
  return path or nil
end
