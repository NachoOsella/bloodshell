-- What a finger does, in a column at the top left: a button, a slider, a list, a button in a scroll and a menu.
defaults { font = "monospace", size = 14, color = "#ffffff" }
local said, ui = {}, state { menu = false }
local function say(what) said[#said + 1] = what end
local rows = {}
for i = 1, 20 do rows[i] = i end

window {
  name = "main", anchor = { "top", "left" }, width = 200, height = 400,
  view = function()
    return col {
      w = 200, h = 400, bg = "#000000",
      button { key = "both", h = 50, bg = "#202020", hover_bg = "#00ff00", on_click = function(x, y) say("click " .. x .. "," .. y) end, on_right_click = function() say("right") end },
      row { h = 50, bg = "#303030", on_drag = function(x, _, stage) say(stage .. " " .. math.floor(x * 100 + 0.5)) end },
      list { h = 200, w = 200, row = 50, items = rows, render = function(i)
        return button { h = 50, bg = i % 2 == 0 and "#0000ff" or "#ff0000", on_click = function() say("row " .. i) end }
      end },
      button { key = "menu", h = 50, bg = "#404040", on_click = function() ui.menu = not ui.menu end },
      button { h = 50, bg = "#505050", on_click = function() say("plain") end, on_hover = function(on) say(on and "in" or "out") end },
    }
  end,
}
popup {
  name = "menu", parent = "main", anchor_to = "menu", side = "right", width = 100, height = 50, keyboard = true,
  visible = function() return ui.menu end, on_close = function() ui.menu = false; say("closed") end,
  view = function() return row { w = 100, h = 50, bg = "#ff00ff", on_click = function() say("inside") end } end,
}
ipc.on("t", "said", function() local all = table.concat(said, "|"); said = {}; return all end)
ipc.on("t", "menu", function() return ui.menu end)
