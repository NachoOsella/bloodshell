-- Launchers, control centers, players, the lock screen: what opens over the desktop.
local K = require("kit")
local ic, now, step, go, wave = K.ic, K.now, K.step, K.go, K.wave
local M = {}
local RED, INK, WEAK = "#DC1F3A", "#f4ece6", "#8f7a78"

M.launcher = function()
  local apps_ = { { "terminal", "Terminal", "#111827" }, { "palette", "Theme studio", "#a21caf" }, { "thermostat", "Temperature", "#ea580c" }, { "text_fields", "Text editor", "#2563eb" }, { "table_chart", "Tables", "#16a34a" }, { "toys_fan", "Turbine", "#0891b2" } }
  local typed = ("t"):sub(1, math.floor(now() * 4))
  local at, rows = math.min(6, 1 + math.floor(math.max(0, now() - 0.5) / 0.235)), { gap = 3 }
  for i, a in ipairs(apps_) do rows[i] = row { h = 44, pad_x = 10, gap = 12, radius = 10, bg = i == at and RED or nil, row { w = 28, h = 28, radius = 8, bg = a[3], justify = "center", ic(a[1], 18, "#ffffff") }, text { a[2], size = 14, weight = i == at and 700 or 500 }, spacer(), i == at and ic("keyboard_return", 16, "#ffffff") or text { "App", size = 11, color = WEAK } } end
  return col { w = 460, pad = 12, gap = 10, radius = 18, bg = "#120a0c", border = "#4a1420", row { h = 46, pad_x = 12, gap = 12, radius = 12, bg = "#ffffff0c", ic("search", 20, RED), text { typed, size = 17 }, row { w = 2, h = 22, bg = RED }, #typed == 0 and text { "Search anything", size = 17, color = WEAK } or nil }, col(rows) }
end
M.control = function()
  local function tile(icon, name, sub, on, c) return row { w = 158, h = 62, pad_x = 14, gap = 12, radius = 31, bg = on and c or "#ffffff10", ic(icon, 22, on and "#0f1210" or INK), col { gap = 0, text { name, size = 13, weight = 700, color = on and "#0f1210" or INK }, text { sub, size = 11, color = on and "#0f1210bb" or "#93a39a" } } } end
  local function level(icon, v) return stack { w = 326, h = 46, radius = 23, clip = true, bg = "#ffffff10", meter { value = v, w = 326, h = 46, radius = 23, color = "#b9f27c", track = "#00000000" }, row { h = 46, pad_x = 15, ic(icon, 20, "#0f1210") } } end
  local on = now() > 0.7
  return col { w = 358, pad = 16, gap = 10, radius = 34, bg = "#101312", border = "#2b352f", row { pad = { 2, 6, 6, 6 }, text { "Good morning", size = 20, weight = 700, font = "Geist" }, spacer(), ic("settings", 20, "#93a39a"), spacer(12), ic("power_settings_new", 20, "#93a39a") },
    row { gap = 10, tile("wifi", "Wi-Fi", "Home 5G", true, "#b9f27c"), tile("bluetooth", "Bluetooth", on and "Headset" or "Off", on, "#b9f27c") }, row { gap = 10, tile("do_not_disturb_on", "Focus", "Until 11:00", false), tile("eco", "Saver", on and "On" or "Off", on, "#b9f27c") }, level("volume_up", 0.3 + 0.5 * wave(2.2)), level("brightness_6", 0.4 + 0.45 * wave(1.6, 2)) }
end
M.lock = function()
  local dots = { gap = 12, h = 14, justify = "center" }
  for i = 1, 6 do dots[i] = K.dot(13, i <= math.floor(now() * 5) and "#ffffff" or "#ffffff44") end
  return stack { w = 960, h = 540, image { src = K.img("wall_ice"), w = 960, h = 540, fit = "cover" }, col { w = 960, h = 540, align = "center", pad_top = 64, gap = 2, text { "Saturday, 27 December", size = 19, weight = 600, font = "Inter", color = "#ffffff" }, text { "9:41", size = 124, weight = 700, font = "Inter", color = "#ffffffee", leading = 1.05 }, spacer(), image { src = K.img("face1"), w = 58, h = 58, radius = 29 }, spacer(8), text { "Welcome back", weight = 700, size = 15, color = "#ffffff" }, spacer(12), row(dots), spacer(44) } }
end
M.power = function()
  local at, out = step(0.47, 5), { gap = 14 }
  for i, p in ipairs { { "lock", "Lock" }, { "bedtime", "Sleep" }, { "logout", "Log out" }, { "restart_alt", "Restart" }, { "power_settings_new", "Shut down" } } do
    out[i] = col { w = 118, h = 134, radius = 20, justify = "center", align = "center", gap = 12, bg = i == at and RED or "#160c0e", border = i == at and "#ff6a7c" or "#3a1018", ic(p[1], 42, i == at and "#ffffff" or RED), text { p[2], size = 13, weight = 600, color = i == at and "#ffffff" or WEAK } }
  end
  return row(out)
end
M.osd = function()
  local v = 0.2 + 0.7 * go(0.1, 1.2)
  return row { w = 320, h = 62, pad_x = 20, gap = 16, radius = 31, bg = "#0b0607ee", border = "#5a1020", ic(v > 0.5 and "volume_up" or "volume_down", 26, RED), meter { value = v, grow = 1, h = 10, radius = 5, color = { "#ff6a7c", RED, angle = 270 }, track = "#ffffff18" }, text { tostring(math.floor(v * 100)), font = "Anton", size = 24, w = 32, text_align = "end" } }
end
M.network = function()
  local out = { pad = 14, gap = 5, w = 340, radius = 8, bg = "#1d2021", border = "#3c3836", row { pad = { 2, 4, 8, 4 }, text { "Network", size = 17, weight = 600, color = "#ddc7a1" }, spacer(), now() < 0.8 and spinner { size = 16, color = "#a9b665" } or nil, spacer(10), switch { on = true, color = "#a9b665", track = "#3c3836" } } }
  for i, n in ipairs { { "Home 5G", "Connected", 4 }, { "Open cafe", "Open", 3 }, { "Batcave", "WPA3", 3 }, { "Pretty Fly for a Wi-Fi", "WPA2", 2 }, { "Neighbour 2.4", "WPA2", 1 } } do
    if now() > (i - 1) * 0.2 then out[#out + 1] = row { h = 44, pad_x = 12, gap = 12, radius = 6, bg = i == 1 and "#34402f" or "#282828", ic(n[3] > 3 and "signal_wifi_4_bar" or n[3] > 2 and "network_wifi_3_bar" or n[3] > 1 and "network_wifi_2_bar" or "network_wifi_1_bar", 19, i == 1 and "#a9b665" or "#d4be98"), text { n[1], size = 13, weight = 600, color = "#ddc7a1" }, spacer(), text { n[2], size = 11, color = "#928374" } } end
  end
  return col(out)
end
M.clipboard = function()
  local out = { w = 340, pad = 14, gap = 8, radius = 16, bg = "#fbf6ef", border = "#e2d3bd", row { gap = 8, ic("content_paste", 18, "#d9583b"), text { "Clipboard", font = "Geist", size = 16, weight = 700, color = "#1c0f10" } } }
  for i, s in ipairs { 'git commit -m "first blood"', "#DC1F3A", "Three open items for January", "https://localhost:3000" } do out[#out + 1] = row { h = 38, pad_x = 12, gap = 10, radius = 10, bg = i == step(0.47, 4) and "#ffd9cf" or "#f0e6d8", i == 2 and row { w = 18, h = 18, radius = 5, bg = RED } or nil, text { s, size = 12, color = "#3b2a20" } } end
  return col(out)
end
M.mixer = function()
  local out = { w = 340, pad = 16, gap = 14, radius = 20, bg = "#0d1117", border = "#30363d", text { "Mixer", size = 17, weight = 700, font = "Geist", color = "#e6edf3" } }
  for i, a in ipairs { { "music_note", "Music", "#f778ba" }, { "videocam", "Call", "#3fb950" }, { "sports_esports", "Game", "#a371f7" }, { "language", "Browser", "#58a6ff" } } do out[#out + 1] = row { gap = 12, row { w = 36, h = 36, radius = 11, bg = a[3] .. "30", justify = "center", ic(a[1], 20, a[3]) }, col { grow = 1, gap = 6, row { text { a[2], size = 12, weight = 600, color = "#e6edf3" }, spacer(), bars { values = K.levels(10, i), w = 48, h = 12, color = a[3], radius = 1 } }, slider { value = 0.25 + 0.6 * wave(1.6 + i * 0.3, i), h = 7, radius = 4, color = a[3], track = "#30363d" } } } end
  return col(out)
end
M.switcher = function()
  local at, out = step(0.47, 4), { gap = 14, pad = 18, radius = 24, bg = "#0a0a0eee", border = "#ffffff1c" }
  for i, w in ipairs { { "wall_grid", "Terminal", "terminal" }, { "wall_forest", "Photos", "image" }, { "wall_paper", "Writer", "edit_note" }, { "wall_ice", "Browser", "language" } } do out[i] = col { gap = 8, align = "center", image { src = K.img(w[1]), w = 176, h = 110, radius = 12, fit = "cover", border = i == at and RED or "#ffffff18", border_width = i == at and 3 or 1 }, row { gap = 6, ic(w[3], 15, i == at and RED or WEAK), text { w[2], size = 12, weight = 600, color = i == at and INK or WEAK } } } end
  return row(out)
end
M.emoji = function()
  local names_, out, at = { "mood", "favorite", "bolt", "rocket_launch", "skull", "local_fire_department", "bug_report", "coffee", "pets", "celebration", "eco", "sunny", "bloodtype", "music_note", "star", "ac_unit", "visibility", "cake", "diamond", "savings" }, { cols = 5, gap = 8 }, step(0.235, 20)
  for i, n in ipairs(names_) do out[i] = row { h = 48, radius = 14, justify = "center", bg = i == at and "#ffe600" or "#ffffff0e", ic(n, 26, i == at and "#120a0b" or INK) } end
  return col { w = 320, pad = 16, gap = 12, radius = 22, bg = "#17171c", border = "#ffffff18", text { "Pick a symbol", size = 14, weight = 700 }, grid(out) }
end
return M
