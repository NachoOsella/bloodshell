-- What costs per pixel: rounded borders, gradients, shadows, arcs, graphs and curves. Few nodes and almost no text.
defaults { font = "sans-serif", size = 11, color = "#1c1c28" }
local COLORS = { "#ff512f", "#dd2476", "#ffe259", "#ffa751", "#00c6ff", "#0072ff", "#8e2de2", "#4a00e0", "#a9b665" }
local function color(i) return COLORS[i % #COLORS + 1] end
local SIZE = 98

local function box(i)
  return col { w = SIZE, h = SIZE, radius = 4 + i % 5 * 8, border_width = 1 + i % 4, border = { color(i), color(i + 3), angle = i * 30 },
    bg = { color(i + 1), color(i + 2), "#ffffff", angle = i * 45 % 360 }, shadow = { y = 4, blur = 6 + i % 4 * 5, spread = i % 3, color = "#00000080" } }
end
local function radial(i)
  return col { w = SIZE, h = SIZE, radius = SIZE / 2, bg = { color(i), color(i + 4) .. "80", "#ffffff00", radial = true }, border = "#ffffff80", border_width = 2,
    shadow = { x = 3, y = 3, blur = 16, color = color(i) .. "aa" } }
end
local function arcs(i)
  local draw = {}
  for k = 1, 5 do
    local r = 8 * k + 4
    draw[#draw + 1] = { "arc", 49, 49, r, 0, 1, "#00000022", 5 }
    draw[#draw + 1] = { "arc", 49, 49, r, k / 10, k / 10 + (i + k) % 7 / 8 + 0.1, color(i + k), 5 }
  end
  draw[#draw + 1] = { "circle", 49, 49, 6, { color(i), color(i + 1) }, shadow = { y = 2, blur = 6, color = "#00000088" } }
  return canvas { w = SIZE, h = SIZE, draw = draw }
end
local function plot(i)
  local points = {}
  for k = 1, 60 do points[k] = 0.5 + 0.45 * math.sin(k * (i % 7 + 2) / 12) end
  return graph { points = points, w = SIZE, h = SIZE, color = color(i), fill = { color(i) .. "cc", color(i) .. "00" } }
end
local function curves(i)
  local star = {}
  for k = 0, 9 do
    local r, a = k % 2 == 0 and 30 or 13, k * math.pi / 5 + i
    star[#star + 1], star[#star + 2] = 49 + r * math.sin(a), 40 - r * math.cos(a)
  end
  return canvas { w = SIZE, h = SIZE, draw = {
    { "path", "M 0 70 C 20 10 35 100 55 45 S 80 15 98 35 L 98 98 L 0 98 Z", { color(i), color(i) .. "20" } },
    { "path", "M 0 70 C 20 10 35 100 55 45 S 80 15 98 35", color(i + 2), 3 },
    { "polygon", star, { color(i + 4), color(i + 5) }, shadow = { y = 3, blur = 8, color = "#00000077" } },
    { "line", 6, 92, 92, 78, color(i + 6), 4 }, { "rect", 6, 6, 24, 14, color(i + 7), 5 },
  } }
end
local KINDS = { box, radial, arcs, plot, curves }

window {
  name = "effects", width = 1920, height = 1080,
  view = function()
    local lines = { w = 1920, h = 1080, pad = 24, gap = 18, bg = { "#c9d6ff", "#e8e4f0", "#ffd9c0", angle = 120 } }
    for y = 1, 9 do
      local line = { gap = 18 }
      for x = 1, 16 do
        local i = (y - 1) * 16 + x
        line[x] = KINDS[(x + y) % #KINDS + 1](i)
      end
      lines[y] = row(line)
    end
    return col(lines)
  end,
}
