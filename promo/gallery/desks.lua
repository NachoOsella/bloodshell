-- Nine desktops of 960x540: the same program, another folder of Lua each time.
local K = require("kit")
local bars, widgets, notices, menus = require("bars"), require("widgets"), require("notices"), require("menus")
local now, go = K.now, K.go
local D = {}

-- A node at a place, coming in from `dx`, `dy` after `wait`.
local function at(x, y, node, wait, dx, dy)
  local u = go(wait or 0, 0.5)
  return col { w = 960, h = 540, opacity = math.min(1, u * 1.6), pad = { math.max(0, y + (dy or 0) * (1 - u)), 0, 0, math.max(0, x + (dx or 0) * (1 - u)) }, align = "start", node }
end
local function desk(wall, more)
  local out = { w = 960, h = 540, clip = true, image { src = K.img(wall), w = 960, h = 540, fit = "cover" } }
  for _, n in ipairs(more) do out[#out + 1] = n end
  return stack(out)
end
local function clock(s, more) more.w, more.text_align = more.w or 960, "center"; table.insert(more, 1, s); return text(more) end

D.crimson = function() return desk("wall_blood", { at(0, 0, bars.crimson()), at(40, 92, widgets.pulse(), 0.05, 0, 60), at(40, 254, widgets.digital(), 0.1, 0, 60), at(202, 254, widgets.rings(), 0.15, 0, 60), at(40, 416, menus.osd(), 0.2, 0, 60), at(564, 92, notices.crimson(), 0.3, 200), at(564, 190, notices.music(), 0.4, 200) }) end
D.dusk = function() return desk("wall_dusk", { at(0, 0, bars.glass()), at(56, 120, clock("9:41", { w = 460, font = "Fraunces", size = 150, weight = 300, color = "#ffffffee", leading = 1 }), 0.05, 0, 40), at(56, 282, clock("the sun is going down in El Chaltén", { w = 460, font = "Fraunces", italic = true, size = 20, color = "#ffe4d6" }), 0.15, 0, 30), at(0, 446, bars.dock(), 0.2, 0, 60), at(584, 66, notices.message(), 0.4, 200) }) end
D.forest = function() return desk("wall_forest", { at(0, 0, bars.pills()), at(562, 74, menus.control(), 0.1, 200), at(40, 74, widgets.weather(), 0.15, 0, 50), at(40, 236, widgets.analog(), 0.2, 0, 50), at(202, 236, widgets.battery(), 0.25, 0, 50), at(40, 398, notices.calendar(), 0.35, 0, 90) }) end
D.paper = function() return desk("wall_paper", { at(0, 0, bars.paper()), at(48, 86, widgets.calendar(), 0.05, 0, 60), at(372, 86, widgets.focus(), 0.12, 0, 60), at(372, 248, widgets.notes(), 0.18, 0, 60), at(562, 86, notices.paper(), 0.3, 200), at(562, 196, menus.clipboard(), 0.4, 200) }) end
D.neon = function() return desk("wall_grid", { at(0, 0, bars.neon()), at(0, 150, clock("23:41", { font = "Orbitron", size = 128, weight = 700, color = "#22e6ff", leading = 1, shadow = { blur = 30, color = "#22e6ff" } }), 0.05), at(40, 352, widgets.network(), 0.1, 0, 80), at(364, 352, widgets.cpu(), 0.15, 0, 80), at(526, 352, widgets.space(), 0.2, 0, 80), at(688, 352, widgets.gauge(), 0.25, 0, 80), at(574, 74, notices.neon(), 0.35, 200) }) end
D.brutal = function() return desk("wall_acid", { at(0, 0, bars.brutal()), at(40, 90, widgets.quote(), 0.05, 0, 60), at(40, 252, widgets.equalizer(), 0.1, 0, 60), at(560, 90, notices.brutal(), 0.25, 200), at(400, 250, text { "09:41", font = "Rubik Mono One", size = 116, elide = false, color = "#000000", leading = 1 }, 0.15, 200) }) end
D.pixel = function() return desk("wall_pixel", { at(0, 0, bars.pixel()), at(0, 190, clock("9:41", { font = "Press Start 2P", size = 84, color = "#ffffff", leading = 1 }), 0.05), at(405, 330, widgets.pet(), 0.1, 0, 60), at(570, 84, notices.pixel(), 0.3, 200) }) end
D.tty = function()
  local log, lines = { "bloodshell: one process", "bar ............ ok", "notifications .. ok", "launcher ....... ok", "lock screen .... ok", "sound .......... ok", "network ........ ok", "ready." }, { gap = 0 }
  for i, s in ipairs(log) do if now() * 9 > i then lines[#lines + 1] = text { s, font = "VT323", size = 26, color = "#7CFF6B", leading = 1.05 } end end
  return stack { w = 960, h = 540, bg = "#020602", at(0, 0, bars.tty()), at(40, 84, col(lines)), at(500, 360, text { "09:41", font = "VT323", size = 190, color = "#7CFF6B", leading = 0.8 }), at(560, 84, notices.tty(), 0.3) }
end
D.nord = function() return desk("wall_ice", { at(0, 0, bars.nord()), at(48, 88, menus.mixer(), 0.05, 0, 60), at(412, 88, menus.network(), 0.12, 0, 60), at(764, 88, widgets.moon(), 0.2, 200), at(764, 250, widgets.disk(), 0.26, 200) }) end
return D
