-- Eighteen bars, 960 wide. Each one is a function that returns its node.
local K = require("kit")
local ic, now, step, go, wave = K.ic, K.now, K.step, K.go, K.wave
local B = {}
local W = 960

-- Workspaces as dots, with the current one stretched and in motion.
local function dots(count, on, off, size, long)
  local out, at = { gap = 6 }, step(0.47, count)
  local k = 1 - (1 - math.min((now() / 0.47 % 1) * 2.2, 1)) ^ 3
  local before = (at - 2) % count + 1
  for i = 1, count do
    local w = i == at and size + (long - size) * k or i == before and long - (long - size) * k or size
    out[i] = row { w = w, h = size, radius = size / 2, bg = i == at and on or off }
  end
  return row(out)
end

B.crimson = function()
  local c = "#DC1F3A"
  return bar_layout { w = W, h = 36, pad_x = 14, bg = "#0a0607", border = "#3a0a14",
    left = row { gap = 14, text { "BLOODSHELL", font = "Anton", size = 15, color = c }, dots(5, c, "#3a1018", 8, 26), text { "~/projects/bloodshell", color = "#8d6a70", size = 12 } },
    center = row { gap = 8, text { K.clock(), weight = 700, size = 14, color = "#f4ece6" } },
    right = row { gap = 14, bars { values = K.levels(12), w = 60, h = 16, color = { "#ff5a6e", c }, radius = 1 },
      row { gap = 5, ic("wifi", 15, "#f4ece6"), text { "Home 5G", size = 12, color = "#c9b6b4" } },
      row { gap = 5, ic("volume_up", 15, c), text { "62%", size = 12, color = "#c9b6b4" } }, ic("power_settings_new", 15, c) } }
end

B.pills = function()
  local base, ink = "#181825", "#cdd6f4"
  local function pill(...) return row { h = 30, pad_x = 12, gap = 8, radius = 15, bg = base, border = "#313244", ... } end
  return bar_layout { w = W, h = 40, pad_x = 10,
    left = row { gap = 8, pill(ic("deployed_code", 16, "#cba6f7"), dots(5, "#cba6f7", "#45475a", 9, 24)), pill(text { "Terminal", color = ink, size = 12 }) },
    center = pill(ic("schedule", 15, "#f9e2af"), text { "Sat 27  09:41", color = ink, weight = 600 }),
    right = row { gap = 8, pill(ic("memory", 15, "#a6e3a1"), text { math.floor(18 + 20 * wave(2)) .. "%", color = ink, size = 12, reserve = "88%" }, ic("thermostat", 15, "#fab387"), text { "48°", color = ink, size = 12 }),
      pill(ic("volume_up", 15, "#89b4fa"), ic("wifi", 15, "#94e2d5"), ic("bluetooth", 15, "#89b4fa"), ic("battery_5_bar", 15, "#a6e3a1")) } }
end

B.tty = function()
  local g = "#7CFF6B"
  local n = math.floor(6 + 10 * wave(2.6))
  return row { w = W, h = 32, pad_x = 12, gap = 16, bg = "#020602", border = "#1d5a19",
    text { "[1] [2] <3> [4]", font = "VT323", size = 20, color = g }, text { "root@tty1:~#" .. (now() % 0.94 < 0.47 and "█" or " "), font = "VT323", size = 20, color = g }, spacer(),
    text { "CPU[" .. ("|"):rep(n) .. (" "):rep(16 - n) .. "]", font = "VT323", size = 20, color = g }, text { "MEM[|||||||     ]", font = "VT323", size = 20, color = "#c8ff6b" }, text { "09:41", font = "VT323", size = 20, color = g } }
end

B.island = function()
  local open = math.min(go(0.45, 0.45), 1) - go(1.75, 0.35)
  return row { w = W, h = 64, justify = "center", align = "start", pad_top = 6,
    row { w = 176 + 214 * open, h = 32 + 20 * open, radius = 16 + 10 * open, bg = "#000000", pad_x = 10, gap = 10, clip = true,
      image { src = K.img("cover2"), w = 20 + 16 * open, h = 20 + 16 * open, radius = 6 + 2 * open }, 
      open > 0.5 and col { gap = 1, opacity = open * 2 - 1, text { "Midnight Arterial", size = 13, weight = 600, color = "#ffffff" }, text { "The Capillaries", size = 11, color = "#9a9aa2" } } or text { "09:41", size = 13, weight = 600, color = "#ffffff" },
      spacer(), bars { values = K.levels(9, 2), w = 44, h = 14 + 10 * open, align = "center", color = { "#e06ad6", "#7d7bff", angle = 90 }, radius = 1.5 } } }
end

B.paper = function()
  local ink = "#3b2a20"
  return bar_layout { w = W, h = 38, pad_x = 18, bg = "#f3eadb", border = "#d8c7ab",
    left = row { gap = 18, text { "Saturday", font = "Playfair Display", italic = true, size = 17, color = "#d9583b" }, text { "I   II   III   IV", font = "Playfair Display", size = 14, color = ink } },
    center = text { "Nine forty-one", font = "Playfair Display", size = 17, weight = 700, color = ink },
    right = row { gap = 14, text { "14° & clear", font = "Playfair Display", italic = true, size = 14, color = ink }, ic("sunny", 16, "#d9583b"), ic("volume_up", 16, ink, true), ic("wifi", 16, ink, true) } }
end

B.brutal = function()
  local function box(bg, ink, ...) return row { h = 40, pad_x = 16, gap = 8, bg = bg, border = "#000000", border_width = 3, align = "center", ... } end
  local at = step(0.47, 4)
  local tabs_ = { gap = -3 }
  for i = 1, 4 do tabs_[i] = box(i == at and "#ff3b1f" or "#ffffff", "#000", text { tostring(i), font = "Rubik Mono One", size = 15, color = i == at and "#ffffff" or "#000000" }) end
  return row { w = W, h = 40, gap = -3, bg = "#ffe600", border = "#000000", border_width = 3,
    row(tabs_), row { grow = 1, pad_x = 16, text { "UNTITLED-FINAL-FINAL.LUA", font = "Rubik Mono One", size = 13, color = "#000000" } },
    box("#22c55e", "#000", text { "NET", font = "Rubik Mono One", size = 13, color = "#000000" }), box("#ff8bd1", "#000", text { "VOL " .. math.floor(40 + 50 * wave(3)), font = "Rubik Mono One", size = 13, color = "#000000", reserve = "VOL 88" }), box("#000000", "#fff", text { "09:41", font = "Rubik Mono One", size = 14, color = "#ffe600" }) }
end

B.glass = function()
  return row { w = W, h = 46, pad = { 5, 12, 3, 12 }, bar_layout { grow = 1, h = 38, pad_x = 16, radius = 19, bg = { "#ffffff55", "#ffffff22" }, border = "#ffffff77", shadow = { y = 2, blur = 5, color = "#00000022" },
    left = row { gap = 14, ic("spa", 17, "#ffffff"), text { "Files", weight = 700, color = "#ffffff" }, text { "Edit", color = "#ffffffcc" }, text { "View", color = "#ffffffcc" }, text { "Go", color = "#ffffffcc" } },
    center = text { "Saturday, 27 December", color = "#ffffff", weight = 600 },
    right = row { gap = 14, ic("battery_full", 17, "#ffffff"), ic("wifi", 16, "#ffffff"), ic("search", 16, "#ffffff"), text { "9:41", weight = 700, color = "#ffffff" } } } }
end

B.powerline = function()
  local function seg(bg, next_bg, ...)
    return row { row { h = 32, pad_x = 12, gap = 7, bg = bg, ... }, canvas { w = 14, h = 32, draw = { { "rect", 0, 0, 14, 32, next_bg }, { "polygon", { 0, 0, 14, 16, 0, 32 }, bg } } } }
  end
  local d = "#1d2021"
  local function t(s, c) return text { s, size = 13, weight = 700, color = c or d } end
  return row { w = W, h = 32, bg = "#282828", seg("#fb4934", "#fabd2f", ic("bloodtype", 16, d), t("bloodshell")), seg("#fabd2f", "#8ec07c", t("main"), t("+12 −3")), seg("#8ec07c", "#282828", t("engine/ui/paint.blood")), spacer(),
    t("utf-8", "#a89984"), spacer(14), t("ln 128", "#a89984"), spacer(14), t(K.clock(), "#ebdbb2"), spacer(14) }
end

B.neon = function()
  local p, c = "#ff2bd6", "#22e6ff"
  local function glow(s, color, size) return text { s, font = "Orbitron", size = size or 13, weight = 700, color = color, shadow = { blur = 9, color = color } } end
  return bar_layout { w = W, h = 42, pad_x = 16, bg = { "#0b0420", "#160833", angle = 90 }, border = { p, c, angle = 90 }, border_width = 1.5,
    left = row { gap = 16, glow("NEON//SHELL", p, 14), glow("01  02  03  04", c, 11) },
    center = glow(K.clock(), "#ffffff", 16),
    right = row { gap = 14, graph { points = K.curve(26, 2, 14), w = 110, h = 24, color = c, fill = "#22e6ff30" }, glow("CPU " .. math.floor(30 + 40 * wave(2.2)), c, 11), glow("NET", p, 11) } }
end

B.dock = function()
  local icons = { { "folder", "#3b82f6", "#93c5fd" }, { "terminal", "#111827", "#4b5563" }, { "language", "#0891b2", "#67e8f9" }, { "mail", "#2563eb", "#7dd3fc" }, { "music_note", "#e11d48", "#fda4af" }, { "photo_camera", "#7c3aed", "#c4b5fd" }, { "calendar_month", "#ea580c", "#fdba74" }, { "code", "#059669", "#6ee7b7" }, { "settings", "#475569", "#cbd5e1" } }
  local out, x = { gap = 9, pad = { 9, 14, 9, 14 }, h = 66, radius = 22, bg = "#ffffff33", border = "#ffffff55", align = "end" }, now() * 5.2 % 13 - 2
  for i, a in ipairs(icons) do
    local s = 42 + 26 * math.exp(-(i - x) ^ 2 / 1.6)
    out[i] = row { w = s, h = s, radius = s * 0.25, justify = "center", bg = { a[3], a[2] }, shadow = { y = 3, blur = 6, color = "#00000055" }, ic(a[1], s * 0.56, "#ffffff") }
  end
  return row { w = W, h = 96, justify = "center", align = "end", pad_bottom = 8, row(out) }
end

B.pixel = function()
  local f = "Press Start 2P"
  local hearts = { gap = 3 }
  for i = 1, 5 do hearts[i] = ic("favorite", 17, i <= 5 - math.floor(now() / 0.94) % 3 and "#ff3355" or "#3c3c5a") end
  return bar_layout { w = W, h = 38, pad_x = 14, bg = "#1c1c38", border = "#6c6cff", border_width = 3,
    left = row { gap = 12, row(hearts), text { "LV 23", font = f, size = 10, color = "#ffe45e" } }, center = text { "09:41", font = f, size = 13, color = "#ffffff" },
    right = row { gap = 12, text { "XP", font = f, size = 10, color = "#7cf0ff" }, meter { value = 0.35 + 0.5 * (now() / 3 % 1), w = 110, h = 12, color = "#5dfc8a", track = "#3c3c5a" }, text { "x" .. math.floor(now() * 9) + 40, font = f, size = 10, color = "#ffe45e", reserve = "x999" } } }
end

B.mono = function()
  return bar_layout { w = W, h = 34, pad_x = 20, bg = "#fafafa", border = "#e4e4e7",
    left = row { gap = 20, K.dot(9, "#09090b"), text { "Overview", font = "Geist", size = 13, weight = 600, color = "#09090b" }, text { "Deployments", font = "Geist", size = 13, color = "#71717a" }, text { "Logs", font = "Geist", size = 13, color = "#71717a" } },
    center = text { "9:41 AM", font = "Geist", size = 13, weight = 500, color = "#09090b" },
    right = row { gap = 10, row { gap = 6, h = 20, pad_x = 8, radius = 10, bg = "#dcfce7", K.dot(6, "#16a34a", { opacity = 0.4 + 0.6 * wave(8) }), text { "Ready", font = "Geist", size = 11, weight = 600, color = "#15803d" } }, image { src = K.img("face1"), w = 20, h = 20, radius = 10 } } }
end

B.nord = function()
  local function mod(icon, s, c) return row { gap = 6, ic(icon, 15, c), text { s, size = 12, color = "#e5e9f0" } } end
  return bar_layout { w = W, h = 34, pad_x = 14, bg = "#2e3440",
    left = row { gap = 12, tabs { items = { "web", "code", "chat", "music" }, selected = step(0.94, 4), w = 230, h = 24, bg = "#3b4252", active_bg = "#88c0d0", active_color = "#2e3440", color = "#d8dee9", size = 12, radius = 6 } },
    center = text { "Sat 27 Dec   09:41", color = "#eceff4", weight = 600 },
    right = row { gap = 14, mod("arrow_downward", math.floor(12 + 80 * wave(2.4)) .. " Mb/s", "#a3be8c"), mod("cloud", "14°", "#81a1c1"), mod("battery_5_bar", "78%", "#ebcb8b") } }
end

B.split = function()
  local bg, a = "#101312", "#b9f27c"
  local function wing(at, ...) return row { h = 36, pad_x = 16, gap = 12, bg = bg, radius = 14, corners = at, ... } end
  return stack { w = W, h = 50, row { align = "start", wing("bottom_right", ic("eco", 17, a), dots(6, a, "#33403a", 8, 22)), corner { at = "top_left", size = 14, color = bg }, spacer(),
      corner { at = "top_right", size = 14, color = bg }, wing("bottom_left", ic("wifi", 16, a), ic("volume_up", 16, a), ring { value = 0.78, size = 20, thick = 3, color = a, track = "#33403a" }) },
    row { justify = "center", align = "start", corner { at = "top_right", size = 14, color = bg }, wing("bottom", text { "09:41", size = 15, weight = 700, color = "#ecfccb" }), corner { at = "top_left", size = 14, color = bg } } }
end

B.sunset = function()
  return bar_layout { w = W, h = 38, pad_x = 16, bg = { "#ff512f", "#dd2476", "#7b2ff7", angle = 90 },
    left = row { gap = 12, ic("local_fire_department", 18, "#ffffff"), dots(5, "#ffffff", "#ffffff66", 8, 24) }, center = text { "golden hour in 23 min", color = "#ffffff", weight = 700 },
    right = row { gap = 12, bars { values = K.levels(16, 4), w = 84, h = 20, align = "center", color = "#ffffff", radius = 1.5 }, text { "09:41", weight = 800, color = "#ffffff" } } }
end

B.player = function()
  local g = "#a9b665"
  local at = (0.2 + now() / 9) % 1
  return bar_layout { w = W, h = 38, pad_x = 12, bg = "#1d2021", border = "#32302f",
    left = row { gap = 10, ic("skip_previous", 18, "#d4be98"), row { w = 26, h = 26, radius = 6, bg = "#34402f", justify = "center", ic("pause", 17, g) }, ic("skip_next", 18, "#d4be98") },
    center = stack { w = 420, h = 28, radius = 4, clip = true, bg = "#282828", border = "#3c3836", row { w = 420 * at, h = 28, bg = "#3a4733" }, row { pad_x = 10, gap = 8, h = 28, justify = "center", ic("music_note", 15, g), text { "Stormy night", weight = 600, color = "#ddc7a1" }, text { "The Wanderers", color = "#928374" } } },
    right = row { gap = 10, ic("volume_up", 16, g), slider { value = 0.3 + 0.5 * wave(1.8), w = 110, h = 8, radius = 4, color = g, track = "#3c3836" }, text { "09:41", weight = 600, color = "#ddc7a1" } } }
end

B.metro = function()
  local lines = { "#e4002b", "#ffc72c", "#00a651", "#0072ce", "#8f3f97" }
  local out, at = {}, step(0.47, 5)
  for i, c in ipairs(lines) do
    out[#out + 1] = row { w = 24, h = 24, radius = 12, bg = c, justify = "center", border = i == at and "#ffffff" or c, border_width = 3, text { tostring(i), size = 12, weight = 800, color = "#ffffff" } }
    if i < 5 then out[#out + 1] = row { w = 22, h = 4, bg = i < at and c or "#4a4a4a" } end
  end
  return bar_layout { w = W, h = 40, pad_x = 14, bg = "#111111", left = row(out), center = text { "Next stop: Workspace " .. at % 5 + 1, color = "#ffffff", weight = 700, font = "Inter" },
    right = row { gap = 10, text { "PLATFORM 2", size = 11, weight = 700, color = "#ffc72c", font = "Inter" }, text { "09:41", size = 16, weight = 700, color = "#ffc72c", font = "JetBrains Mono" } } }
end

B.sketch = function()
  local ink = "#1f2937"
  return bar_layout { w = W, h = 44, pad_x = 18, bg = "#fffdf5",
    left = row { gap = 14, text { "workspace no. " .. step(0.94, 4), font = "Caveat", size = 22, weight = 700, color = ink } }, center = text { "it's twenty to ten!", font = "Caveat", size = 24, weight = 700, color = "#dc2626", rotate = -2 },
    right = row { gap = 12, canvas { w = 54, h = 26, draw = { { "path", "M 3 5 Q 25 2 44 4 Q 47 13 45 22 Q 22 25 4 22 Q 1 13 3 5", ink, 2 }, { "path", "M 8 9 L 8 18 M 14 9 L 13 18 M 20 8 L 19 18 M 26 9 L 26 18 M 32 8 L 31 18", "#16a34a", 3 }, { "path", "M 47 10 L 51 10 L 51 17 L 47 17", ink, 2 } } }, text { "78% juice", font = "Caveat", size = 21, color = ink } } }
end
return B
