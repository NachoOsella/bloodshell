-- One field for each thing a bar uses: volume, microphone, outputs and programs that make sound.
window { name = "bar", anchor = { "top" }, width = 200, height = 20, view = function()
  return text { tostring(audio.available) .. " " .. math.floor(audio.volume * 100 + 0.5) .. "%" }
end }
local function by_name(name)
  for _, n in ipairs(audio.nodes) do if n.name == name or n.app == name then return n end end
end
ipc.on("t", "get", function(k) return tostring(audio[k]) end)
ipc.on("t", "node", function(name)
  local n = by_name(name)
  return n and table.concat({ n.kind, n.description, n.volume, tostring(n.muted), tostring(n.virtual) }, "|") or "not found"
end)
ipc.on("t", "default", function(which) for _, n in ipairs(audio.nodes) do if n.id == audio[which] then return n.name end end return "none" end)
ipc.on("t", "call", function(method, a, b)
  local n = by_name(a)
  if n then a = n.id elseif a == "true" or a == "false" then a = a == "true" else a = tonumber(a) end
  if b == "true" or b == "false" then b = b == "true" else b = tonumber(b) end
  if b == nil then audio[method](a) else audio[method](a, b) end
end)
-- What it plays, its volume per channel, and who it is connected to, by name.
ipc.on("t", "more", function(name)
  local n, peers = by_name(name), {}
  if not n then return "not found" end
  for i, id in ipairs(n.links) do for _, o in ipairs(audio.nodes) do if o.id == id then peers[i] = o.name end end end
  return table.concat({ n.title, table.concat(n.channels, "/"), table.concat(peers, "+") }, "|")
end)
ipc.on("t", "id", function(name) return ("%d"):format(by_name(name).id) end)
ipc.on("t", "balance", function(name, l, r) audio.set_channels(by_name(name).id, { tonumber(l), tonumber(r) }) end)
local ear, heard, times = nil, "", 0
ipc.on("t", "listen", function(name)
  times = 0
  ear = audio.listen(by_name(name).id, function(p)
    times = times + 1
    heard = p and ("%d: %.1f %.1f"):format(#p, p[1], p[2] or 0) or "gone"
  end)
end)
ipc.on("t", "deaf", function() ear.stop(); heard = "stopped" end)
ipc.on("t", "heard", function() return heard end)
ipc.on("t", "times", function() return times end)
ipc.on("t", "drag", function() for v = 1, 50 do audio.set_volume(v / 50) end end)
