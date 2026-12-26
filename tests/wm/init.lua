-- Una lista de escritorios. Afuera de `shown` nadie lee `wm`, y el servicio se apaga.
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
ipc.on("t", "show", function(on) s.shown = on == "true" end)
