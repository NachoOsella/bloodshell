-- Shows for a moment when the volume or brightness changes, no matter where the change came from.
local theme = require("theme")
local osd = state { on = false, name = "", value = 0 }
local hide

local function show(name, value)
  osd.on, osd.name, osd.value = true, name, value
  if hide then hide:stop() end
  hide = timer(1400, function() osd.on = false end)
end

-- The first value received is the usual one, not a change.
local function follow(name, get)
  watch(get, function(now, before) if now and before then show(name, now) end end)
end
follow("Volume", function() return audio.available and (audio.muted and 0 or audio.volume) end)
follow("Brightness", function() return brightness.available and brightness.percent / 100 end)

overlay {
  name = "osd", anchor = { "bottom" }, margin = { bottom = 90 }, width = 280, click_through = true,
  visible = function() return osd.on end,
  view = function()
    return row {
      pad_x = 18, h = 46, gap = 14, bg = theme.bg, border = theme.line, radius = 23,
      animate = 140, enter = { opacity = 0, y = 8 }, exit = { opacity = 0 },
      text { osd.name, w = 74 },
      meter { value = osd.value, grow = 1, h = 6, radius = 3, track = theme.line, color = theme.accent, animate = 80 },
      text { math.floor(osd.value * 100 + 0.5) .. "%", w = 38, text_align = "end", tnum = true },
    }
  end,
}
