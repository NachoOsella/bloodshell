-- Wallpaper benchmark: internal layer="background" image vs external (translucent + blur) bar.
-- Env:
--   BS_WALLPAPER_PATH : path to PNG wallpaper for internal mode (empty -> external mode)
--   BS_BLUR           : "1" to enable compositor blur on the bar
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

local wp = env.BS_WALLPAPER_PATH or ""
local use_blur = env.BS_BLUR == "1"

ipc.on("bench", "ping", function() return "ok" end)

if wp ~= "" then
  window {
    name = "wallpaper",
    layer = "background",
    anchor = { "top", "bottom", "left", "right" },
    view = function(monitor)
      return image { src = wp, w = monitor.width, h = monitor.height, fit = "cover" }
    end,
  }
end

window {
  name = "bar",
  layer = "top",
  anchor = { "top", "left", "right" },
  height = 30,
  reserve = true,
  view = function()
    return row {
      h = 30, pad_x = 12, align = "center", gap = 12,
      bg = "#1d2021cc", radius = 8, blur = use_blur or nil,
      text { wp ~= "" and "internal-wallpaper" or "external-wallpaper", weight = 600 },
      spacer(),
      text { use_blur and "blur=on" or "blur=off" },
    }
  end,
}
