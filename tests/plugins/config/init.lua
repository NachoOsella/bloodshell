-- A bar with places for plugins. The ones in plugins/bad fail, each in its own way.
defaults { font = "sans-serif", size = 13, color = "#ffffff" }
styles { chip = { bg = "#101010" } }
row_count = "the config can have globals too"
plugins { ["ana/chip"] = { city = "Rosario" }, ["ana/other"] = { size = 3 } }
window { name = "bar", anchor = { "top", "left", "right" }, height = 30, view = function(m)
  return row { gap = 4, slot { "bar.right", gap = 4, info = { monitor = m.name } }, text { "end" } }
end }
ipc.on("t", "volume", function() return audio.volume .. " " .. tostring(audio.available) end)
ipc.on("t", "find", function(q)
  local out = {}
  for _, c in ipairs(contributions "launcher") do out[#out + 1] = tostring((c.run(q))) end
  return table.concat(out, " ")
end)
ipc.on("t", "mix", function() audio.set_volume(70) end)
audio.keep()
ipc.on("t", "globals", function() return tostring(leaked) .. " " .. string.format("%s", row_count) end)
ipc.on("t", "loads", function() local n = keep("loads", { n = 0 }); n.n = n.n + 1; return n.n end)
