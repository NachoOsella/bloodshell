local ui = state { detail = false, top = "" }
local function round(n) return math.floor(n + 0.5) end
system.keep("cpu")
window { name = "bar", anchor = { "top" }, width = 300, height = 20, view = function()
  return text { round(system.cpu) .. "% " .. round(system.memory.ratio * 100) .. "% " .. system.uptime .. " " .. system.kernel }
end }
window { name = "detail", anchor = { "bottom" }, width = 500, height = 300, visible = function() return ui.detail end, view = function()
  local rows = {}
  for i, p in ipairs(system.processes) do if i <= 5 then rows[i] = text { p.name .. " " .. string.format("%.1f %d", p.cpu, p.memory / 1048576) } end end
  return col { text { system.load[1] .. " " .. round(system.disk.total / 1e9) .. " " .. tostring(system.sensors.cpu) }, rows }
end }
ipc.on("t", "detail", function(on) ui.detail = on == "1" end)
ipc.on("t", "get", function(what)
  if what == "cpu" then return #system.cpu_history .. " " .. #system.cores .. " " .. system.cpu end
  if what == "memory" then return system.memory.total / 1024 end
  if what == "processes" then
    local n, names = 0, {}
    for _, p in ipairs(system.processes) do n = n + p.cpu; names[p.name] = p end
    local me = names["sh-busy"]
    return #system.processes .. " " .. (me and round(me.cpu) or "?") .. " " .. round(n)
  end
  if what == "drive" then return system.sensors.nvme or "none" end
  if what == "top" then return ui.top end
  return system[what]
end)
ipc.on("t", "top", function() ui.top = ""; system.top_memory(function(list)
  local s = {}
  for _, p in ipairs(list) do s[#s + 1] = p.name .. ":" .. round(p.memory / 1048576) end
  ui.top = table.concat(s, " ")
end) end)
