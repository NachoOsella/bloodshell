-- Los programas que dejan un ícono en la bandeja, y su menú.
local theme = require("theme")
local open = state { id = "", monitor = "" }

local function close()
  if open.id ~= "" then tray.close_menu(open.id) end
  open.id = ""
end
local function show(id, monitor)
  close()
  tray.open_menu(id)
  open.id, open.monitor = id, monitor.name
end

local function entry(item)
  if item.separator then return row { h = 1, bg = theme.line } end
  local mark = item.toggle ~= "" and (item.checked and "✓" or " ") or nil
  return row {
    h = 28, pad_x = 10, gap = 8, radius = 6, opacity = item.enabled and 1 or 0.5,
    hover_bg = item.enabled and theme.hover or nil, cursor = item.enabled and "pointer" or nil,
    on_click = item.enabled and not item.submenu and function() tray.menu_click(open.id, item.id); close() end or nil,
    mark and text { mark, w = 12 }, text { item.label },
  }
end

-- Los submenús van abiertos, con sangría.
local function entries(items, out, depth)
  for _, item in ipairs(items) do
    if item.visible then
      out[#out + 1] = row { pad_left = depth * 12, col { grow = 1, entry(item) } }
      if item.submenu then entries(item.children, out, depth + 1) end
    end
  end
  return out
end

popup {
  name = "tray", parent = "bar", each = "monitor", anchor_to = function() return open.id end, offset = 6, width = 220, keyboard = true,
  visible = function(monitor) return open.id ~= "" and open.monitor == monitor.name and tray.menus[open.id] ~= nil end,
  on_close = close,
  view = function()
    local menu = tray.menus[open.id]
    return col(entries(menu and menu.children or {}, {
      pad = 6, gap = 2, bg = theme.bg, border = theme.line, radius = theme.radius, animate = 120, enter = { opacity = 0, y = -6 }, exit = { opacity = 0 },
    }, 0))
  end,
}

return function(monitor)
  local icons = { gap = 2 }
  for _, item in ipairs(tray.items) do
    if item.status ~= "Passive" then
      local function menu() show(item.id, monitor) end
      icons[#icons + 1] = button {
        key = item.id, w = 24, h = 24, radius = 6, hover_bg = theme.hover, image { src = apps.icon(item.icon) or item.icon, w = 16, h = 16 },
        on_click = item.only_menu and menu or function() tray.activate(item.id, 0, 0) end,
        on_right_click = item.menu and menu or function() tray.context_menu(item.id, 0, 0) end,
        on_middle_click = function() tray.secondary(item.id, 0, 0) end,
        on_wheel = function(steps) tray.scroll(item.id, steps) end,
      }
    end
  end
  return row(icons)
end
