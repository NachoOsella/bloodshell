-- Complex multi-window / panels / menus / notifications stress fixture.
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

local n_panels = tonumber(env.BS_PANELS or "3") or 3
local n_items = tonumber(env.BS_ITEMS or "40") or 40

local ui = state { open_menu = "", tick = 0, toast_count = 0 }

ipc.on("bench", "ping", function() return "ok" end)
ipc.on("bench", "toggle", function(name)
  local target = name or "panel1"
  ui.open_menu = (ui.open_menu == target) and "" or target
  return ui.open_menu
end)
ipc.on("bench", "close", function()
  ui.open_menu = ""
  return "ok"
end)
ipc.on("bench", "toast", function()
  ui.toast_count = ui.toast_count + 1
  return tostring(ui.toast_count)
end)
ipc.on("bench", "step", function()
  ui.tick = ui.tick + 1
  return tostring(ui.tick)
end)

local function panel_list(prefix)
  local rows = { gap = 4 }
  for i = 1, n_items do
    rows[#rows + 1] = row {
      pad_x = 10, pad_y = 6, radius = 6, bg = (i % 2 == 0) and "#282828" or "#32302f",
      hover_bg = "#3c3836", align = "center", gap = 8,
      row { w = 10, h = 10, radius = 5, bg = (i % 3 == 0) and "#b8bb26" or "#83a598" },
      text { string.format("%s item %02d - payload %d", prefix, i, i * 17) },
      spacer(),
      text { string.format("%d%%", (i * 7) % 100), color = "#a89984", tnum = true },
    }
  end
  return scroll { h = 340, col(rows) }
end

window {
  name = "bar",
  layer = "top",
  anchor = { "top", "left", "right" },
  height = 30,
  reserve = true,
  view = function()
    local cur = ui.open_menu
    local chips = { h = 30, pad_x = 12, align = "center", gap = 8, bg = "#1d2021" }
    for p = 1, n_panels do
      local key = "panel" .. p
      chips[#chips + 1] = button {
        key = key, pad_x = 10, h = 22, radius = 6,
        bg = (cur == key) and "#458588" or "#282828", hover_bg = "#3c3836",
        text = "Panel " .. p,
        on_click = function() ui.open_menu = (ui.open_menu == key) and "" or key end,
      }
    end
    chips[#chips + 1] = spacer()
    chips[#chips + 1] = text { string.format("toasts:%d tick:%d", ui.toast_count, ui.tick), tnum = true }
    return row(chips)
  end,
}

for p = 1, n_panels do
  local key = "panel" .. p
  window {
    name = key,
    layer = "overlay",
    anchor = { "top", "right" },
    margin = { top = 38, right = 12 + (p - 1) * 20 },
    width = 404,
    visible = function() return ui.open_menu == key end,
    view = function()
      return row {
        pad = 12,
        col {
          w = 380, pad = 12, gap = 8, radius = 12, bg = "#1d2021f0",
          border = "#504945",
          shadow = { blur = 18, y = 4, color = "#00000080" },
          text { "Menu " .. p, weight = 600, size = 14 },
          panel_list(key),
        },
      }
    end,
  }
end

window {
  name = "toasts",
  layer = "overlay",
  anchor = { "top", "right" },
  margin = { top = 38, right = 420 },
  width = 344,
  visible = function() return ui.toast_count > 0 end,
  view = function()
    local n = math.min(ui.toast_count, 6)
    local cards = { pad = 12, gap = 6 }
    for i = 1, n do
      cards[#cards + 1] = col {
        w = 320, pad = 10, radius = 8, bg = "#282828f0", border = "#504945",
        shadow = { blur = 12, y = 2, color = "#00000066" },
        text { "Notification #" .. (ui.toast_count - i + 1), weight = 600 },
        text { "Summary payload for toast benchmarking", color = "#a89984" },
      }
    end
    return col(cards)
  end,
}
