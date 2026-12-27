-- A list of workspaces. Outside `shown` nobody reads `wm`, and the service turns off.
local s = state { shown = true }
local function all()
  local out = {}
  for i, w in ipairs(wm.workspaces) do
    out[i] = w.name .. (w.focused and "*" or "") .. (w.visible and "v" or "") .. (w.urgent and "!" or "") .. w.windows .. "@" .. w.monitor
  end
  return wm.kind .. " " .. table.concat(out, " ") .. " | " .. wm.window.app .. ":" .. wm.window.title
end
window { name = "bar", anchor = { "top" }, width = 400, height = 20, view = function() return text { s.shown and all() or "-" } end }
ipc.on("t", "all", all)
ipc.on("t", "monitors", function()
  local out = {}
  for i, m in ipairs(wm.monitors) do
    for _, w in ipairs(wm.workspaces) do if w.id == m.workspace then out[i] = m.name .. "=" .. w.name .. (m.focused and "*" or "") end end
  end
  return table.concat(out, " ")
end)
ipc.on("t", "focus", function(name) for _, w in ipairs(wm.workspaces) do if w.name == name then wm.focus_workspace(w.id) end end end)
ipc.on("t", "go", function(name) wm.focus_workspace(name) end)
ipc.on("t", "command", function(text) wm.command(text) end)
-- Only for Hyprland, and only while someone looks.
local looking = state { on = false }
watch(function() return looking.on and hypr.windows end, function() end)
ipc.on("t", "look", function(on) looking.on = on == "true" end)
ipc.on("t", "windows", function()
  local out = {}
  for i, w in ipairs(hypr.windows) do out[i] = ("%s@%s:%s%s%s"):format(w.class, w.workspace, w.width, w.floating and "f" or "", w.focused and "*" or "") end
  return table.concat(out, " ")
end)
-- Only for Sway.
local heard = {}
sway.on("tick", function(e) heard[#heard + 1] = "tick:" .. e.payload end)
sway.on("window", function(e) heard[#heard + 1] = e.change .. ":" .. tostring(e.container.app_id) end)
sway.on("error", function(why) heard[#heard + 1] = why end)
ipc.on("t", "heard", function() local out = table.concat(heard, " "); heard = {}; return out end)
ipc.on("t", "query", function(what, text) sway.query(what, function(t) heard[#heard + 1] = what .. ":" .. tostring(t.success or t.human_readable or t.name) end, text) end)
ipc.on("t", "order", function(text) sway.command(text, function(r) heard[#heard + 1] = text .. ":" .. tostring(r[1].success) end) end)
local keys = state { on = false }
watch(function() return keys.on and sway.mode end, function() end)
ipc.on("t", "keys", function(on) keys.on = on == "true" end)
ipc.on("t", "mode", function() return tostring(sway.available) .. " " .. sway.mode end)
ipc.on("t", "show", function(on) s.shown = on == "true" end)
