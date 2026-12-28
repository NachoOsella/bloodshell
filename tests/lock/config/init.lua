-- Config for the lock test.
lock_screen {
  view = function(monitor)
    local status = lock.checking and "checking" or lock.error ~= "" and lock.error or lock.info
    return col { align = "center", justify = "center", bg = "#204060",
      text { "view " .. monitor.name }, text { "state " .. status }, text { "attempts " .. lock.attempts },
      input { w = 200, h = 30, grow = 0, placeholder = lock.prompt,
        on_change = function(t) leaked = t end, on_submit = function(t) leaked = t end } }
  end,
}
ipc.on("t", "lock", session_lock)
ipc.on("t", "state", function() return tostring(lock.locked) .. "|" .. lock.error .. "|" .. tostring(leaked) .. "|" .. tostring(lock.attempts) end)
-- Everything a config could try in order to open the session.
ipc.on("t", "attack", function()
  __set_service("lock", { active = false, locked = false })
  for _, op in ipairs { "hide", "unlock", "lock_end", "insert" } do __effect { op = op, window = "!lock@HEADLESS-1", text = "good" } end
  __effect { op = "show", window = "!lock@HEADLESS-1", kind = "window", keyboard = "none" }
  __effect { op = "call", service = "lock", method = "unlock", args = {} }
end)
