local theme = require("theme")

return function(ui)
  local shown = state { list = {} }

  local function without(id)
    local left = {}
    for _, n in ipairs(shown.list) do if n.id ~= id then left[#left + 1] = n end end
    return left
  end
  local function show(n)
    if ui.menu ~= "" or ui.quiet and n.urgency < 2 then return end
    local list = without(n.id)
    table.insert(list, 1, n)
    -- Four in view: the rest stay in the menu.
    list[5] = nil
    shown.list = list
  end

  -- Without this the service would only start when the menu opens, and notifications would be lost.
  notifications.keep()
  notifications.on("added", show)
  notifications.on("updated", show)
  notifications.on("closed", function(id) shown.list = without(id) end)
  -- The menu already shows them, and it opens in the same place.
  watch(function() return ui.menu ~= "" end, function(open) if open then shown.list = {} end end)

  toast_stack {
    name = "toasts", anchor = { "top", "right" }, margin = { top = 8, right = 8 }, width = 360, gap = 8,
    items = function() return shown.list end,
    render = function(n)
      local function hide() shown.list = without(n.id) end
      local urgent = n.urgency == 2
      local path = n.image ~= "" and (apps.icon(n.image) or n.image) or apps.icon(n.icon)
      local actions, open = { gap = 6 }, nil
      for _, a in ipairs(n.actions) do
        local function run() notifications.invoke(n.id, a.id); hide() end
        if a.id == "default" then open = run
        else actions[#actions + 1] = button { text = a.label, h = 26, pad_x = 10, radius = 6, bg = theme.hover, hover_bg = theme.line, on_click = run } end
      end
      return stack {
        bg = theme.bg, hover_bg = theme.raised, border = urgent and theme.alert or theme.line, radius = theme.radius, cursor = "pointer",
        on_click = open or function() notifications.dismiss(n.id) end,
        row {
          pad = 14, gap = 12, align = "start",
          path and image { src = path, w = 36, h = 36, radius = 6, fit = "cover" } or nil,
          col {
            grow = 1, shrink = 1, gap = 3,
            row { gap = 8, text { n.summary, weight = 600 }, spacer(), text { n.app, size = 12, color = theme.dim } },
            n.body ~= "" and text { n.body, markup = true, lines = 4, color = "#b4bec8" } or nil,
            #actions > 0 and row { pad_top = 6, row(actions) } or nil,
          },
        },
        -- Urgent ones wait until someone closes them.
        not urgent and stack { valign = "end", h = 3, pad_x = theme.radius, pad_bottom = 1, row { h = 2, bg = theme.accent, countdown = n.timeout > 0 and n.timeout or 6000, on_expire = hide } } or nil,
      }
    end,
  }
end
