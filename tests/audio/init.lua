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
ipc.on("t", "drag", function() for v = 1, 50 do audio.set_volume(v / 50) end end)
