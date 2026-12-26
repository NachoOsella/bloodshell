-- Live pictures of another monitor and of two windows that have the same name.
defaults { font = "sans-serif", size = 14, color = "#d4be98" }
local s = state { color = "#ff0000", second = "#00ff00", show = true, open = true }
window {
  name = "subject", monitor = "HEADLESS-2", anchor = { "top", "bottom", "left", "right" },
  view = function() return row { row { bg = s.color, w = 400, h = 800 }, row { bg = "#202020", grow = 1, h = 800 } } end,
}
app_window { name = "one", title = "Twin", app_id = "twin", width = 400, height = 300, visible = function() return s.open end, view = function() return row { bg = "#0000ff", h_frac = 1, w_frac = 1 } end }
app_window { name = "two", title = "Twin", app_id = "twin", width = 400, height = 300, visible = function() return s.open end, view = function() return row { bg = s.second, h_frac = 1, w_frac = 1 } end }
overlay {
  name = "previews", monitor = "HEADLESS-1", anchor = { "bottom", "left" }, width = 800, height = 200, visible = function() return s.show end,
  view = function()
    local all = { bg = "#ffffff", gap = 10, align = "start", preview { monitor = "HEADLESS-2", w = 200, fps = 30 } }
    for _, w in ipairs(windows.list) do all[#all + 1] = preview { key = w.id, window = w.id, w = 100, h = 100, fps = 30 } end
    return row(all)
  end,
}
ipc.on("t", "color", function(c) s.color = c end)
ipc.on("t", "second", function(c) s.second = c end)
ipc.on("t", "show", function(on) s.show = on == "true" end)
ipc.on("t", "open", function(on) s.open = on == "true" end)
