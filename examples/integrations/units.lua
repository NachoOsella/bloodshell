-- D-Bus, with `dbus`: the services of systemd that failed, as soon as they do, and a button to try again.
local systemd = dbus.system("org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager")

local units = service {
  name = "units", every = "1m",
  defaults = { available = false, failed = {} },
  start = function(self)
    -- With a function, a machine without systemd is not an error.
    systemd.call("Subscribe", function() end)
    self.heard = systemd.on("JobRemoved", function() self.refresh() end)
  end,
  stop = function(self) self.heard:stop() end,
  run = function(self)
    systemd.call("ListUnitsFiltered", { { "failed" }, sig = "as" }, function(list)
      local failed = {}
      for i, unit in ipairs(list or {}) do failed[i] = { name = unit[1], what = unit[2] } end
      self.available, self.failed = list ~= nil, failed
    end)
  end,
  methods = { restart = function(_, name) systemd.call("RestartUnit", { name, "replace", sig = "ss" }) end },
}

return function()
  if not units.available then return end
  if #units.failed == 0 then return card { row { gap = "gap_s", text { "●", color = "success" }, text { "Every service of the system is fine" } } } end
  local rows = {}
  for i, u in ipairs(units.failed) do
    rows[i] = setting { key = u.name, text = u.name:gsub("%.service$", ""), help = u.what, action { "Restart", kind = "danger", on_click = function() units.restart(u.name) end } }
  end
  return card { title = "Failed", rows }
end
