-- Many pieces at once: every widget on one board, and every desktop.
local K = require("kit")
local widgets = require("widgets")
local B = {}
-- column, row, and the size in cells
local places = {
  player = { 0, 0, 2, 2 }, pulse = { 2, 0, 2, 1 }, toggles = { 2, 1, 2, 1 }, rings = { 4, 0, 1, 1 }, digital = { 4, 1, 1, 1 }, calendar = { 5, 0, 2, 2 }, weather = { 7, 0, 2, 1 }, gauge = { 9, 0, 1, 1 }, stock = { 7, 1, 2, 1 }, pet = { 9, 1, 1, 1 },
  notes = { 0, 2, 1, 1 }, analog = { 1, 2, 1, 1 }, tasks = { 0, 3, 2, 1 }, photo = { 2, 2, 2, 2 }, quote = { 4, 2, 2, 1 }, network = { 4, 3, 2, 1 }, moon = { 6, 2, 1, 1 }, space = { 6, 3, 1, 1 }, year = { 7, 2, 2, 1 }, sliders = { 9, 2, 1, 1 }, equalizer = { 7, 3, 2, 1 }, battery = { 9, 3, 1, 1 },
  battery_bars = { 0, 4, 2, 1 }, focus = { 2, 4, 1, 1 }, pomo_tabs = { 3, 4, 2, 1 }, cpu = { 5, 4, 1, 1 }, drop = { 6, 4, 1, 1 }, password = { 7, 4, 2, 1 }, disk = { 9, 4, 1, 1 },
}
B.widgets = function()
  local out = { w = 1608, h = 798 }
  for name, p in pairs(places) do
    local d = math.abs(p[1] + p[3] / 2 - 5) + math.abs(p[2] + p[4] / 2 - 2.5)
    -- From the center to the edges, one ring of cards after another.
    local u = math.max(0, math.min((K.now() - d * 0.14) / 0.42, 1))
    local s = 1 - (1 - u) ^ 3 * math.cos(u * 6.5)
    if u > 0 then out[#out + 1] = col { w = 1608, h = 798, align = "start", opacity = math.min(1, u * 2.5), pad = { math.max(0, p[2] * 162 + 90 * (1 - s) * (p[2] >= 2 and 1 or -1)), 0, 0, math.max(0, p[1] * 162 + 60 * (1 - s) * (p[1] >= 5 and 1 or -1)) }, widgets[name]() } end
  end
  return stack(out)
end
return B
