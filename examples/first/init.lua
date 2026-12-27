-- A bar to start with. It reloads by itself on save. AGENTS.md says how to check it and see it.
defaults { font = "sans-serif", size = 13, color = "text" }
theme { base = "#1e1e2e", text = "#cdd6f4", weak = "#7f849c", accent = "#89b4fa" }
styles { chip = { h = 22, pad_x = 8, radius = 6, hover_bg = "text/10", animate = 120 } }

local ui = state { menu = false }

local function workspaces(monitor)
  local out = { gap = 2 }
  for _, w in ipairs(wm.workspaces) do
    if w.monitor == monitor.name then
      out[#out + 1] = button {
        key = "workspace-" .. w.id, style = "chip", text = w.name,
        color = w.visible and "base" or "weak", bg = w.visible and "accent" or nil,
        on_click = function() wm.focus_workspace(w.id) end,
      }
    end
  end
  return row(out)
end

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 6, bg = "base",
      left = workspaces(monitor),
      center = button { key = "clock", style = "chip", text = time.format("%H:%M"), on_click = function() ui.menu = not ui.menu end },
      right = battery.available and text { math.floor(battery.percent) .. "%" } or nil,
    }
  end,
}

popup {
  name = "menu", parent = "bar", anchor_to = "clock", offset = 4, keyboard = true,
  visible = function() return ui.menu end,
  on_close = function() ui.menu = false end,
  view = function()
    return col { pad = 12, gap = 8, radius = 10, bg = "base", border = "text/15",
      text { time.format("%A, %d %B"), weight = 600 }, calendar { active_bg = "accent", active_color = "base", weak = "weak" } }
  end,
}

ipc.on("menu", "toggle", function() ui.menu = not ui.menu end)
