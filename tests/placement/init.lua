-- Menus on every side of vertical and horizontal bars, one hanging from another, and clicks through the gaps.
defaults { font = "sans-serif", size = 14, color = "#d4be98" }
local s = state { sub = false, menus = true, above = 0, below = 0 }
window {
  name = "side", anchor = { "top", "bottom", "left" }, width = 60, reserve = true,
  view = function()
    return col { bg = "#1d2021", spacer(200), row { key = "a", h = 40, bg = "#504945" }, spacer(200), row { key = "b", h = 40, bg = "#504945" } }
  end,
}
local function menu(name, align, anchor, color)
  popup {
    name = name, parent = "side", align = align, anchor_to = anchor, offset = 10, width = 120, height = 90,
    visible = function() return s.menus end,
    view = function() return col { bg = color, spacer(50), row { key = "more", h = 20 } } end,
  }
end
menu("start", "start", "a", "#ff0000")
menu("end", "end", "b", "#00ff00")
popup {
  name = "sub", parent = "start", anchor_to = "more", align = "start", width = 100, height = 60, visible = function() return s.sub end,
  view = function() return col { bg = "#0000ff" } end,
}
window { name = "bottom", anchor = { "bottom" }, width = 400, height = 30, view = function() return row { bg = "#1d2021", row { key = "z", w = 60, h = 30 } } end }
popup { name = "up", parent = "bottom", side = "top", align = "start", anchor_to = "z", width = 200, height = 40, view = function() return row { bg = "#ffff00" } end }

window { name = "floor", anchor = { "top", "right" }, width = 400, height = 300, view = function() return row { bg = "#222222", w = 400, h = 300, on_click = function() s.below = s.below + 1 end } end }
overlay {
  name = "holes", anchor = { "top", "right" }, width = 400, height = 300, click_through = "background",
  view = function() return row { align = "start", row { w = 100, h = 100, bg = "#ff00ff", on_click = function() s.above = s.above + 1 end } } end,
}
ipc.on("t", "sub", function() s.sub = not s.sub end)
ipc.on("t", "menus", function() s.menus = not s.menus end)
ipc.on("t", "clicks", function() return s.above .. " " .. s.below end)
ipc.on("t", "monitor", function() local m = monitors.list[1]; return #monitors.list .. " " .. m.width .. "x" .. m.height .. "+" .. m.x .. "+" .. m.y .. " " .. m.scale .. " " .. m.refresh end)
