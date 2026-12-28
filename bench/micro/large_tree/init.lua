-- Many small nodes, one inside another: turning Lua tables into the tree, measuring it and drawing boxes and short
-- texts. Nothing depends on the machine or the time, so every run does the same.
local COLS, ROWS = 8, 14
defaults { font = "sans-serif", size = 11, color = "ink" }
theme { base = "#1e1e2e", card = "#313244", ink = "#cdd6f4", weak = "#a6adc8", accent = "#89b4fa", good = "#a6e3a1", bad = "#f38ba8" }
styles {
  card = { pad = 6, gap = 4, radius = 8, bg = "card", grow = 1, w = 0 },
  pill = { h = 14, pad_x = 5, radius = 7, align = "center" },
}

local function pill(label, color)
  return row { style = "pill", bg = color .. "/25", text { label, size = 9, color = color } }
end

local function card(n)
  local value = n * 37 % 100
  return col { key = "card" .. n, style = "card",
    row { gap = 4, row { w = 8, h = 8, radius = 4, bg = value > 50 and "good" or "bad" }, text { "Item " .. n, weight = 600 }, spacer(), pill(value .. "%", "accent") },
    row { gap = 4, col { gap = 1, text { "Reads", size = 9, color = "weak" }, text { n * 131 % 977 } },
      col { gap = 1, text { "Writes", size = 9, color = "weak" }, text { n * 71 % 877 } }, spacer(), row { gap = 2, pill("on", "good"), pill("x" .. n % 9, "bad") } },
    stack { row { h = 4, radius = 2, bg = "base" }, row { h = 4, radius = 2, bg = "accent", w_frac = value / 100 } },
  }
end

window {
  name = "tree", width = 1920, height = 1080,
  view = function()
    local lines = { w = 1920, h = 1080, pad = 8, gap = 6, bg = "base" }
    for y = 1, ROWS do
      local line = { gap = 6 }
      for x = 1, COLS do line[x] = card((y - 1) * COLS + x) end
      lines[y] = row(line)
    end
    return col(lines)
  end,
}
