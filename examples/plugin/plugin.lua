-- `bloodshell run .` shows it alone, with every place there is, and follows each change on save.
-- `bloodshell add .` puts it in your config, and `bloodshell docs plugins` tells the rest.
local open = state { on = false }

local function now() return time.format(settings.seconds and "%H:%M:%S" or "%H:%M") end

menu {
  name = "menu", anchor_to = "clock",
  visible = function() return open.on end,
  on_close = function() open.on = false end,
  items = function()
    return { time.format("%A, %d %B"), { "Copy the time", detail = now(), on_click = function() clipboard.copy(now()) end } }
  end,
}

return plugin {
  id = "you/clock", api = 1, name = "Clock", version = "0.1.0", author = "You",
  description = "The time in the bar, with a menu.",
  -- What it uses from outside. What is not here is not given to it, and whoever installs it reads this first.
  needs = { services = { "clipboard" } },
  -- `settings.seconds`. The window to change them is made from here.
  settings = { seconds = { type = "switch", default = false, label = "Show the seconds" } },
  slots = {
    ["bar.right"] = function() return chip { key = "clock", text = now(), on = open.on, on_click = function() open.on = not open.on end } end,
  },
}
