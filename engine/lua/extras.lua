-- What is not loaded unless the config names it: each piece goes apart, and one that uses none does not pay for
-- them. The names are found by tools/embed.py.

---------------------------------------------------------------- colors

local named, all_named = state {}

-- Red, green, blue and opacity, from 0 to 255, of a color written in any of the ways a node accepts.
local function parts_of(c, depth)
  -- Worked out from the others, each time.
  if type(c) == "function" then c = c() end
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
-- it changes the ones it brings, and the windows are painted again without running their views. A number is a measure:
-- `gap = 8` for `gap = "gap"`.
function theme(t)
  if t then
    for k, v in pairs(t) do named[k] = v end
    -- All of them: one may be the name of another that has just changed.
    __theme = {}
    for k, v in pairs(all_named) do __theme[k] = type(v) == "number" and v or join(parts_of(v)) end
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
__inner.parts_of, __inner.join = parts_of, join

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

---------------------------------------------------------------- look

-- The names that everything ready-made uses: the pieces of the kit, and the plugins, that do not know the config they
-- go in. A theme that gives only some of them gets the others worked out from those.
local parts_of, join = __inner.parts_of, __inner.join
local function light(c)
  local r, g, b = parts_of(c)
  local function line(v) v = v / 255; return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
  return 0.2126 * line(r) + 0.7152 * line(g) + 0.0722 * line(b)
end
-- How much two colors can be told apart, from 1 to 21. A text needs 4.5.
function contrast(a, b)
  a, b = light(a), light(b)
  if a < b then a, b = b, a end
  return (a + 0.05) / (b + 0.05)
end
local function over(name) return function() return contrast(name, "#ffffff") > contrast(name, "#111111") and "#ffffff" or "#111111" end end
local function between(a, b, k) return function() return mix(a, b, k) end end
theme {
  bg = "#111318", surface = between("bg", "ink", 0.05), raised = between("surface", "ink", 0.08), ink = "#e2e2e9",
  muted = between("ink", "surface", 0.35), line = between("surface", "ink", 0.15),
  accent = "#adc6ff", on_accent = over("accent"), soft = between("surface", "accent", 0.25), on_soft = "ink",
  danger = "#ffb4ab", on_danger = over("danger"), warning = "#f0c062", success = "#8fd79b", shadow = "#00000066",
  radius_s = 6, radius = 12, radius_l = 20, gap_s = 4, gap = 8, gap_l = 16, size_s = 11, size = 13, size_l = 17,
}

---------------- a theme from one color

local function cbrt(v) return v < 0 and -((-v) ^ (1 / 3)) or v ^ (1 / 3) end
local function line(v) v = v / 255; return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
local function curve(v) return (v <= 0.0031308 and v * 12.92 or 1.055 * v ^ (1 / 2.4) - 0.055) * 255 end
-- OKLCH: lightness, how vivid it is and its hue. Two colors with the same lightness look just as light.
local function lch(c)
  local r, g, b = parts_of(c)
  r, g, b = line(r), line(g), line(b)
  local l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
  local m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
  local s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
  local x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
  local y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
  return 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, math.sqrt(x * x + y * y), math.atan2(y, x)
end
local function rgb(L, C, h)
  local x, y = C * math.cos(h), C * math.sin(h)
  local l, m, s = L + 0.3963377774 * x + 0.2158037573 * y, L - 0.1055613458 * x - 0.0638541728 * y, L - 0.0894841775 * x - 1.2914855480 * y
  l, m, s = l * l * l, m * m * m, s * s * s
  return 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
end
-- The color of a hue with a tone from 0 to 100, which is the L* of CIE. With 50 between two tones, the contrast is
-- always more than 4.5: that is why the tones say what goes with what, and not the color.
local function tone(h, C, t)
  local want = t > 8 and ((t + 16) / 116) ^ 3 or t / 903.3
  if t <= 0 then return "#000000" elseif t >= 100 then return "#ffffff" end
  local low, high = 0, C
  local r, g, b
  -- As vivid as it can be at that lightness.
  for i = 1, 9 do
    local c, L = i == 1 and C or (low + high) / 2, cbrt(want)
    for _ = 1, 4 do
      r, g, b = rgb(L, c, h)
      L = L * cbrt(want / math.max(0.2126 * r + 0.7152 * g + 0.0722 * b, 1e-5))
    end
    r, g, b = rgb(L, c, h)
    if math.min(r, g, b) >= -0.0005 and math.max(r, g, b) <= 1.0005 then
      if i == 1 then break end
      low = c
    else high = c end
  end
  local function fit(v) return curve(v < 0 and 0 or v > 1 and 1 or v) end
  return join(fit(r), fit(g), fit(b), 255)
end

-- The names of Material: they are the ones that matugen's templates use.
local TONES = {
  -- name = { hue, tone in dark, tone in light }
  primary = { "p", 80, 40 }, on_primary = { "p", 20, 100 }, primary_container = { "p", 30, 90 }, on_primary_container = { "p", 90, 10 },
  secondary = { "s", 80, 40 }, on_secondary = { "s", 20, 100 }, secondary_container = { "s", 30, 90 }, on_secondary_container = { "s", 90, 10 },
  tertiary = { "t", 80, 40 }, on_tertiary = { "t", 20, 100 }, tertiary_container = { "t", 30, 90 }, on_tertiary_container = { "t", 90, 10 },
  error = { "e", 80, 40 }, on_error = { "e", 20, 100 }, error_container = { "e", 30, 90 }, on_error_container = { "e", 90, 10 },
  background = { "n", 6, 98 }, on_background = { "n", 90, 10 }, surface = { "n", 6, 98 }, on_surface = { "n", 90, 10 },
  surface_dim = { "n", 6, 87 }, surface_bright = { "n", 24, 98 }, surface_container_lowest = { "n", 4, 100 }, surface_container_low = { "n", 10, 96 },
  surface_container = { "n", 12, 94 }, surface_container_high = { "n", 17, 92 }, surface_container_highest = { "n", 22, 90 },
  surface_variant = { "v", 30, 90 }, on_surface_variant = { "v", 80, 30 }, outline = { "v", 60, 50 }, outline_variant = { "v", 30, 80 },
  inverse_surface = { "n", 90, 20 }, inverse_on_surface = { "n", 20, 95 }, inverse_primary = { "p", 40, 80 }, surface_tint = { "p", 80, 40 },
  shadow = { "n", 0, 0 }, scrim = { "n", 0, 0 }, warning = { "w", 82, 40 }, success = { "g", 80, 40 },
}
local MINE = {
  bg = "surface", surface = "surface_container", raised = "surface_container_highest", ink = "on_surface", muted = "on_surface_variant",
  line = "outline_variant", accent = "primary", on_accent = "on_primary", soft = "primary_container", on_soft = "on_primary_container",
  danger = "error", on_danger = "on_error", warning = "warning", success = "success",
}
local function roles(seed)
  local _, C, h = lch(seed)
  -- A gray gives grays.
  local vivid = C < 0.02 and C or math.min(math.max(C, 0.09), 0.19)
  local hues = {
    p = { h, vivid }, s = { h, vivid / 3 }, t = { h + math.pi / 3, vivid / 1.8 }, n = { h, math.min(vivid / 8, 0.012) }, v = { h, math.min(vivid / 5, 0.022) },
    e = { 0.45, 0.19 }, w = { 1.45, 0.13 }, g = { 2.6, 0.13 },
  }
  local dark, bright = { source_color = join(parts_of(seed)) }, { source_color = join(parts_of(seed)) }
  for name, t in pairs(TONES) do
    local hue = hues[t[1]]
    dark[name], bright[name] = tone(hue[1], hue[2], t[2]), tone(hue[1], hue[2], t[3])
  end
  return dark, bright
end
-- The most vivid of the ones that take up a good part of the image.
local function seed_of(list)
  local best, most = list[1], 0
  for i, c in ipairs(list) do
    local L, C = lch(c)
    local score = C * (1 - (i - 1) / (#list * 1.6)) * (L > 0.25 and L < 0.95 and 1 or 0.4)
    if score > most then best, most = c, score end
  end
  return best
end

---------------- the same theme for the other programs

local function number(c, i) return math.floor(select(i, parts_of(c)) + 0.5) end
local FORMS = {
  hex = function(c) return c end,
  hex_stripped = function(c) return c:sub(2) end,
  rgb = function(c) return ("rgb(%d, %d, %d)"):format(number(c, 1), number(c, 2), number(c, 3)) end,
  rgba = function(c, a) return ("rgba(%d, %d, %d, %s)"):format(number(c, 1), number(c, 2), number(c, 3), a or 1) end,
  red = function(c) return number(c, 1) end, green = function(c) return number(c, 2) end, blue = function(c) return number(c, 3) end,
  hsl = function(c)
    local r, g, b = number(c, 1) / 255, number(c, 2) / 255, number(c, 3) / 255
    local high, low = math.max(r, g, b), math.min(r, g, b)
    local d, l = high - low, (high + low) / 2
    local h = d == 0 and 0 or high == r and (g - b) / d % 6 or high == g and (b - r) / d + 2 or (r - g) / d + 4
    return ("hsl(%d, %d%%, %d%%)"):format(h * 60 + 0.5, (d == 0 and 0 or d / (1 - math.abs(2 * l - 1))) * 100 + 0.5, l * 100 + 0.5)
  end,
}
-- `{{colors.primary.default.hex}}`, with `dark`, `light` or `default`, and `<* for name, value in colors *>`: what
-- matugen understands, except for its conditions.
local function filled(source, p)
  local sets = { dark = p.all.dark, light = p.all.light, default = p.dark and p.all.dark or p.all.light }
  local function value(e, extra)
    local what, filter = e:match("^%s*(.-)%s*|%s*(.-)%s*$")
    what = what or e:match("^%s*(.-)%s*$")
    if what == "image" then return p.image or "" elseif what == "mode" then return p.dark and "dark" or "light" elseif what == "is_dark_mode" then return tostring(p.dark) end
    if extra and extra[what] then return extra[what] end
    local name, set, form = what:match("^colors%.([%w_]+)%.(%w+)%.([%w_]+)$")
    if not name and extra then set, form = what:match("^" .. extra.item .. "%.(%w+)%.([%w_]+)$"); name = set and extra.name end
    local c = sets[set] and sets[set][name]
    if not c or not FORMS[form] then error("a template has '{{" .. e .. "}}', which means nothing here", 0) end
    local alpha
    if filter then
      local f, k = filter:match("^([%w_]+)%s*:%s*(%-?[%d.]+)$")
      k = tonumber(k)
      if f == "set_alpha" then alpha = k
      elseif f == "lighten" then c = lighten(c, k / 100) elseif f == "darken" then c = darken(c, k / 100)
      elseif f == "set_lightness" then local _, C, h = lch(c); c = tone(h, C, k)
      else error("a template uses '| " .. filter .. "', which does not exist here", 0) end
    end
    if alpha and form == "hex" then return c .. ("%02x"):format(math.floor(alpha * 255 + 0.5)) end
    return tostring(FORMS[form](c, alpha))
  end
  source = source:gsub("<%*%s*for%s+([%w_]+)%s*,%s*([%w_]+)%s+in%s+colors%s*%*>\n?(.-)<%*%s*endfor%s*%*>\n?", function(key, item, body)
    local names, out = {}, {}
    for name in pairs(sets.default) do names[#names + 1] = name end
    table.sort(names)
    for i, name in ipairs(names) do out[i] = body:gsub("{{(.-)}}", function(e) return value(e, { [key] = name, item = item, name = name }) end) end
    return table.concat(out)
  end)
  return (source:gsub("{{(.-)}}", function(e) return value(e) end))
end

local function each(line) return "<* for name, value in colors *>\n" .. line .. "\n<* endfor *>\n" end
local GTK = {}
for line in ([[accent_color primary|accent_bg_color primary|accent_fg_color on_primary|window_bg_color surface|window_fg_color on_surface
view_bg_color surface_container_low|view_fg_color on_surface|headerbar_bg_color surface_container|headerbar_fg_color on_surface
card_bg_color surface_container|card_fg_color on_surface|popover_bg_color surface_container_high|popover_fg_color on_surface
dialog_bg_color surface_container_high|dialog_fg_color on_surface|sidebar_bg_color surface_container|sidebar_fg_color on_surface
destructive_color error|destructive_bg_color error|destructive_fg_color on_error|error_color error|warning_color warning|success_color success
theme_bg_color surface|theme_fg_color on_surface|theme_base_color surface_container_low|theme_text_color on_surface
theme_selected_bg_color primary|theme_selected_fg_color on_primary]]):gmatch("[^|\n]+") do
  local name, role = line:match("^(%S+) (%S+)$")
  GTK[#GTK + 1] = "@define-color " .. name .. " {{colors." .. role .. ".default.hex}};"
end
local function c(role) return "{{colors." .. role .. ".default.hex}}" end
-- Each one is a file of its own, that the program's config has to include: nobody's file is written over.
local READY = {
  gtk = { { "~/.config/gtk-3.0/bloodshell.css", table.concat(GTK, "\n") .. "\n" }, { "~/.config/gtk-4.0/bloodshell.css", table.concat(GTK, "\n") .. "\n" } },
  kitty = { { "~/.config/kitty/bloodshell.conf", table.concat({
    "foreground " .. c "on_surface", "background " .. c "surface", "cursor " .. c "primary", "cursor_text_color " .. c "on_primary",
    "selection_background " .. c "primary_container", "selection_foreground " .. c "on_primary_container", "url_color " .. c "tertiary",
    "active_tab_background " .. c "primary", "active_tab_foreground " .. c "on_primary", "inactive_tab_background " .. c "surface_container",
    "inactive_tab_foreground " .. c "on_surface_variant", "color0 " .. c "surface_container_high", "color8 " .. c "outline",
    "color1 " .. c "error", "color9 " .. c "error", "color2 " .. c "success", "color10 " .. c "success", "color3 " .. c "warning", "color11 " .. c "warning",
    "color4 " .. c "primary", "color12 " .. c "primary", "color5 " .. c "tertiary", "color13 " .. c "tertiary", "color6 " .. c "secondary",
    "color14 " .. c "secondary", "color7 " .. c "on_surface_variant", "color15 " .. c "on_surface" }, "\n") .. "\n" } },
  hyprland = { { "~/.config/hypr/bloodshell.conf", each "${{name}} = rgb({{value.default.hex_stripped}})" },
    { "~/.config/hypr/bloodshell.lua", "return {\n" .. each '  {{name}} = "rgb({{value.default.hex_stripped}})",' .. "}\n" } },
  sway = { { "~/.config/sway/bloodshell", each "set ${{name}} {{value.default.hex}}" } },
  css = { { "~/.config/bloodshell/colors.css", ":root {\n" .. each "  --{{name}}: {{value.default.hex}};" .. "}\n" } },
}
local function home(path) return (path:gsub("^~", env.HOME or "~")) end
local function store(to, source, p, run)
  local ok, text = pcall(filled, source, p)
  if not ok then return __inner.effect { op = "error", message = "palette: " .. to .. ": " .. text } end
  file.read(home(to), function(before)
    if before == text then return end
    file.write(home(to), text)
    if run then exec(run) end
  end)
end
local function export(p)
  for _, w in ipairs(p.write or {}) do
    if type(w) == "string" then
      if not READY[w] then
        local known = {}
        for k in pairs(READY) do known[#known + 1] = k end
        table.sort(known)
        error("palette: there is no '" .. w .. "': it is one of " .. table.concat(known, ", ") .. ", or { from = file, to = file }", 0)
      end
      for _, f in ipairs(READY[w]) do store(f[1], f[2], p) end
    else
      local from = home(w.from)
      if from:sub(1, 1) ~= "/" then from = paths.config .. "/" .. from end
      file.read(from, function(source)
        if source then store(w.to, source, p, w.run) else __inner.effect { op = "error", message = "palette: there is no file '" .. from .. "'" } end
      end)
    end
  end
end

-- palette { image = "wall.jpg", dark = true, write = { "gtk", "kitty" } }, or with `seed = "#8839ef"`: the whole theme
-- from one color. Called again it changes only what it is told. `palette.dark`, `palette.colors` and the rest can be read.
local current, turn = state { dark = true }, 0
palette = setmetatable({}, { __index = function(_, k) return current[k] end, __newindex = function() error("palette { ... } is a function", 2) end,
  __call = function(_, spec)
    for k in pairs(spec) do if k ~= "image" and k ~= "seed" and k ~= "dark" and k ~= "write" and k ~= "on_change" then error("palette: `" .. tostring(k) .. "` does not exist", 2) end end
    if spec.image then current.image = home(spec.image) end
    for _, k in ipairs { "write", "on_change", "dark" } do if spec[k] ~= nil then current[k] = spec[k] end end
    turn = turn + 1
    local mine = turn
    local function apply(seed)
      if mine ~= turn then return end
      if seed ~= current.seed or not current.all then
        local dark, bright = roles(seed)
        current.seed, current.all = seed, { dark = dark, light = bright }
      end
      local now = current.dark and current.all.dark or current.all.light
      current.colors = now
      local named = {}
      for name, role in pairs(MINE) do named[name] = now[role] end
      named.shadow = current.dark and "#00000080" or "#00000033"
      theme(named)
      export(current)
      if current.on_change then current.on_change(current) end
    end
    if spec.seed then return apply(join(parts_of(spec.seed))) end
    if spec.image then
      return image_colors(current.image, 12, function(list)
        if #list == 0 then return __inner.effect { op = "error", message = "palette: '" .. current.image .. "' cannot be read as an image" } end
        apply(seed_of(list))
      end)
    end
    if current.seed then apply(current.seed) end
  end })

---------------------------------------------------------------- kit

-- Pieces that are already finished, with the colors and the measures of the theme. They are nodes like the rest: any
-- property that is given wins over the ready one.
local function pick(n, k, default)
  local v = n[k]
  n[k] = nil
  if v == nil then return default end
  return v
end
local function fill(n, t) for k, v in pairs(t) do if n[k] == nil then n[k] = v end end; return n end
local function dressed(n)
  if n.style then __inner.dress(n) end
  return n
end
-- Its children, without the gaps that an `and` leaves.
local function inside(n)
  local top, out = 0, {}
  for k in pairs(n) do if type(k) == "number" and k > top then top = k end end
  for i = 1, top do
    if n[i] then out[#out + 1] = n[i] end
    n[i] = nil
  end
  return out
end
-- A letter of an icon font, a file, or a node.
local function sign(i, color, size)
  if i == nil or i == "" or type(i) == "table" then return i ~= "" and i or nil end
  if i:sub(1, 1) == "/" then return image { src = i, w = size, h = size } end
  return icon { i, size = size, color = color }
end

-- card { title, icon, side, ... }: a box for a group of things. `side` goes at the end of the title.
function card(n)
  n = dressed(n)
  local title, mark, side, all = pick(n, "title"), pick(n, "icon"), pick(n, "side"), inside(n)
  if title or mark or side then
    n[1] = row { gap = "gap", align = "center", sign(mark, "accent", 16), text { title or "", size = "size", weight = 700, color = "ink", grow = 1 }, side }
  end
  for _, child in ipairs(all) do n[#n + 1] = child end
  if n.on_click then fill(n, { hover_bg = "raised", cursor = "pointer", animate = 120 }) end
  return col(fill(n, { bg = "surface", radius = "radius", pad = "gap_l", gap = "gap" }))
end

-- action { "Save", icon, kind = "accent" | "soft" | "danger" | "plain", busy, disabled, on_click }
local KINDS = { accent = { "accent", "on_accent" }, soft = { "raised", "ink" }, danger = { "danger", "on_danger" }, plain = { "transparent", "accent" } }
function action(n)
  n = dressed(n)
  local kind = pick(n, "kind", "soft")
  local look = KINDS[kind] or error("the `kind` of an action is accent, soft, danger or plain, not '" .. tostring(kind) .. "'", 2)
  local label, mark, busy, off = pick(n, "text", n[1]), pick(n, "icon"), pick(n, "busy"), pick(n, "disabled")
  local color = pick(n, "color", look[2])
  if type(n[1]) ~= "table" then n[1] = nil end
  if type(label) == "table" then label = nil end
  local all = inside(n)
  n[1] = busy and spinner { size = 14, color = color } or sign(mark, color, 14)
  n[#n + 1] = label and text { label, size = "size", weight = 600, color = color } or nil
  for _, child in ipairs(all) do n[#n + 1] = child end
  if off or busy then n.on_click, n.opacity, n.cursor = nil, n.opacity or off and 0.45 or nil, "default" end
  if n.on_click then fill(n, { hover_bg = kind == "plain" and "raised" or mix(look[1], look[2], 0.1), press_bg = mix(kind == "plain" and "raised" or look[1], look[2], 0.2) }) end
  return button(fill(n, { h = 32, pad_x = 14, radius = "radius", gap = 6, bg = look[1], animate = 100 }))
end

-- chip { "21°", icon, on, on_click }: what goes in a bar.
function chip(n)
  if type(n) ~= "table" then n = { n } end
  n = dressed(n)
  local label, mark, on = pick(n, "text"), pick(n, "icon"), pick(n, "on")
  local color = pick(n, "color", on and "on_soft" or "ink")
  local all = inside(n)
  n[1] = sign(mark, color, 14)
  if label ~= nil then table.insert(all, 1, label) end
  for _, child in ipairs(all) do
    n[#n + 1] = type(child) == "table" and child or child ~= "" and child and text { tostring(child), size = "size", color = color } or nil
  end
  if n.on_click then fill(n, { hover_bg = "raised", cursor = "pointer" }) end
  return row(fill(n, { h = 24, pad_x = "gap", gap = 6, radius = "radius_s", align = "center", bg = on and "soft" or nil, animate = 100 }))
end

-- tile { "Wi-Fi", detail = "home", icon, on, on_click, on_more }: a big button that is on or off.
function tile(n)
  n = dressed(n)
  local label, detail, mark, on, more = pick(n, "text", n[1]), pick(n, "detail"), pick(n, "icon"), pick(n, "on"), pick(n, "on_more")
  if type(n[1]) ~= "table" then n[1] = nil end
  if type(label) == "table" then label = nil end
  local color = pick(n, "color", on and "on_accent" or "ink")
  local all = inside(n)
  n[1] = sign(mark, color, 18)
  n[#n + 1] = col { grow = 1, w = 0, justify = "center", label and text { label, size = "size", weight = 600, color = color } or nil,
    detail and detail ~= "" and text { detail, size = "size_s", color = on and "on_accent/75" or "muted" } or nil }
  for _, child in ipairs(all) do n[#n + 1] = child end
  if more then n[#n + 1] = button { w = 24, h = 24, radius = 12, hover_bg = color .. "/15", on_click = more, text { "›", size = 16, color = color } } end
  if n.on_click then fill(n, { hover_bg = on and mix("accent", "on_accent", 0.1) or mix("raised", "ink", 0.08), cursor = "pointer" }) end
  return row(fill(n, { h = 52, pad_x = 14, gap = 12, radius = "radius_l", align = "center", bg = on and "accent" or "raised", animate = 140 }))
end

local function entry(n, high)
  n = dressed(n)
  local label, help, wrong, wide, grow, key = pick(n, "label"), pick(n, "help"), pick(n, "error"), pick(n, "w"), pick(n, "grow"), n.key
  if wrong == "" then wrong = nil end
  n.w_frac = 1
  local box = input(fill(n, { h = high, pad_x = 10, bg = "bg", radius = "radius_s", border = wrong and "danger" or "line", hover_border = "muted",
    color = "ink", size = "size", placeholder_color = "muted", selection_color = "accent/40", cursor = "text" }))
  return col { key = key and key .. "-field", gap = "gap_s", w = wide, grow = grow, align = "stretch",
    label and text { label, size = "size_s", weight = 600, color = "muted" } or nil, box,
    (wrong or help) and text { wrong or help, size = "size_s", lines = 3, color = wrong and "danger" or "muted" } or nil }
end
-- field { label, help, error, ... } and textarea { lines, ... }: an `input` with its label.
function field(n) return entry(n, 34) end
function textarea(n)
  n.multiline = true
  return entry(fill(n, { lines = 4, pad_y = 8 }))
end

-- setting { "Night light", help, control }: what it is on one side, and what changes it on the other.
function setting(n)
  n = dressed(n)
  local label, help = pick(n, "text"), pick(n, "help")
  if label == nil and type(n[1]) ~= "table" then label = table.remove(n, 1) end
  local all = inside(n)
  n[1] = col { grow = 1, w = 0, text { label or "", size = "size", color = "ink" }, help and text { help, size = "size_s", lines = 3, color = "muted" } or nil }
  for _, child in ipairs(all) do n[#n + 1] = child end
  return row(fill(n, { min_h = 36, gap = "gap_l", align = "center" }))
end

-- choices { options = { "a", { "b", "Another" } }, value, on_choose = f(value) }: one of a few.
function choices(n)
  n = dressed(n)
  local options, value, choose = pick(n, "options", {}), pick(n, "value"), pick(n, "on_choose")
  for i, o in ipairs(options) do
    local v, label = o, o
    if type(o) == "table" then v, label = o[1], o[2] or o[1] end
    local on = v == value
    n[i] = button { key = tostring(v), h = 28, pad_x = 12, radius = 14, bg = on and "accent" or "raised", hover_bg = not on and mix("raised", "ink", 0.1) or nil, animate = 120,
      on_click = choose and function() choose(v) end, text { label, size = "size", weight = on and 600 or 400, color = on and "on_accent" or "ink" } }
  end
  return row(fill(n, { gap = 6, wrap = true }))
end

---------------- windows

local function call(v, ...) if type(v) == "function" then return v(...) end; return v end

-- menu { name, anchor_to, visible, items, on_close }: a `popup` with a list, that the arrows go through too. Each item is
-- { "Label", icon, detail, on, danger, disabled, stay, on_click }, "-" for a line, or a node.
function menu(spec)
  local items, at = pick(spec, "items", {}), state { on = 0 }
  local function run(item)
    if type(item) ~= "table" or item.t or item.disabled or not item.on_click then return end
    if not item.stay and spec.on_close then spec.on_close() end
    item.on_click()
  end
  local visible = spec.visible
  spec.visible = function(m)
    local open = visible == nil or call(visible, m)
    if not open then at.on = 0 end
    return open
  end
  local head = pick(spec, "head")
  spec.view = function(m)
    local n = { bg = "surface", radius = "radius", pad = 6, gap = 2, border = "line", align = "stretch", min_w = 160 }
    if head then n[1] = call(head, m) end
    for i, item in ipairs(call(items, m)) do
      local out = item
      if item == "-" then out = row { h = 9, align = "center", pad_x = 6, row { h = 1, grow = 1, bg = "line" } }
      elseif type(item) ~= "table" then out = row { pad_x = 10, h = 26, align = "center", text { item, size = "size_s", weight = 700, color = "muted" } }
      elseif not item.t then
        local color = item.danger and "danger" or "ink"
        out = row { h = 32, pad_x = 10, gap = 10, radius = "radius_s", align = "center", bg = at.on == i and "raised" or nil, opacity = item.disabled and 0.45 or nil,
          hover_bg = not item.disabled and item.on_click and "raised" or nil, cursor = item.on_click and "pointer" or nil, on_click = function() run(item) end,
          sign(item.icon, color, 15), text { item[1] or "", size = "size", color = color, grow = 1 },
          item.detail and text { item.detail, size = "size_s", color = "muted" } or nil,
          item.on ~= nil and text { item.on and "✓" or " ", w = 14, size = "size", color = "accent" } or nil }
      end
      n[#n + 1] = out
    end
    return col(n)
  end
  local other = spec.on_key
  spec.on_key = function(key, typed)
    local list = call(items)
    if key == "Escape" then if spec.on_close then spec.on_close() end
    elseif key == "Down" or key == "Up" then
      local step, i = key == "Down" and 1 or -1, at.on
      for _ = 1, #list do
        i = (i + step - (i == 0 and step == -1 and -1 or 0) - 1) % #list + 1
        if type(list[i]) == "table" and list[i].on_click and not list[i].disabled then at.on = i; break end
      end
    elseif key == "Return" and at.on > 0 then run(list[at.on])
    elseif other then other(key, typed) end
  end
  return popup(fill(spec, { keyboard = true, offset = 6 }))
end

-- dialog { name, title, text, view, actions = { { "Delete", kind = "danger", on_click = f } }, visible, on_close }: a
-- question over everything else. The last action is the one of Enter.
function dialog(spec)
  local title, words, view, actions, wide = pick(spec, "title"), pick(spec, "text"), spec.view, pick(spec, "actions", {}), pick(spec, "width", 360)
  local function close() if spec.on_close then spec.on_close() end end
  local function run(a) if not a.stay then close() end; if a.on_click then a.on_click() end end
  spec.view = function(m)
    local buttons = { gap = "gap", justify = "end" }
    for i, a in ipairs(call(actions, m)) do
      buttons[i] = action { a[1], icon = a.icon, kind = a.kind or "plain", disabled = a.disabled, on_click = function() run(a) end }
    end
    local head, body = call(title, m), call(words, m)
    return row { w_frac = 1, h_frac = 1, align = "center", justify = "center", bg = "#00000073", on_click = close,
      col { w = wide, pad = 20, gap = "gap_l", radius = "radius_l", bg = "surface", align = "stretch", on_click = function() end, cursor = "default",
        enter = { opacity = 0, y = 12 }, animate = 160,
        head and text { head, size = "size_l", weight = 700, color = "ink", lines = 3 } or nil,
        body and text { body, size = "size", lines = 12, color = "muted" } or nil,
        view and view(m) or nil, #buttons > 0 and row(buttons) or nil } }
  end
  local other = spec.on_key
  spec.on_key = function(key, typed)
    if key == "Escape" then return close() end
    local list = call(actions)
    if key == "Return" and #list > 0 and not list[#list].disabled then return run(list[#list]) end
    if other then other(key, typed) end
  end
  return overlay(fill(spec, { anchor = { "top", "bottom", "left", "right" }, keyboard = "exclusive" }))
end

---------------------------------------------------------------- tip

local tip = state { key = "", text = "", open = false }
local waiting
popup { name = "tooltip", offset = 6, anchor_to = function() return tip.key end, visible = function() return tip.open end, view = function()
  return row { bg = "raised", radius = "radius_s", border = "line", pad_x = 8, pad_y = 4, max_w = 320, text { tip.text, size = "size_s", color = "ink", lines = 6 } }
end }
-- tooltip { "What it is", node }: some words that appear when the pointer stays on it.
function tooltip(n)
  local words = table.remove(n, 1)
  if type(words) ~= "string" and type(words) ~= "number" then error('tooltip { "words", node }', 2) end
  n.key = n.key or "tip:" .. words
  local other = n.on_hover
  n.on_hover = function(on)
    if waiting then waiting:stop(); waiting = nil end
    if on then
      waiting = timer(tip.open and 60 or 500, function() waiting = nil; tip.key, tip.text, tip.open = n.key, tostring(words), true end)
    else tip.open = false end
    if other then other(on) end
  end
  return row(n)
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

local function short(ask, method, url, options, f)
  if type(options) == "function" then options, f = {}, options end
  local spec = {}
  for k, v in pairs(options or {}) do spec[k] = v end
  spec.url, spec.run = url, f or spec.run
  spec.method = spec.method or method
  return ask(spec)
end
__inner.short = short
-- http.get(url, options, f(reply)), and the same with post, put, patch and delete. The options are the ones of request.
function http.get(url, options, f) return short(http.request, nil, url, options, f) end
function http.post(url, options, f) return short(http.request, "POST", url, options, f) end
function http.put(url, options, f) return short(http.request, "PUT", url, options, f) end
function http.patch(url, options, f) return short(http.request, "PATCH", url, options, f) end
function http.delete(url, options, f) return short(http.request, "DELETE", url, options, f) end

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


---------------------------------------------------------------- host

-- Plugins: folders with a plugin.lua, that somebody else wrote. Each one runs with its own globals, sees only what its
-- `needs` say, and if it fails it is the only one that goes away.
local inner, effect = __inner, __inner.effect
-- What there was before the config: it can have globals with the same names.
local base = {}
for k, v in pairs(_G) do base[k] = v end
local order, by_id, given = {}, {}, {}
-- What was chosen in the settings: { ["ana/weather"] = { off = true, set = { city = "x" } } }.
local stored = persist(paths.state .. "/plugins.json", {})
local shelf = state { list = {}, slots = {} }

local function set_of(...) local out = {}; for _, k in ipairs { ... } do out[k] = true end; return out end
local function copy(t) local out = {}; for k, v in pairs(t) do out[k] = v end; return out end
local function names(list) return type(list) == "table" and list or list and { list } or {} end

---------------- what it can do

local SERVICES = set_of("wm", "hypr", "sway", "system", "brightness", "audio", "apps", "battery", "power", "media", "notifications",
  "bluetooth", "tray", "polkit", "network", "clipboard", "windows", "lock", "session", "keyboard", "gpu")
local FREE = set_of("state", "component", "remember", "watch", "row", "col", "stack", "grid", "scroll", "text", "image", "graph", "input",
  "canvas", "spacer", "bar_layout", "button", "icon", "meter", "slider", "switch", "list", "ring", "bars", "spinner", "tabs", "badge",
  "divider", "corner", "calendar", "card", "tile", "chip", "action", "setting", "choices", "tooltip", "textarea", "field", "contrast", "preview", "mix", "lighten", "darken",
  "monitors", "timer", "animate", "idle", "idle_inhibit", "image_size", "slot", "contributions", "print", "pcall", "xpcall", "error",
  "assert", "type", "tostring", "tonumber", "next", "pairs", "ipairs", "select", "unpack", "rawget", "rawequal", "collectgarbage")
local COPIED = set_of("string", "table", "math", "bit", "json", "time")
local CONFIG = set_of("theme", "palette", "defaults", "quit", "reload", "lock_screen", "greetd", "plugins")

-- An entry that starts with `$` is a setting: the address of a server is chosen by whoever installs the plugin.
local function entries(p, kind)
  local out = {}
  for _, e in ipairs(names(p.needs[kind])) do
    e = tostring(e)
    if e:sub(1, 1) == "$" then e = tostring(p.settings[e:sub(2)] or "") end
    if e ~= "" then out[#out + 1] = e end
  end
  return out
end
local function host_of(url)
  local host = url:match("^https?://([%w%.%-]+)$") or url:match("^https?://([%w%.%-]+)[:/?#]")
  return host and host:lower()
end
local function home(path) return (path:gsub("^~", env.HOME or "~")) end
local function inside(path, folder) return path == folder or path:sub(1, #folder + 1) == folder:gsub("/$", "") .. "/" end

local TESTS = {
  services = function(p, name)
    for _, e in ipairs(entries(p, "services")) do if e == name then return true end end
    return p.provides[name] ~= nil
  end,
  exec = function(p, name)
    if p.needs.exec == true then return true end
    for _, e in ipairs(entries(p, "exec")) do if e == name then return true end end
  end,
  http = function(p, url)
    local host = host_of(url)
    if not host then return false end
    for _, e in ipairs(entries(p, "http")) do
      e = host_of(e) or e:lower():gsub(":%d+$", "")
      if e == host or e:sub(1, 2) == "*." and host:sub(-#e + 1) == e:sub(2) then return true end
    end
  end,
  dbus = function(p, name)
    for _, e in ipairs(entries(p, "dbus")) do
      if e == name or e:sub(-2) == ".*" and name:sub(1, #e - 1) == e:sub(1, -2) then return true end
    end
  end,
  files = function(p, path)
    if path:sub(1, 1) ~= "/" or (path .. "/"):find("/../", 1, true) then return false end
    if inside(path, p.dir) then return true end
    for _, k in ipairs { "state", "cache", "data" } do if inside(path, p.paths[k]) then return true end end
    for _, e in ipairs(entries(p, "files")) do if inside(path, home(e)) then return true end end
  end,
  env = function(p, name) for _, e in ipairs(entries(p, "env")) do if e == name then return true end end end,
  screen = function(p) return p.needs.screen == true end,
}
-- What was used while the file runs is looked at when it says its `needs`, at the end.
local function allow(p, kind, what)
  if not p.needs then p.early[#p.early + 1] = { kind, what }; return end
  if TESTS[kind](p, what) then return end
  local fix = kind == "screen" and "screen = true" or kind .. ' = { "' .. (kind == "http" and host_of(what) or what) .. '" }'
  error(p.id .. " uses " .. (kind == "screen" and "the screen" or "'" .. what .. "'") .. " and does not say so: needs = { " .. fix .. " }", 0)
end

---------------- its globals

local function program(cmd)
  if type(cmd) == "table" then return tostring(cmd[1]) end
  -- A line can have anything inside.
  return "sh"
end

local MAKE = {}
function MAKE.exec(p) return function(cmd, f) allow(p, "exec", program(cmd)); return base.exec(cmd, f) end end
function MAKE.spawn(p) return function(spec) allow(p, "exec", program(spec.cmd)); return base.spawn(spec) end end
function MAKE.http(p)
  local out = { escape = base.http.escape, query = base.http.query }
  function out.request(spec)
    allow(p, "http", tostring(spec.url))
    if spec.save then allow(p, "files", spec.save) end
    spec = copy(spec)
    local hops = 0
    -- Each redirection is another address, that has to be allowed too.
    function spec.follow(reply, job)
      if job.stopped then return end
      hops = hops + 1
      local to, from = reply.headers.location, spec.url
      if to:sub(1, 2) == "//" then to = from:match("^https?:") .. to
      elseif to:sub(1, 1) == "/" then to = from:match("^https?://[^/?#]+") .. to end
      if hops > 10 or not TESTS.http(p, to) then
        reply.error = hops > 10 and "too many redirections" or "it was sent to " .. to .. ", which is not in its needs"
        if spec.run then spec.run(reply) end
        return
      end
      if host_of(to) ~= host_of(from) then spec.headers = nil end
      if reply.status < 307 then spec.method, spec.json, spec.form, spec.body = nil, nil, nil, nil end
      spec.url, spec.query = to, nil
      base.http.request(spec)
    end
    return base.http.request(spec)
  end
  for name, verb in pairs { get = false, post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE" } do
    out[name] = function(url, options, f) return inner.short(out.request, verb or nil, url, options, f) end
  end
  function out.file(url) if url and url ~= "" then allow(p, "http", url) end; return base.http.file(url) end
  return out
end
function MAKE.dbus(p)
  local out = {}
  for _, bus in ipairs { "system", "session" } do
    out[bus] = function(name, ...) allow(p, "dbus", name); return base.dbus[bus](name, ...) end
  end
  function out.serve(spec) allow(p, "dbus", spec.name); return base.dbus.serve(spec) end
  return out
end
function MAKE.file(p)
  local out = {}
  for name, f in pairs(base.file) do out[name] = function(path, ...) allow(p, "files", path); return f(path, ...) end end
  return out
end
function MAKE.image_colors(p) return function(path, ...) allow(p, "files", path); return base.image_colors(path, ...) end end
function MAKE.capture(p) return function(monitor, path, f) allow(p, "screen"); allow(p, "files", path); return base.capture(monitor, path, f) end end
function MAKE.session_lock(p) return function() allow(p, "services", "lock"); return base.session_lock() end end
for _, name in ipairs { "socket", "socket_server" } do
  MAKE[name] = function(p) return function(spec) allow(p, "files", spec.path); return base[name](spec) end end
end
function MAKE.env(p)
  return setmetatable({}, { __index = function(_, k)
    if k ~= "HOME" and k ~= "USER" and k ~= "LANG" and not k:find("^LC_") and not k:find("^XDG_") then allow(p, "env", k) end
    return env[k]
  end })
end
function MAKE.paths(p) return copy(p.paths) end
function MAKE.settings(p) return p.settings end
function MAKE.require(p)
  return function(name)
    local m = p.modules[name]
    if not m then error("could not find the module '" .. tostring(name) .. "' in " .. p.id, 2) end
    if m.done == nil then
      m.done = false
      local v = m.run(p.env)
      m.done, m.value = true, v == nil and true or v
    elseif not m.done then error("the modules require each other: '" .. name .. "'", 2) end
    return m.value
  end
end
-- Its names do not collide with the ones of the config or of another plugin.
function MAKE.persist(p) return function(name, defaults)
  if name:sub(1, 1) == "/" then allow(p, "files", name) else name = p.paths.state .. "/" .. name .. ".json" end
  return base.persist(name, defaults)
end end
function MAKE.keep(p) return function(name, defaults) return base.keep(p.id .. ":" .. name, defaults) end end
function MAKE.service(p) return function(spec)
  spec = copy(spec)
  spec.name = p.id .. ":" .. (spec.name or #p.services + 1)
  p.services[#p.services + 1] = spec.name
  return base.service(spec)
end end
function MAKE.shortcut(p) return function(spec) spec = copy(spec); spec.name = p.id .. "/" .. spec.name; return base.shortcut(spec) end end
function MAKE.ipc(p)
  local out = {}
  function out.on(name, f, more)
    if more then error("in a plugin it is ipc.on(name, function): the group is its id", 2) end
    base.ipc.on(p.id, name, f)
  end
  function out.emit(event, ...) base.ipc.emit(p.id, event, ...) end
  return out
end
for _, kind in ipairs { "window", "popup", "overlay", "app_window", "toast_stack", "menu", "dialog" } do
  MAKE[kind] = function(p) return function(spec)
    if spec.name then p.windows[spec.name] = true; spec.name = p.id .. ":" .. spec.name end
    if spec.parent and p.windows[spec.parent] then spec.parent = p.id .. ":" .. spec.parent end
    local visible = spec.visible
    if kind ~= "app_window" or visible ~= nil then
      spec.visible = function(m)
        if not p.now.alive then return false end
        if type(visible) == "function" then return visible(m) end
        return visible == nil or visible
      end
    end
    return base[kind](spec)
  end end
end
-- The styles of a plugin are its own; the ones of the config can also be worn.
function MAKE.styles(p) return function(t) for k, v in pairs(t) do p.looks[k] = v end end end
local function dressed(p, make)
  local function find(name) return type(name) == "string" and p.looks[name] or name end
  return function(n)
    if type(n) == "table" and n.style then
      if type(n.style) == "table" and n.style[1] then
        local out = {}
        for i, name in ipairs(n.style) do out[i] = find(name) end
        n.style = out
      else n.style = find(n.style) end
    end
    return make(n)
  end
end
local WORN = set_of("row", "col", "stack", "grid", "scroll", "text", "image", "graph", "input", "canvas", "bar_layout", "button", "icon",
  "meter", "slider", "switch", "ring", "bars", "spinner", "badge", "divider", "corner", "card", "tile", "chip", "action", "setting", "choices", "textarea", "field")
-- The tables of the engine are everybody's: their behavior is not changed from here.
function MAKE.setmetatable(p) return function(t, m)
  if getmetatable(t) ~= nil and not p.metas[getmetatable(t)] then error("that table is not yours", 2) end
  if m then p.metas[m] = true end
  return setmetatable(t, m)
end end
function MAKE.rawset(p) return function(t, k, v)
  if getmetatable(t) ~= nil and not p.metas[getmetatable(t)] then error("that table is not yours", 2) end
  return rawset(t, k, v)
end end
function MAKE.plugin(p) return function(m)
  if type(m) ~= "table" then error("plugin { id = ..., slots = ... }", 2) end
  p.manifest = m
  return p
end end

local function globals(p)
  return setmetatable({}, { __index = function(t, k)
    if CONFIG[k] then error(tostring(k) .. " belongs to the config: a plugin does not have it", 2) end
    if SERVICES[k] then allow(p, "services", k); return base[k] end
    local v
    if MAKE[k] then v = MAKE[k](p)
    elseif WORN[k] and base[k] then v = dressed(p, base[k])
    elseif COPIED[k] then v = copy(base[k])
    elseif FREE[k] then v = base[k] end
    if v ~= nil then rawset(t, k, v) end
    return v
  end })
end

---------------- loading

local TYPES = { text = "string", secret = "string", path = "string", color = "string", number = "number", switch = "boolean" }
local function fits(s, v)
  if s.type == "choice" then
    for _, o in ipairs(s.options) do if (type(o) == "table" and o[1] or o) == v then return true end end
    return false
  end
  return type(v) == TYPES[s.type] and (s.type ~= "number" or v >= (s.min or v) and v <= (s.max or v))
end
local KNOWN = set_of("id", "api", "name", "description", "version", "author", "icon", "needs", "settings", "slots", "provides", "home", "license")
local function accept(p, m)
  for k in pairs(m) do if not KNOWN[k] then error("plugin: `" .. tostring(k) .. "` does not exist", 0) end end
  if m.id ~= p.id then error("the id of the plugin is '" .. tostring(m.id) .. "' and it is installed as '" .. p.id .. "'", 0) end
  if m.api ~= 1 then error(type(m.api) == "number" and m.api > 1 and "it needs a newer bloodshell: this one has api = 1" or "plugin: `api = 1` is missing", 0) end
  p.provides = m.provides or {}
  p.schema = {}
  for k, s in pairs(m.settings or {}) do
    if not TYPES[s.type] and s.type ~= "choice" then error("settings." .. k .. ": the type is text, secret, number, switch, choice, color or path", 0) end
    if s.type == "choice" and type(s.options) ~= "table" then error("settings." .. k .. ": `options` is missing", 0) end
    s = copy(s)
    s.name = k
    p.schema[#p.schema + 1] = s
    if p.settings[k] ~= nil and not fits(s, p.settings[k]) then p.settings[k] = nil end
    if p.settings[k] == nil then p.settings[k] = s.default end
  end
  table.sort(p.schema, function(a, b) return (a.order or 1000) < (b.order or 1000) or (a.order or 1000) == (b.order or 1000) and a.name < b.name end)
  for kind in pairs(m.needs or {}) do if not TESTS[kind] then error("needs." .. tostring(kind) .. " does not exist: " .. "http, dbus, exec, files, services, env, screen", 0) end end
  p.needs = m.needs or {}
  for _, e in ipairs(p.early) do allow(p, e[1], e[2]) end
  p.early = {}
end

-- What it asks for, in words: for whoever is about to install it.
local function wants(p)
  local out, needs = {}, p.needs or {}
  local function say(text, list) if #names(list) > 0 then out[#out + 1] = text .. table.concat(names(list), ", ") end end
  if needs.exec == true then out[#out + 1] = "runs any program" else say("runs programs: ", needs.exec) end
  say("connects to: ", needs.http)
  say("talks on D-Bus with: ", needs.dbus)
  say("reads and writes: ", needs.files)
  say("reads variables: ", needs.env)
  if needs.screen then out[#out + 1] = "sees the screen" end
  say("uses: ", needs.services)
  local taken = {}
  for name in pairs(p.provides or {}) do taken[#taken + 1] = name end
  table.sort(taken)
  say("takes the place of: ", taken)
  for _, s in ipairs(names(needs.services)) do
    if s == "hypr" or s == "sway" or s == "wm" or s == "apps" then out[#out + 1] = "can start programs through `" .. s .. "`" end
  end
  return out
end

-- The list that views read, and what goes in each slot.
local function show()
  local all, slots = {}, {}
  for i, p in ipairs(order) do
    local m, fields = p.manifest or {}, {}
    for j, s in ipairs(p.schema or {}) do
      fields[j] = copy(s)
      fields[j].value = p.settings[s.name]
    end
    all[i] = { id = p.id, name = m.name or p.id:match("([^/]*)$"), description = m.description or "", version = m.version or "", author = m.author or "",
      icon = m.icon or "", on = not p.off, error = p.error or "", needs = wants(p), settings = fields, dir = p.dir }
    if not p.off and not p.error then
      for name, e in pairs(m.slots or {}) do
        if type(e) == "function" then e = { view = e } end
        slots[name] = slots[name] or {}
        table.insert(slots[name], { plugin = p, id = p.id, view = e.view or e[1], order = e.order or 0, at = i })
      end
    end
  end
  for _, list in pairs(slots) do table.sort(list, function(a, b) return a.order < b.order or a.order == b.order and a.at < b.at end) end
  shelf.list, shelf.slots = all, slots
end

local function fail(p, why)
  if p.error then return end
  p.error, p.now.alive = tostring(why), false
  effect { op = "warn", message = p.id .. " was turned off: " .. p.error }
  show()
end

function __plugin_add(id, dir)
  local p = { id = id, dir = dir, modules = {}, early = {}, services = {}, windows = {}, looks = {}, metas = {}, provides = {}, now = state { alive = true } }
  p.fail = function(why) fail(p, why) end
  p.paths = { plugin = dir, config = paths.config, runtime = paths.runtime }
  for _, k in ipairs { "state", "cache", "data" } do p.paths[k] = paths[k] .. "/plugins/" .. id end
  p.paths.data = paths.data .. "/plugin-data/" .. id
  order[#order + 1], by_id[id] = p, p
end
function __plugin_code(id, name, run) by_id[id].modules[name] = { run = run } end
function __plugin_broken(id, why) fail(by_id[id], why) end

-- After the config, which says what it wants of each one.
function __plugin_start(id)
  local p = by_id[id]
  if p.error or p.env then return end
  local mine, chosen = given[id], stored[id] or {}
  p.off = chosen.off
  if p.off == nil then p.off = mine == false end
  local values = type(mine) == "table" and copy(mine) or {}
  for k, v in pairs(chosen.set or {}) do values[k] = v end
  p.settings = state(values)
  p.env = globals(p)
  local done = inner.mark()
  p.undo = done
  local ok, why = inner.as_guest(p, function()
    if p.env.require("plugin") ~= p then error("plugin.lua has to end with `return plugin { ... }`", 0) end
    accept(p, p.manifest)
    if not p.off then
      for name, spec in pairs(p.provides) do
        if not SERVICES[name] then error("provides." .. name .. " is not a service", 0) end
        spec = copy(spec)
        spec.name, spec.instead = name, true
        inner.own(spec)
      end
    end
  end)
  p.undo = nil
  done(not ok or p.off)
  if not ok then return fail(p, why) end
  show()
end
-- It was cut in the middle: an endless loop.
function __plugin_cut(id, why)
  local p = by_id[id]
  if p.undo then p.undo(true); p.undo = nil end
  fail(p, why)
end
function __plugin_card(id)
  local p, m = by_id[id], by_id[id].manifest or {}
  return { id = id, name = m.name or id, version = m.version or "", description = m.description or "", wants = wants(p), error = p.error }
end

---------------- for the config

-- plugins { ["ana/weather"] = { city = "Córdoba" }, ["ana/dock"] = false }: what the config wants of each one. What is
-- chosen later in the settings wins. `plugins.list` has all of them.
plugins = {}
local calls = {}
setmetatable(plugins, {
  __call = function(_, t) for k, v in pairs(t) do if type(k) == "string" then given[k] = v end end end,
  __index = function(_, k) if k == "list" then return shelf.list end; return calls[k] end,
  __newindex = function(_, k) error("plugins." .. tostring(k) .. " is read-only", 2) end,
})
local function choose(id, change)
  local now = copy(stored[id] or {})
  now.set = copy(now.set or {})
  change(now)
  stored[id] = now
end
-- set("ana/weather", "city", "Rosario"), and with nil it goes back to what the config says.
function calls.set(id, name, value)
  local p = by_id[id]
  local s
  for _, one in ipairs(p and p.schema or {}) do if one.name == name then s = one end end
  if not s then error("'" .. tostring(id) .. "' has no setting called '" .. tostring(name) .. "'", 2) end
  if value ~= nil and not fits(s, value) then return false end
  choose(id, function(c) c.set[name] = value end)
  if value == nil then value = type(given[id]) == "table" and given[id][name] or nil end
  if value == nil then value = s.default end
  p.settings[name] = value
  show()
  return true
end
function calls.enable(id, on)
  if not by_id[id] then error("there is no plugin called '" .. tostring(id) .. "'", 2) end
  choose(id, function(c) c.off = not on end)
  reload()
end

local function entry_list(name, spec)
  local out, rank = {}, {}
  local only, except = spec.only and set_of(unpack(names(spec.only))), set_of(unpack(names(spec.except)))
  for i, id in ipairs(names(spec.order)) do rank[id] = i end
  for i, e in ipairs(shelf.slots[name] or {}) do
    if not except[e.id] and (not only or only[e.id]) then out[#out + 1] = { e = e, at = rank[e.id] or 1000 + i } end
  end
  table.sort(out, function(a, b) return a.at < b.at end)
  for i, x in ipairs(out) do out[i] = x.e end
  return out
end
local guarded = component(function(props)
  local p = props.entry.plugin
  if not p.now.alive then return {} end
  local ok, out = inner.as_guest(p, props.entry.view, props.info)
  if ok then return out or {} end
  fail(p, out)
  return {}
end)
-- slot "bar.right", or slot { "bar.right", gap = 8, vertical = true, order = { ids }, only = { ids }, except = { ids },
-- info = { ... }, wrap = f(node, id) }: here goes what the plugins have for that place, or nothing.
function slot(place)
  local n = type(place) == "string" and { place } or place
  local name, info, wrap = n[1], n.info or {}, n.wrap
  local list = entry_list(name, n)
  if #list == 0 then return nil end
  n[1], n.info, n.wrap, n.order, n.only, n.except = nil, nil, nil, nil, nil, nil
  local make = n.vertical and base.col or base.row
  n.vertical = nil
  if n.align == nil and make == base.row then n.align = "center" end
  info.slot = name
  for i, e in ipairs(list) do
    local node = guarded { key = e.id, entry = e, info = info }
    n[i] = wrap and wrap(node, e.id) or node
  end
  return make(n)
end
-- contributions "launcher": the functions that the plugins have for something that is not drawn. If one fails, it
-- returns nil and that plugin is turned off.
function contributions(name)
  local out = {}
  for i, e in ipairs(entry_list(name, {})) do
    out[i] = { id = e.id, run = function(...)
      if not e.plugin.now.alive then return nil end
      local ok, v = inner.as_guest(e.plugin, e.view, ...)
      if ok then return v end
      fail(e.plugin, v)
    end }
  end
  return out
end
base.slot, base.contributions = slot, contributions
ipc.on("plugins", "list", function()
  local out = {}
  for i, p in ipairs(plugins.list) do out[i] = p.id .. "\t" .. (p.error ~= "" and "failed: " .. p.error or p.on and "on" or "off") end
  return table.concat(out, "\n")
end)
-- The window is in the next section, which is written with the kit.
function calls.show(id) inner.show_plugins(id) end
ipc.on("plugins", "show", function(id) plugins.show(id) end)
ipc.on("plugins", "enable", function(id) plugins.enable(id, true) end)
ipc.on("plugins", "disable", function(id) plugins.enable(id, false) end)
ipc.on("plugins", "set", function(id, name, value)
  for _, p in ipairs(plugins.list) do
    for _, s in ipairs(p.id == id and p.settings or {}) do
      if s.name == name then
        if s.type == "number" then value = tonumber(value) elseif s.type == "switch" then value = value == "true" end
      end
    end
  end
  return plugins.set(id, name, value) and "" or "that value does not fit"
end)

---------------------------------------------------------------- panel

-- plugins.show(): a window with the plugins that there are, what each one asks for, and its settings. It is made from
-- what each one says in `settings`: nobody has to draw it.
local ui = state { id = "", wrong = "", wrong_at = "" }
local waiting = {}
local function change(id, name, value)
  if plugins.set(id, name, value) then ui.wrong, ui.wrong_at = "", "" else ui.wrong, ui.wrong_at = "That does not fit here", id .. "/" .. name end
end
-- A text is tried when the typing stops: each letter could be a request.
local function later(id, name, value)
  local key = id .. "/" .. name
  if waiting[key] then waiting[key]:stop() end
  waiting[key] = timer(600, function() waiting[key] = nil; change(id, name, value) end)
end
local function control(id, s)
  local label, key = s.label or s.name:gsub("_", " "):gsub("^%l", string.upper), id .. "/" .. s.name
  local function set(v) change(id, s.name, v) end
  if s.type == "switch" then
    return setting { key = key, label, help = s.help, switch { on = s.value, on_toggle = set, color = "accent", track = "line", knob_color = s.value and "on_accent" or "ink" } }
  elseif s.type == "choice" then
    return col { key = key, gap = 6, align = "stretch", text { label, size = "size_s", weight = 600, color = "muted" }, choices { options = s.options, value = s.value, on_choose = set },
      s.help and text { s.help, size = "size_s", lines = 3, color = "muted" } or nil }
  elseif s.type == "number" and s.min and s.max then
    local value, width = s.value or s.min, s.max - s.min
    local function at(v) v = s.min + v * width; local step = s.step or 1; return math.floor(v / step + 0.5) * step end
    return setting { key = key, label, help = s.help, text { ("%g"):format(value), size = "size", color = "muted" },
      slider { value = (value - s.min) / width, w = 160, h = 8, radius = 4, color = "accent", track = "line", step = (s.step or 1) / width, on_change = function(v) set(at(v)) end } }
  end
  local shown = s.value == nil and "" or tostring(s.value)
  local mine = remember(function() return state { text = shown, from = shown } end)
  if mine.from ~= shown then mine.text, mine.from = shown, shown end
  return field { key = key, label = label, help = s.help, error = ui.wrong_at == key and ui.wrong or nil, password = s.type == "secret", placeholder = s.placeholder,
    text = mine.text, on_change = function(v)
      mine.text = v
      if s.type == "number" then later(id, s.name, tonumber(v) or v) else later(id, s.name, v) end
    end }
end
local control_part = component(function(p) return control(p.id, p.s) end)
local function heading(words) return text { words, size = "size_s", weight = 700, color = "muted" } end

local details = component(function(props)
  local p = props.plugin
  local by = p.version .. (p.version ~= "" and p.author ~= "" and " · " or "") .. p.author
  local n = { key = p.id, gap = "gap_l", align = "stretch",
    row { gap = "gap_l", align = "center",
      col { grow = 1, w = 0, gap = 2, text { p.name, size = "size_l", weight = 700, color = "ink" }, text { p.id .. (by ~= "" and "  " .. by or ""), size = "size_s", color = "muted" } },
      switch { on = p.on, on_toggle = function(on) plugins.enable(p.id, on) end, color = "accent", track = "line", knob_color = p.on and "on_accent" or "ink" } },
    p.description ~= "" and text { p.description, size = "size", lines = 6, color = "ink" } or nil }
  if p.error ~= "" then
    n[#n + 1] = row { bg = "danger/15", border = "danger/50", radius = "radius_s", pad = 10, text { "It was turned off: " .. p.error, size = "size_s", lines = 8, color = "danger" } }
  end
  if #p.settings > 0 then
    local all = { gap = 14, align = "stretch", heading "Settings" }
    for _, s in ipairs(p.settings) do all[#all + 1] = control_part { key = p.id .. "/" .. s.name, id = p.id, s = s } end
    n[#n + 1] = card(all)
  end
  local asks = { gap = 4, align = "stretch", heading "What it says it does" }
  for _, w in ipairs(p.needs) do asks[#asks + 1] = text { "• " .. w, size = "size", lines = 3, color = "ink" } end
  if #p.needs == 0 then asks[2] = text { "Nothing outside its own place.", size = "size", color = "ink" } end
  n[#n + 1] = card(asks)
  return col(n)
end)

local frame = app_window { name = "plugins", title = "Plugins", width = 760, height = 560, min_width = 560, min_height = 320, view = function()
  local list = plugins.list
  if #list == 0 then
    return col { bg = "bg", w_frac = 1, h_frac = 1, align = "center", justify = "center", gap = "gap", text { "There are no plugins yet", size = "size_l", weight = 700, color = "ink" },
      text { "bloodshell search, and bloodshell add <name>", size = "size", color = "muted" } }
  end
  local chosen = list[1]
  for _, p in ipairs(list) do if p.id == ui.id then chosen = p end end
  local side = { w = 220, pad = "gap", gap = 2, bg = "surface", align = "stretch", h_frac = 1 }
  for _, p in ipairs(list) do
    local on = p == chosen
    side[#side + 1] = row { key = p.id, h = 40, pad_x = 10, gap = 10, radius = "radius_s", align = "center", cursor = "pointer", bg = on and "raised" or nil, hover_bg = "raised",
      on_click = function() ui.id = p.id end,
      row { w = 8, h = 8, radius = 4, bg = p.error ~= "" and "danger" or p.on and "success" or "line" },
      text { p.name, size = "size", weight = on and 600 or 400, color = "ink", grow = 1, w = 0 } }
  end
  return row { bg = "bg", w_frac = 1, h_frac = 1, align = "stretch", scroll { w = 220, h_frac = 1, bg = "surface", col(side) },
    scroll { grow = 1, h_frac = 1, col { pad = 24, align = "stretch", details { key = chosen.id, plugin = chosen } } } }
end }
function __inner.show_plugins(id)
  if id and id ~= "" then ui.id = id end
  frame:show()
end
