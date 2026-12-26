local s = state { text = "", sent = "" }
ipc.on("t", "text", function() return s.text end)
window {
  name = "field", anchor = { "top" }, width = 700, height = 40, keyboard = "exclusive",
  view = function()
    return row { h = 40, bg = "#282828", input { key = "x", focus = true, on_change = function(t) s.text = t end } }
  end,
}
