-- Launcher: typing filters, the arrows select, Enter opens and Escape closes.
local theme = require("theme")

return function(ui)
  local find = state { text = "", at = 1 }

  -- First the ones that start with what was typed, then the ones that contain it somewhere else.
  local function matches()
    local want = find.text:lower()
    local first, rest = {}, {}
    for _, app in ipairs(apps.list) do
      local at = app.name:lower():find(want, 1, true)
      if at == 1 then first[#first + 1] = app
      elseif at or app.generic:lower():find(want, 1, true) then rest[#rest + 1] = app end
    end
    for _, app in ipairs(rest) do first[#first + 1] = app end
    return first
  end
  local function toggle() ui.launcher, find.text, find.at = not ui.launcher, "", 1 end
  local function open(app) if app then apps.launch(app.id); toggle() end end

  local function entry(app, i)
    local on = i == find.at
    local path = apps.icon(app.icon)
    return row {
      h = 44, pad_x = 12, gap = 12, radius = 7, cursor = "pointer", bg = on and theme.accent or nil, hover_bg = not on and theme.raised or nil,
      on_click = function() open(app) end,
      path and image { src = path, w = 24, h = 24 } or row { w = 24, h = 24, radius = 6, bg = theme.line },
      text { app.name, color = on and theme.on_accent or nil, weight = on and 600 or nil },
      spacer(),
      text { app.generic, size = 12, color = on and theme.on_accent or theme.dim, max_w = 180 },
    }
  end

  overlay {
    name = "launcher", anchor = { "top" }, margin = { top = 180 }, width = 520, keyboard = "exclusive",
    visible = function() return ui.launcher end,
    on_key = function(key)
      local n = #matches()
      if key == "Escape" then toggle()
      elseif key == "Down" or key == "Tab" then find.at = math.min(find.at + 1, math.max(n, 1))
      elseif key == "Up" or key == "shift+Tab" then find.at = math.max(find.at - 1, 1) end
    end,
    view = function()
      local found = matches()
      return col {
        pad = 10, gap = 8, bg = theme.bg, border = theme.line, radius = theme.radius,
        animate = 120, enter = { opacity = 0, y = 10 }, exit = { opacity = 0 },
        input {
          text = find.text, placeholder = "Open a program", placeholder_color = theme.dim, focus = true, h = 40, pad_x = 12, size = 16,
          on_change = function(t) find.text, find.at = t, 1 end, on_submit = function() open(matches()[find.at]) end,
        },
        #found > 0 and list { items = found, row = 44, h = 44 * 7, selected = find.at, render = entry }
          or row { h = 44, pad_x = 12, text { "No program has that name", color = theme.dim } },
      }
    end,
  }
  ipc.on("launcher", "toggle", toggle)
end
