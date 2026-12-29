-- What moves in a window that stays open. Slow on purpose: the test looks while it moves.
local s = state { open = false, gone = false, hits = 0, toasts = { { id = "a" }, { id = "b" } } }
window { name = "fold", anchor = { "top", "left" }, width = 210, view = function()
  return col { key = "card", bg = "#282828", resize = 400, ease = "linear",
    row { h = 40 }, s.open and row { key = "more", h = 100, bg = "#a9b665" } or nil }
end }
window { name = "gone", anchor = { "top" }, width = 200, view = function()
  return col { row { h = 40, bg = "#282828" },
    not s.gone and row { key = "it", h = 60, bg = "#ff0000", on_click = function() s.hits = s.hits + 1 end, leave = { opacity = 0.99, ms = 600 } } or nil }
end }
-- At half its size from its middle: only what is seen takes the click.
window { name = "small", anchor = { "bottom", "left" }, width = 200, height = 200, view = function()
  return row { w = 200, h = 200, scale = 0.5, bg = "#0000ff", on_click = function() s.hits = s.hits + 1 end }
end }
toast_stack { name = "toasts", anchor = { "top", "right" }, width = 100, ease = "linear", ms = 500,
  exit = { opacity = 0, ms = 100 }, items = function() return s.toasts end,
  render = function(t) return row { key = "toast-" .. t.id, h = 40, bg = t.id == "a" and "#ff0000" or "#00ff00" } end }
ipc.on("t", "open", function() s.open = true end)
ipc.on("t", "shut", function() s.open = false end)
ipc.on("t", "leave", function() s.gone = true end)
ipc.on("t", "drop", function() s.toasts = { { id = "b" } } end)
ipc.on("t", "hits", function() return s.hits end)
