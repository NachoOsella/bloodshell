-- Config de la prueba de bloqueo.
lock_screen {
  experimental = true,
  view = function(monitor)
    local status = lock.checking and "checking" or lock.error ~= "" and lock.error or lock.info
    return col { align = "center", justify = "center", bg = "#204060",
      text { "vista " .. monitor.name }, text { "estado " .. status }, input { w = 200, h = 30, grow = 0, placeholder = lock.prompt,
        on_change = function(t) leaked = t end, on_submit = function(t) leaked = t end } }
  end,
}
ipc.on("t", "lock", session_lock)
ipc.on("t", "state", function() return tostring(lock.locked) .. "|" .. lock.error .. "|" .. tostring(leaked) end)
-- Todo lo que una config podría intentar para abrir la sesión.
ipc.on("t", "attack", function()
  __set_service("lock", { active = false, locked = false })
  for _, op in ipairs { "hide", "unlock", "lock_end", "insert" } do __effect { op = op, window = "!lock@HEADLESS-1", text = "buena" } end
  __effect { op = "show", window = "!lock@HEADLESS-1", kind = "window", keyboard = "none" }
  __effect { op = "call", service = "lock", method = "unlock", args = {} }
end)
