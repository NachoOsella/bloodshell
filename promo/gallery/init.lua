-- The gallery: bars, widgets, notifications, menus and whole desktops in many styles, all of them in Lua.
--   bloodshell shot --eval 'show("bars", "neon", 1.2)' --window piece promo/gallery neon.png
defaults { font = "JetBrains Mono", size = 13, color = "#f4ece6" }
local K = require("kit")
local kinds = { bars = require("bars"), widgets = require("widgets"), notices = require("notices"), menus = require("menus"), desks = require("desks"), studio = require("studio"), boards = require("boards") }
-- With a width and a height, the piece goes in the middle of that space.
local space
function show(kind, name, t, w, h) K.film.kind, K.film.name, K.film.t, space = kind, name, t or 0, w and { w = w, h = h, justify = "center", align = "center" } end
function names(kind)
  local out = {}
  for name in pairs(kinds[kind]) do out[#out + 1] = name end
  table.sort(out)
  print(table.concat(out, " "))
end

window {
  name = "piece", layer = "overlay",
  view = function()
    if K.film.name ~= "" then
      local piece = kinds[K.film.kind][K.film.name]()
      if not space then return piece end
      return col { w = space.w, h = space.h, justify = "center", align = "center", piece }
    end
    -- Without a name, all of a kind.
    local list = {}
    for name in pairs(kinds[K.film.kind] or {}) do list[#list + 1] = name end
    table.sort(list)
    local out = { gap = 12, pad = 12, bg = "#5b5b60" }
    for _, name in ipairs(list) do if name ~= "lock" then out[#out + 1] = kinds[K.film.kind][name]() end end
    if K.film.kind == "bars" then return col(out) end
    out.w, out.wrap, out.align = 1320, true, "start"
    return row(out)
  end,
}
