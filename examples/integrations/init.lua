-- Three things that bloodshell does not bring, each in a file of its own: the web, a command and D-Bus.
-- They only work while something shows them. From the compositor: bloodshell ipc call panel toggle
palette { seed = env.ACCENT or "#8839ef", dark = true }
defaults { font = "sans-serif", size = 13, color = "ink" }

local pieces = { require("weather"), require("containers"), require("units") }
local ui = state { open = true }

window {
  name = "panel", anchor = { "top", "right" }, margin = 12, width = 360,
  visible = function() return ui.open end,
  view = function()
    local shown = {}
    for i, piece in ipairs(pieces) do shown[i] = piece() or false end
    return col { gap = "gap", pad = "gap", radius = "radius_l", bg = "bg", border = "line", animate = 160, enter = { opacity = 0, y = -8 }, exit = { opacity = 0 }, shown }
  end,
}

ipc.on("panel", "toggle", function() ui.open = not ui.open end)
ipc.on("panel", "light", function() palette { dark = not palette.dark } end)
