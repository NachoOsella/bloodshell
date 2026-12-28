-- What runs when `run`, `check` or `shot` is given the folder of a plugin: a shell with all the places there are.
defaults { font = "sans-serif", size = 13, color = "ink" }
local ui = state { tiles = true, query = "" }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 36, reserve = true,
  view = function(monitor)
    local info = { monitor = monitor.name, height = 36, vertical = false }
    return bar_layout { h = 36, pad_x = 8, bg = "bg",
      left = slot { "bar.left", gap = 4, info = info }, center = slot { "bar.center", gap = 4, info = info },
      right = row { gap = 4, align = "center", slot { "bar.right", gap = 4, info = info }, chip { "Panel", on = ui.tiles, on_click = function() ui.tiles = not ui.tiles end },
        chip { "Settings", on_click = function() plugins.show() end } } }
  end,
}

window {
  name = "panel", anchor = { "top", "right" }, margin = 8, width = 380, visible = function() return ui.tiles and slot { "control.tiles" } ~= nil end,
  view = function()
    return col { bg = "surface", radius = "radius_l", pad = "gap_l", align = "stretch",
      slot { "control.tiles", vertical = true, gap = "gap", align = "stretch", info = { width = 348 } } }
  end,
}

window { name = "desktop", layer = "bottom", visible = function() return slot { "desktop" } ~= nil end, view = function() return slot { "desktop", gap = "gap_l", info = {} } end }

window {
  name = "launcher", anchor = { "bottom" }, margin = 40, width = 480, keyboard = "on_demand",
  visible = function() return #contributions "launcher" > 0 end,
  view = function()
    local n = { bg = "surface", radius = "radius_l", pad = "gap_l", gap = "gap", align = "stretch",
      field { placeholder = "What the plugins find", text = ui.query, focus = true, on_change = function(t) ui.query = t end } }
    for _, c in ipairs(contributions "launcher") do
      for _, r in ipairs(c.run(ui.query) or {}) do
        n[#n + 1] = row { h = 36, pad_x = 10, gap = 10, radius = "radius_s", align = "center", hover_bg = "raised", cursor = "pointer", on_click = r.on_click,
          type(r.icon) == "table" and r.icon or r.icon and icon { r.icon, size = 15 } or nil, text { r.label or "", size = "size", grow = 1 }, r.detail and text { r.detail, size = "size_s", color = "muted" } or nil }
      end
    end
    return col(n)
  end,
}
