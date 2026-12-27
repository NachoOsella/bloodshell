-- A GIF that plays, one that does not, and one that cannot be seen.
local s = state { play = true, open = true }
local function view()
  return row { h_frac = 1, bg = "#000000",
    image { paths.runtime .. "/a.gif", w = 40, h = 40, play = s.play },
    image { paths.runtime .. "/a.gif", w = 40, h = 40 },
    image { paths.runtime .. "/once.gif", w = 40, h = 40, play = true },
    row { w = 10, h = 40, clip = true, row { w = 10, h = 40 }, image { paths.runtime .. "/a.gif", w = 41, h = 40, play = true } },
  }
end
window { name = "all", anchor = { "top", "left" }, height = 40, visible = function() return s.open end, view = view }
ipc.on("t", "set", function(k, v) s[k] = v == "true" end)
