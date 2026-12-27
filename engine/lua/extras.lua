-- What is not loaded unless the config names it: `colors` and `widgets` go apart, and one that uses neither
-- does not pay for them. The names are found by tools/embed.py.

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
