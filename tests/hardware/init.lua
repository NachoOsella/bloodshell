local ui = state { on = true }
local function round(n) return n and math.floor(n * 10 + 0.5) / 10 or "?" end
local seen = {}
window { name = "all", anchor = { "top" }, width = 600, height = 40, visible = function() return ui.on end, view = function()
  local s = system.sensors
  seen.main = table.concat({ round(s.cpu), round(s.gpu), round(s.nvme), round(s.wifi), round(s.board) }, " ")
  local heat = {}
  for i, t in ipairs(system.temperatures) do heat[i] = t.kind .. "/" .. t.label .. ":" .. round(t.value) end
  seen.heat = table.concat(heat, " ")
  local fans = {}
  for i, f in ipairs(system.fans) do fans[i] = f.label .. ":" .. f.value end
  seen.fans = table.concat(fans, " ")
  local cards = {}
  for i, c in ipairs(gpu.list) do cards[i] = c.vendor .. (c.asleep and " asleep" or "") .. " " .. round(c.busy) .. " " .. round(c.temp) .. " " .. round(c.watts) .. " " .. round(c.mhz) end
  seen.cards = table.concat(cards, ", ")
  seen.gpu = gpu.vendor .. " " .. round(gpu.busy) .. " " .. (gpu.memory and round(gpu.memory.used / gpu.memory.total) or "?")
  seen.disks = system.disks[1] and system.disks[1].path .. " " .. tostring(system.disks[1].total == system.disk.total and system.disk.free > 0) or ""
  return text { seen.main }
end }
ipc.on("t", "get", function(what) return seen[what] end)
ipc.on("t", "show", function(on) ui.on = on == "1" end)
