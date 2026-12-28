-- One with everything: settings, a module, its own styles, a window and requests.
local parts = require "parts.label"
leaked = "only here"
string.format = function() return "mine" end
styles { chip = { bg = "#202020" } }
local open = state { on = false }
local stored = persist("seen", { n = 0 })
local ticks = service { name = "ticks", defaults = { n = 0 }, run = function(self) self.n = self.n + 1 end }
popup { name = "menu", anchor_to = "ana-chip", visible = function() return open.on end, view = function() return text { "menu of " .. settings.city, key = "inside" } end }
ipc.on("open", function() open.on = not open.on; stored.n = stored.n + 1 end)
ipc.on("seen", function() return stored.n .. " " .. string.format("x") end)
return plugin {
  id = "ana/chip", api = 1, name = "Chip", version = "1.0", description = "Says where you are.",
  needs = { services = { "battery" } },
  settings = {
    city = { type = "text", default = "Córdoba", label = "City", order = 1 },
    size = { type = "number", default = 5, min = 1, max = 9 },
    unit = { type = "choice", default = "c", options = { "c", "f" } },
  },
  slots = {
    ["bar.right"] = function(info) return row { key = "ana-chip", style = "chip", parts.label(settings.city, info.monitor, ticks.n) } end,
    launcher = function(q) return "chip:" .. q end,
  },
}
