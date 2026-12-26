-- Four corners of different colors on a monitor that is turned, and its picture on the other one.
local function corners(w, h)
  return col { w = w, h = h,
    row { row { w = w / 2, h = h / 2, bg = "#ff0000" }, row { w = w / 2, h = h / 2, bg = "#00ff00" } },
    row { row { w = w / 2, h = h / 2, bg = "#0000ff" }, row { w = w / 2, h = h / 2, bg = "#ffff00" } } }
end
window { name = "corners", monitor = "HEADLESS-2", anchor = { "top", "bottom", "left", "right" }, view = function(m) return corners(m.width, m.height) end }
overlay { name = "picture", monitor = "HEADLESS-1", anchor = { "top", "left" }, width = 200, height = 200, view = function() return row { bg = "#ffffff", preview { monitor = "HEADLESS-2", w = 200, h = 200, fit = "cover" } } end }
ipc.on("t", "save", function(path) capture("HEADLESS-2", path, function() end) end)
