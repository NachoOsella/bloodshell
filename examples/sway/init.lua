-- Una barra de tareas abajo, con lo que tienen en común Sway, niri y Hyprland: los servicios `wm`
-- (escritorios) y `windows` (ventanas).
local ink, dim, paper, line, accent = "#2b2a27", "#8a857a", "#f4f1ea", "#d9d3c5", "#b4532a"
defaults { font = "sans-serif", size = 13, color = ink }

local function workspaces(monitor)
  local out = { gap = 4 }
  for _, w in ipairs(wm.workspaces) do
    if w.monitor == monitor.name then
      out[#out + 1] = button {
        key = tostring(w.id), w = 28, h = 26, radius = 6, border = w.focused and accent or w.urgent and "#c99a2e" or line,
        bg = w.focused and accent or nil, hover_bg = not w.focused and "#e9e4d8" or nil, animate = 120,
        on_click = function() wm.focus_workspace(w.id) end,
        text { w.name, weight = 600, color = w.focused and paper or w.windows > 0 and ink or dim },
      }
    end
  end
  return row(out)
end

-- Una ventana: clic para ir, clic del medio para cerrarla.
local task = component(function(p)
  local w = p.window
  local app = apps.find(w.app)
  local path = apps.icon(app and app.icon or w.app)
  return row {
    h = 26, pad_x = 8, gap = 7, radius = 6, max_w = 200, min_w = 32, shrink = 1, cursor = "pointer", animate = 120, enter = { opacity = 0 },
    bg = w.active and "#e4ddcd" or nil, hover_bg = "#e9e4d8",
    on_click = function() windows.focus(w.id) end, on_middle_click = function() windows.close(w.id) end,
    path and image { src = path, w = 16, h = 16 } or row { w = 8, h = 8, radius = 4, bg = w.active and accent or line },
    text { w.title ~= "" and w.title or w.app, color = w.active and ink or dim },
  }
end)

local function tasks(monitor)
  local out = { gap = 4, shrink = 1, clip = true }
  for _, w in ipairs(windows.list) do
    -- Hay compositores que no dicen el monitor de una ventana mientras no se ve.
    local here = #w.monitors == 0
    for _, name in ipairs(w.monitors) do here = here or name == monitor.name end
    if here then out[#out + 1] = task { key = w.id, window = w } end
  end
  return row(out)
end

window {
  name = "bar", each = "monitor", anchor = { "bottom", "left", "right" }, height = 36, reserve = true,
  view = function(monitor)
    return row {
      h = 36, pad_x = 8, gap = 10, bg = paper,
      workspaces(monitor),
      row { w = 1, h = 18, bg = line },
      tasks(monitor),
      spacer(),
      text { string.format("CPU %d%%", system.cpu), reserve = "CPU 100%", tnum = true, color = dim, shrink = 0 },
      text { string.format("RAM %d%%", system.memory.ratio * 100), reserve = "RAM 100%", tnum = true, color = dim, shrink = 0 },
      text { time.format("%d/%m  %H:%M"), weight = 600, tnum = true, shrink = 0 },
    }
  end,
}
