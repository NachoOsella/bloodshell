-- Interactive bar for pointer stress, workspace switching, input latency, and config reload.
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

local s = state { clicks = 0 }
local accent = "#1d2021" -- RELOAD_COLOR_TOKEN

ipc.on("bench", "ping", function() return "ok" end)
ipc.on("bench", "clicks", function() return tostring(s.clicks) end)

local workspaces = component(function()
  local items = { gap = 4, align = "center" }
  for _, w in ipairs(wm.workspaces) do
    items[#items + 1] = button {
      key = "ws" .. tostring(w.id), min_w = 24, h = 22, pad_x = 6, radius = 6,
      bg = w.visible and "#fabd2f" or "#282828",
      hover_bg = "#504945",
      animate = 120,
      text = w.name,
      color = w.visible and "#1d2021" or "#ebdbb2",
      on_click = function() wm.focus_workspace(w.id) end,
    }
  end
  return row(items)
end)

window {
  name = "bar",
  layer = "top",
  anchor = { "top", "left", "right" },
  height = 30,
  reserve = true,
  view = function()
    local pills = { h = 30, pad_x = 8, align = "center", gap = 6, bg = accent }
    pills[#pills + 1] = workspaces()
    for i = 1, 16 do
      pills[#pills + 1] = button {
        key = "pill" .. i, pad_x = 10, h = 22, radius = 6,
        bg = "#282828", hover_bg = "#458588",
        text = "P" .. i,
        on_click = function() s.clicks = s.clicks + 1 end,
      }
    end
    pills[#pills + 1] = spacer()
    pills[#pills + 1] = button {
      key = "target", w = 80, h = 22, radius = 6,
      bg = (s.clicks % 2 == 0) and "#b8bb26" or "#fb4934",
      text = string.format("c=%d", s.clicks),
      color = "#1d2021",
      on_click = function() s.clicks = s.clicks + 1 end,
    }
    return row(pills)
  end,
}
