-- Twenty-nine widgets in cards. They take the width they need, in steps of the same grid: 150, 312 or 474.
local K = require("kit")
local ic, now, step, go, wave = K.ic, K.now, K.step, K.go, K.wave
local G = {}
local RED, INK, WEAK, CARD = "#DC1F3A", "#f4ece6", "#8f7a78", "#140b0d"
-- cols and rows of the grid
local function card(c, r, more)
  more.w, more.h = c * 150 + (c - 1) * 12, r * 150 + (r - 1) * 12
  more.radius, more.pad, more.gap = more.radius or 20, more.pad or 16, more.gap or 8
  more.bg, more.clip = more.bg or CARD, true
  if not more.border then more.border = "#ffffff14" end
  return col(more)
end
local function head(s, c) return text { s, size = 11, weight = 700, color = c or WEAK } end

G.pulse = function()
  local pts = {}
  for i = 1, 64 do
    local x = (i / 64 * 2.2 - now() * 1.07) % 1
    pts[i] = 0.32 + 0.10 * math.exp(-((x - 0.2) / 0.04) ^ 2) + 0.62 * math.exp(-((x - 0.36) / 0.014) ^ 2) - 0.28 * math.exp(-((x - 0.41) / 0.016) ^ 2) + 0.16 * math.exp(-((x - 0.62) / 0.05) ^ 2)
  end
  return card(2, 1, { bg = { "#2a0510", "#0f0507" }, border = "#5a1020", row { gap = 8, ic("ecg_heart", 18, RED), head("PULSE", "#ff8a97"), spacer(), text { "128", font = "Anton", size = 26, color = INK }, spacer(4), text { "bpm", size = 11, color = WEAK } },
    graph { points = pts, w = 280, h = 72, color = "#ff3b55", fill = "#ff3b5522" } })
end
G.rings = function()
  local a, b, c = 0.86 * go(0.1, 1), 0.64 * go(0.2, 1), 0.42 * go(0.3, 1)
  return card(1, 1, { pad = 11, bg = "#000000", stack { w = 128, h = 128, row { w = 128, h = 128, justify = "center", ring { value = a, size = 126, thick = 14, round = true, color = { "#ff2d55", "#ff7a8c" }, track = "#ff2d5530" } },
    row { w = 128, h = 128, justify = "center", ring { value = b, size = 92, thick = 14, round = true, color = { "#a6ff00", "#d5ff7a" }, track = "#a6ff0030" } }, row { w = 128, h = 128, justify = "center", ring { value = c, size = 58, thick = 14, round = true, color = { "#00d9ff", "#8ff0ff" }, track = "#00d9ff30" } } } })
end
G.player = function()
  local at = (0.18 + now() / 12) % 1
  return card(2, 2, { bg = { "#3c3fae", "#150f33" }, border = "#ffffff22", gap = 12, row { align = "start", gap = 14, image { src = K.img("cover2"), w = 132, h = 132, radius = 14 }, col { gap = 4, pad_top = 8, head("NOW PLAYING", "#c9bfff"), text { "Midnight", size = 23, weight = 800, font = "Geist" }, text { "Arterial", size = 23, weight = 800, font = "Geist" }, text { "The Capillaries", size = 12, color = "#c9bfff" } } },
    bars { values = K.levels(40, 1), w = 280, h = 38, align = "center", radius = 2, color = { "#ffd0e8", "#e06ad6" } }, slider { value = at, h = 5, radius = 3, color = "#ffffff", track = "#ffffff30" },
    row { justify = "between", ic("shuffle", 20, "#c9bfff"), ic("skip_previous", 30, INK), row { w = 44, h = 44, radius = 22, bg = "#ffffff", justify = "center", ic("pause", 26, "#150f33") }, ic("skip_next", 30, INK), ic("repeat", 20, "#c9bfff") } })
end
G.weather = function()
  local days = { gap = 0, justify = "between" }
  for i, d in ipairs { { "Sun", "sunny", 19 }, { "Mon", "partly_cloudy_day", 17 }, { "Tue", "rainy", 12 }, { "Wed", "thunderstorm", 11 }, { "Thu", "sunny", 18 } } do days[i] = col { gap = 5, align = "center", text { d[1], size = 11, color = "#dbeafe" }, ic(d[2], 22, "#ffffff"), text { d[3] .. "°", size = 13, weight = 700, color = "#ffffff" } } end
  return card(2, 1, { bg = { "#38bdf8", "#2563eb" }, border = "#ffffff33", row { gap = 10, ic("partly_cloudy_day", 36, "#fff3b0"), text { "14°", size = 34, weight = 300, font = "Geist", color = "#ffffff" }, spacer(), col { align = "end", text { "Buenos Aires", size = 13, weight = 600, color = "#ffffff" }, text { "Clear by noon", size = 11, color = "#dbeafe" } } }, spacer(), row(days) })
end
G.analog = function()
  local draw = { { "circle", 59, 59, 58, { "#ffffff", "#e7dfd8" } } }
  for i = 0, 59 do local a = i * math.pi / 30; local r = i % 5 == 0 and 46 or 51; draw[#draw + 1] = { "line", 59 + r * math.sin(a), 59 - r * math.cos(a), 59 + 54 * math.sin(a), 59 - 54 * math.cos(a), i % 5 == 0 and "#120a0b" or "#120a0b55", i % 5 == 0 and 2.4 or 1 } end
  local function hand(turn, l, c, w) local a = turn * 2 * math.pi; draw[#draw + 1] = { "line", 59 - 8 * math.sin(a), 59 + 8 * math.cos(a), 59 + l * math.sin(a), 59 - l * math.cos(a), c, w, shadow = { y = 2, blur = 3, color = "#00000055" } } end
  hand((9 + 41 / 60) / 12, 28, "#120a0b", 5); hand((41 + now() / 60) / 60, 42, "#120a0b", 3.5); hand((34 + now()) / 60, 46, RED, 1.8)
  draw[#draw + 1] = { "circle", 59, 59, 3.5, RED }
  return card(1, 1, { canvas { w = 118, h = 118, draw = draw } })
end
G.digital = function()
  return card(1, 1, { bg = RED, border = RED, pad = 0, canvas { w = 150, h = 150, draw = { { "text", 75, 45, "09", "#120305", font = "Anton", size = 64 }, { "text", 75, 107, "41", INK, font = "Anton", size = 64 } } } })
end
G.sliders = function()
  local function one(icon, v, c) return stack { w = 34, h = 118, radius = 12, clip = true, bg = "#ffffff14", meter { vertical = true, value = v, w = 34, h = 118, color = c, track = "#00000000" }, col { h = 118, justify = "end", align = "center", pad_bottom = 9, ic(icon, 17, "#120a0b") } } end
  return card(1, 1, { row { gap = 8, one("volume_up", 0.35 + 0.55 * wave(2.4), "#ffffff"), one("brightness_6", 0.35 + 0.55 * wave(1.9, 2), "#ffd27a"), one("mic", 0.35 + 0.55 * wave(2.9, 4), "#ff6a7c") } })
end
G.toggles = function()
  local out, defs = {}, { { "wifi", "Wi-Fi", "#3b82f6" }, { "bluetooth", "Bluetooth", "#6366f1" }, { "do_not_disturb_on", "Focus", "#a855f7" }, { "nightlight", "Night", "#f59e0b" } }
  for i, d in ipairs(defs) do
    local on = (math.floor(now() / 0.47) + i) % 3 > 0
    out[i] = row { w = 134, h = 54, radius = 16, pad_x = 12, gap = 10, bg = on and d[3] or "#ffffff10", ic(d[1], 20, on and "#ffffff" or WEAK), col { gap = 0, text { d[2], size = 12, weight = 600, color = on and "#ffffff" or INK }, text { on and "On" or "Off", size = 10, color = on and "#ffffffcc" or WEAK } } }
  end
  return card(2, 1, { row { gap = 12, out[1], out[2] }, row { gap = 12, out[3], out[4] } })
end
G.cpu = function()
  local cores = { cols = 4, gap = 6 }
  for i = 1, 8 do local v = 0.2 + 0.75 * wave(2 + i * 0.37, i * 1.3); cores[i] = col { gap = 3, align = "center", meter { vertical = true, value = v, w = 26, h = 38, radius = 5, color = v > 0.75 and "#ff5a4d" or "#22d3ee", track = "#ffffff12" } } end
  return card(1, 1, { gap = 10, row { gap = 6, ic("memory", 16, "#22d3ee"), head("CORES"), }, grid(cores) })
end
G.network = function()
  return card(2, 1, { row { gap = 16, row { gap = 5, ic("arrow_downward", 15, "#34d399"), text { math.floor(300 + 600 * wave(2)) .. " Mb/s", size = 13, weight = 600 } }, row { gap = 5, ic("arrow_upward", 15, "#f472b6"), text { math.floor(40 + 60 * wave(3)) .. " Mb/s", size = 13, weight = 600 } } },
    stack { graph { points = K.curve(48, 1, 9), w = 280, h = 82, color = "#34d399", fill = "#34d39933" }, graph { points = K.curve(48, 5, 11), w = 280, h = 82, color = "#f472b6", fill = "#f472b622" } } })
end
G.calendar = function()
  return card(2, 2, { bg = "#fbf6ef", border = "#fbf6ef", row { text { "December", font = "DM Serif Display", size = 26, color = "#1c0f10" }, spacer(), text { "2026", font = "DM Serif Display", size = 26, color = RED } },
    calendar { year = 2026, month = 12, today = { year = 2026, month = 12, day = 27 }, cell = 37, size = 14, color = "#1c0f10", weak = "#b19b90", active_bg = RED, active_color = "#ffffff" } })
end
G.battery = function()
  local v = (0.25 + now() / 5) % 1
  local pts = {}
  for x = 0, 120, 6 do pts[#pts + 1] = string.format("%s %d %.1f", x == 0 and "M" or "L", x, 118 - 118 * v + 4 * math.sin(x / 15 + now() * 6)) end
  return card(1, 1, { pad = 16, stack { w = 118, h = 118, radius = 16, clip = true, bg = "#ffffff10", canvas { w = 118, h = 118, draw = { { "path", table.concat(pts, " ") .. " L 120 118 L 0 118 Z", { "#86efac", "#16a34a" } } } }, col { h = 118, justify = "center", align = "center", ic("bolt", 28, "#ffffff"), text { math.floor(v * 100) .. "%", size = 24, weight = 800, font = "Geist", color = "#ffffff" } } } })
end
G.gauge = function()
  local v = 0.25 + 0.65 * wave(1.7)
  return card(1, 1, { pad = 14, align = "center", ring { value = v, size = 122, thick = 13, from = -0.36, to = 0.36, round = true, color = { "#facc15", "#fb923c", "#ef4444", angle = 90 }, track = "#ffffff14", col { align = "center", gap = 0, text { math.floor(30 + 62 * v) .. "°", size = 28, weight = 800, font = "Geist" }, text { "GPU", size = 10, color = WEAK } } } })
end
G.tasks = function()
  local list, out = { "Draw the bar", "Pick a theme", "Bleed on it", "Ship it" }, { gap = 9 }
  for i, s in ipairs(list) do
    local done = now() > i * 0.42
    out[i] = row { gap = 10, row { w = 20, h = 20, radius = 7, justify = "center", bg = done and RED or "#00000000", border = done and RED or "#6b5557", border_width = 2, done and ic("check", 15, "#ffffff") or nil }, text { s, size = 14, color = done and WEAK or INK } }
  end
  return card(2, 1, { col(out) })
end
G.battery_bars = function()
  local function one(icon, name, v, c) return row { gap = 10, ic(icon, 18, c), text { name, size = 12, w = 84 }, meter { value = v * go(0.1, 0.9), grow = 1, h = 8, radius = 4, color = c, track = "#ffffff14" }, text { math.floor(v * 100 * go(0.1, 0.9)) .. "%", w = 34, size = 12, text_align = "end", color = WEAK } } end
  return card(2, 1, { justify = "center", gap = 14, one("laptop_mac", "Laptop", 0.78, "#4ade80"), one("headphones", "Headset", 0.55, "#60a5fa"), one("mouse", "Mouse", 0.18, "#f87171"), one("keyboard", "Keyboard", 0.91, "#fbbf24") })
end
G.disk = function()
  local p, k = {}, go(0.1, 0.9)
  local from, draw = 0, {}
  for _, s in ipairs { { 0.34, "#f43f5e" }, { 0.22, "#fb923c" }, { 0.16, "#facc15" }, { 0.12, "#a78bfa" } } do draw[#draw + 1] = { "arc", 59, 59, 46, from * k, (from + s[1] - 0.012) * k, s[2], 18 }; from = from + s[1] end
  draw[#draw + 1] = { "arc", 59, 59, 46, from * k, 0.988, "#ffffff14", 18 }
  draw[#draw + 1] = { "text", 59, 53, "412", "#f4ece6", size = 24, weight = 800, font = "Geist" }; draw[#draw + 1] = { "text", 59, 73, "GB free", WEAK, size = 10 }
  return card(1, 1, { canvas { w = 118, h = 118, draw = draw } })
end
G.focus = function()
  local left = 1500 - math.floor(now() * 40)
  return card(1, 1, { bg = "#f3eadb", border = "#f3eadb", align = "center", pad = 14, ring { value = left / 1500, size = 122, thick = 7, round = true, color = "#d9583b", track = "#d9583b22", col { align = "center", text { string.format("%02d:%02d", math.floor(left / 60), left % 60), font = "Playfair Display", size = 26, weight = 700, color = "#3b2a20" }, text { "focus", font = "Playfair Display", italic = true, size = 13, color = "#d9583b" } } } })
end
G.quote = function()
  return card(2, 1, { bg = "#ffe600", border = "#ffe600", justify = "between", text { "“The desktop is a canvas. Yours should have blood in it.”", font = "Instrument Serif", italic = true, size = 25, lines = 3, leading = 1.05, color = "#120a0b" }, text { "— your config, line 1", size = 11, color = "#120a0b" } })
end
G.photo = function()
  return card(2, 2, { pad = 0, stack { image { src = K.img("wall_dusk"), w = 312, h = 312, fit = "cover" }, col { h = 312, justify = "end", pad = 18, gap = 2, text { "Fitz Roy, 19:42", size = 18, weight = 700, font = "Geist", color = "#ffffff" }, text { "On this day, 3 years ago", size = 12, color = "#ffffffcc" } } } })
end
G.equalizer = function()
  local out = { gap = 9, justify = "center" }
  for i, v in ipairs(K.levels(9, 3)) do out[i] = stack { w = 22, h = 104, row { w = 22, h = 104, justify = "center", row { w = 3, h = 104, radius = 2, bg = "#ffffff18" } }, col { h = 104, justify = "end", align = "center", pad_bottom = 88 * v, row { w = 22, h = 14, radius = 5, bg = i % 2 == 0 and RED or INK } } } end
  return card(2, 1, { justify = "center", row(out) })
end
G.year = function()
  local out = { cols = 24, gap = 3 }
  for i = 1, 24 * 9 do local on = i <= 210 * go(0, 1.4); local h = (math.sin(i * 12.9) * 43758.5) % 1; out[i] = row { h = 9, radius = 2.5, bg = not on and "#ffffff0e" or h > 0.75 and "#ff4d63" or h > 0.45 and "#a3142b" or h > 0.2 and "#5b0c1a" or "#2a0a10" } end
  return card(2, 1, { gap = 8, justify = "center", grid(out) })
end
G.stock = function()
  return card(2, 1, { bg = "#04130b", border = "#0f3d25", row { gap = 8, text { "BLUD", weight = 800, size = 15 }, text { "Bloodshell Inc.", size = 11, color = "#5f8a73" }, spacer(), row { h = 22, pad_x = 8, radius = 6, bg = "#22c55e", text { "+88.8%", size = 12, weight = 800, color = "#04130b" } } }, (function()
    local p = {}
    for i = 1, 40 do p[i] = 0.15 + 0.7 * (i / 40) ^ 1.6 + 0.07 * math.sin(i * 1.3 + now() * 3) end
    return graph { points = p, w = 280, h = 74, color = "#4ade80", fill = "#22c55e30" }
  end)() })
end
G.notes = function() return card(1, 1, { bg = "#fef08a", border = "#fef08a", radius = 6, text { "buy milk", font = "Caveat", size = 23, weight = 700, color = "#422006" }, text { "call mum", font = "Caveat", size = 23, weight = 700, color = "#422006" }, text { "rewrite bar (again)", font = "Caveat", size = 23, weight = 700, lines = 2, leading = 0.95, color = "#dc2626" } }) end
G.space = function()
  local draw = { { "rect", 0, 0, 150, 150, "#05060f" } }
  for i = 1, 40 do local a = (math.sin(i * 78.2) * 43758.5) % 1; local b = (math.sin(i * 12.7) * 24634.6) % 1; draw[#draw + 1] = { "circle", a * 150, b * 150, 0.5 + a, "#ffffff" .. string.format("%02x", math.floor(90 + 160 * wave(3, i))) } end
  local t = now() * 1.6
  draw[#draw + 1] = { "circle", 75, 75, 24, { "#ff9a5a", "#c2185b", angle = 140 }, shadow = { blur = 24, color = "#ff5a7a99" } }
  for i, r in ipairs { 40, 56 } do draw[#draw + 1] = { "arc", 75, 75, r, 0, 1, "#ffffff22", 1 }; draw[#draw + 1] = { "circle", 75 + r * math.cos(t / i + i), 75 + r * math.sin(t / i + i), 6 - i, i == 1 and "#7dd3fc" or "#fde68a" } end
  return card(1, 1, { pad = 0, canvas { w = 150, h = 150, draw = draw } })
end
G.pet = function()
  local jump = math.abs(math.sin(now() * 128 / 60 * math.pi)) * 14
  local px, map = {}, { "..X......X..", ".XXX....XXX.", ".XXXXXXXXXX.", ".XX.XXXX.XX.", ".XX.XXXX.XX.", ".XXXXooXXXX.", "..XXXXXXXX..", "..XX....XX.." }
  for y, line in ipairs(map) do for x = 1, #line do local c = line:sub(x, x); if c ~= "." then px[#px + 1] = { "rect", (x - 1) * 9 + 5, (y - 1) * 9 + 34 - jump, 9.3, 9.3, c == "o" and "#ffb3c0" or "#ff2d4d" } end end end
  px[#px + 1] = { "rect", 28, 112, 62, 5, "#00000055", 2 }
  return card(1, 1, { bg = "#26264a", border = "#6c6cff", canvas { w = 118, h = 118, draw = px } })
end
G.pomo_tabs = function()
  return card(2, 1, { justify = "between", tabs { items = { "Day", "Week", "Month" }, selected = step(0.94, 3), w = 280, h = 32, radius = 10, bg = "#ffffff10", active_bg = RED, active_color = "#ffffff", color = WEAK },
    row { gap = 8, align = "end", text { tostring(({ 8, 61, 243 })[step(0.94, 3)]), font = "Anton", size = 44, leading = 1.1 }, text { "hours at the screen", size = 12, color = WEAK } } })
end
G.password = function()
  return card(2, 1, { justify = "center", gap = 12, row { gap = 10, ic("lock", 18, RED), text { "Unlock the vault", weight = 700, size = 14 } }, row { h = 42, radius = 12, pad_x = 14, gap = 7, bg = "#ffffff10", border = RED, (function() local d = { gap = 7 }; for i = 1, math.min(12, math.floor(now() * 9)) do d[i] = K.dot(8, INK) end; return row(d) end)(), row { w = 2, h = 20, bg = RED, opacity = now() % 0.94 < 0.47 and 1 or 0 } } })
end
G.moon = function()
  return card(1, 1, { bg = { "#0b1026", "#1e2550" }, align = "center", justify = "between", canvas { w = 86, h = 86, draw = { { "circle", 43, 43, 38, { "#fff7e0", "#d9cfb8" }, shadow = { blur = 18, color = "#fff7e066" } }, { "circle", 30, 34, 6, "#c9bea5" }, { "circle", 52, 54, 9, "#cfc4ab" }, { "circle", 54, 26, 4, "#c9bea5" }, { "circle", 43 - 34 + 6 * wave(1), 38, 34, "#141a3a" } } }, text { "Waxing, 82%", size = 11, color = "#c7cdf5" } })
end
G.drop = function()
  local beat = (now() * 128 / 60) % 1
  return card(1, 1, { bg = { "#3a0610", "#120305" }, border = "#8d0d22", justify = "center", align = "center", ic("water_drop", 78 + 12 * (1 - beat) ^ 3, RED) })
end
return G
