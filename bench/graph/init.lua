-- A scrolling chart with a translucent gradient. All 120 samples change every tick.
local s = state { tick = 0 }
timer { every = 16, run = function() s.tick = s.tick + 1 end }
window {
  name = "chart", anchor = { "top", "left" }, width = 960, height = 360,
  view = function()
    local data, t = {}, s.tick
    for i = 1, 120 do
      data[i] = 0.5 + math.sin((t + i) * 0.15) * 0.25 + math.sin((t + i) * 0.37) * 0.14
    end
    return graph { w = 960, h = 360, points = data, color = "#f9e2af", fill = { "#7daea3", "#7daea330" } }
  end,
}
