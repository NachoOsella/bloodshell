-- What can be drawn: gradients, shadows, turned text, free shapes and blur. A window in the center.
defaults { font = "sans-serif", size = 14, color = "#1c1c28" }

local function card(title, ...)
  return col {
    w = 230, h = 180, pad = 16, gap = 12, radius = 16, bg = "#ffffffd9", border = "#ffffff",
    shadow = { y = 8, blur = 24, color = "#20204040" }, text { title, weight = 700 }, ...,
  }
end

local function star(x, y, radius)
  local points = {}
  for i = 0, 9 do
    local r, a = i % 2 == 0 and radius or radius * 0.45, i * math.pi / 5
    points[#points + 1], points[#points + 2] = x + r * math.sin(a), y - r * math.cos(a)
  end
  return points
end

local clock = component(function()
  local minutes = tonumber(time.format("%H")) * 60 + tonumber(time.format("%M"))
  local draw = { { "circle", 60, 60, 54, { "#ffffff", "#dfe3f5" }, shadow = { y = 4, blur = 12, color = "#00000055" } } }
  for hour = 1, 12 do
    local a = hour * math.pi / 6
    draw[#draw + 1] = { "text", 60 + 43 * math.sin(a), 60 - 43 * math.cos(a), hour, "#555566", size = 10, weight = 700, rotate = hour * 30 }
  end
  local function hand(turns, length, color, thickness)
    local a = turns * 2 * math.pi
    draw[#draw + 1] = { "line", 60, 60, 60 + length * math.sin(a), 60 - length * math.cos(a), color, thickness, shadow = { y = 2, blur = 3 } }
  end
  hand(minutes / 720, 22, "#1c1c28", 5)
  hand(minutes / 60, 34, "#e0312a", 3)
  return canvas { w = 120, h = 120, draw = draw }
end)

local WAVE = "M 0 70 C 35 10 60 100 100 45 S 165 15 198 35"

window {
  name = "drawing", width = 860, height = 520, layer = "top",
  view = function()
    -- The shadow is drawn outside the box, so the window has to be larger.
    return col { w = 860, h = 520, pad = 30, col {
      w = 800, h = 460, pad = 30, gap = 26, radius = 28, justify = "center", blur = true,
      bg = { "#c9d6ffcc", "#e8e4f0cc", "#ffd9c0cc", angle = 120 }, shadow = { y = 6, blur = 20 },
      row { gap = 25, justify = "center",
        card("Gradients", row { gap = 12,
          col { w = 52, h = 52, radius = 12, bg = { "#ff512f", "#dd2476" } },
          col { w = 52, h = 52, bg = { "#ffe259", "#ffa751", "#ffa75100", radial = true } },
          col { w = 52, h = 52, radius = 12, border_width = 4, border = { "#00c6ff", "#0072ff", angle = 45 } },
        }, text { "Also in text", size = 24, weight = 800, color = { "#8e2de2", "#ff6a00", angle = 90 } }),
        card("Shadows", row { gap = 26, pad_x = 8, h = 60,
          col { w = 40, h = 40, radius = 8, bg = "#ffffff", shadow = { y = 2, blur = 6 } },
          col { w = 40, h = 40, radius = 20, bg = "#ffffff", shadow = { blur = 18, spread = 3, color = "#0072ffcc" } },
          col { w = 40, h = 40, bg = "#ffffff", shadow = { x = 6, y = 6, color = "#1c1c28" } },
        }, text { "Also in text", size = 24, weight = 800, color = "#ffffff", shadow = { y = 2, blur = 7, color = "#000000aa" } }),
        card("Turned text", row { h = 110, gap = 14,
          text { "upwards", rotate = 270, size = 18 }, text { "downwards", rotate = 90, size = 18 },
          text { "any angle", rotate = -30, size = 18, weight = 700, color = "#0072ff" },
        }),
      },
      row { gap = 25, justify = "center",
        card("Polygons", canvas { w = 198, h = 115, draw = {
          { "polygon", star(52, 55, 48), { "#f7971e", "#ffd200" }, shadow = { y = 5, blur = 10, color = "#a0500077" } },
          { "polygon", { 130, 12, 190, 45, 142, 100 }, "#0072ff", 3 },
        } }),
        card("Curves", canvas { w = 198, h = 115, draw = {
          { "path", WAVE .. " L 198 110 L 0 110 Z", { "#00c6ff", "#00c6ff00" } }, { "path", WAVE, "#0072ff", 3 },
        } }),
        row { w = 230, h = 180, justify = "center", clock {} },
      },
    } }
  end,
}
