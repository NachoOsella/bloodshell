-- What was copied: the arrows select, Enter copies it again, Delete forgets it and Escape closes.
local theme = require("theme")
local ui = state { open = false, at = 1 }

-- Without this only what is copied with the menu open would be kept.
clipboard.keep("history")

local function toggle() ui.open, ui.at = not ui.open, 1 end
local function pick(e) if e then clipboard.pick(e.id); toggle() end end

local function entry(e, i)
  local on = i == ui.at
  return row {
    h = 52, pad_x = 12, gap = 12, radius = 7, cursor = "pointer", bg = on and theme.accent or nil, hover_bg = not on and theme.raised or nil,
    on_click = function() pick(e) end,
    e.image ~= "" and image { src = e.image, w = 72, h = 40, radius = 4, fit = "cover" } or nil,
    text { e.image ~= "" and "Image" or (e.text:gsub("%s+", " ")), color = on and theme.on_accent or nil, max_w = 380 },
    spacer(),
    text { time.format("%H:%M", e.time), size = 12, color = on and theme.on_accent or theme.dim, tnum = true },
  }
end

overlay {
  name = "clipboard", anchor = { "top" }, margin = { top = 180 }, width = 520, keyboard = "exclusive",
  visible = function() return ui.open end,
  on_key = function(key)
    local all = clipboard.history
    if key == "Escape" then toggle()
    elseif key == "Return" then pick(all[ui.at])
    elseif key == "Delete" and all[ui.at] then clipboard.remove(all[ui.at].id); ui.at = math.max(math.min(ui.at, #all - 1), 1)
    elseif key == "Down" or key == "Tab" then ui.at = math.min(ui.at + 1, math.max(#all, 1))
    elseif key == "Up" or key == "shift+Tab" then ui.at = math.max(ui.at - 1, 1) end
  end,
  view = function()
    local all = clipboard.history
    return col {
      pad = 10, gap = 8, bg = theme.bg, border = theme.line, radius = theme.radius,
      animate = 120, enter = { opacity = 0, y = 10 }, exit = { opacity = 0 },
      row {
        pad_x = 12, h = 28, text { "Clipboard", weight = 600 }, spacer(),
        #all > 0 and button { text = "Clear all", color = theme.accent, on_click = clipboard.clear } or nil,
      },
      #all > 0 and list { items = all, row = 52, h = 52 * math.min(#all, 7), selected = ui.at, render = entry }
        or row { h = 44, pad_x = 12, text { "Nothing was copied yet", color = theme.dim } },
    }
  end,
}
ipc.on("clipboard", "toggle", toggle)
