-- Minimal static bar: zero timers, zero animations, zero effects.
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

ipc.on("bench", "ping", function() return "ok" end)

window {
  name = "bar",
  layer = "top",
  anchor = { "top", "left", "right" },
  height = 30,
  reserve = true,
  view = function()
    return row {
      h = 30, pad_x = 12, align = "center", gap = 12, bg = "#1d2021",
      text { "bloodshell", weight = 600 },
      spacer(),
      text { "static" },
    }
  end,
}
