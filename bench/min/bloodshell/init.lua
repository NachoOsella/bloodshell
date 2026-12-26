-- La misma barra mínima que bench/min/quickshell/shell.qml: 25 elementos y un contador.
defaults { font = "JetBrainsMono Nerd Font", size = 14 }
local s = state { n = 0 }
local hz = tonumber(env.BENCH_HZ or "0") or 0
if hz > 0 then
  timer { every = math.floor(1000 / hz + 0.5), run = function() s.n = s.n + 1 end }
end

local function chip(label, w, bg, fg)
  return row { h = 22, w = w, pad_x = w and 0 or 8, radius = 3, bg = bg or "#282828", justify = "center",
    text { label, color = fg or "#d4be98" } }
end

local numbers = component(function()
  local out = {}
  for i = 1, 9 do
    local on = i - 1 == s.n % 9
    out[i] = chip(i, 24, on and "#333e34" or "#1d2021", on and "#a9b665" or "#928374")
  end
  return row { gap = 2, pad_left = 4, out }
end)

local counter = component(function()
  return chip(string.format("%05d", s.n % 100000), 80)
end)

window {
  name = "bar", namespace = "bench:bar", each = "monitor",
  anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function()
    local right = { gap = 2, pad_right = 4 }
    for i = 0, 13 do right[#right + 1] = chip("M" .. (i + 10)) end
    right[#right + 1] = counter()
    return bar_layout {
      bg = "#1d2021",
      left = numbers(),
      center = text { "Artist - Song", color = "#d4be98" },
      right = row(right),
    }
  end,
}
