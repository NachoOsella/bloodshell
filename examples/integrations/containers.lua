-- A command, with `exec`: what Podman or Docker is running, and a switch to stop it.
local containers = service {
  name = "containers", every = "5s",
  defaults = { list = {} },
  run = function(self)
    exec("$(command -v podman || command -v docker) ps --all --format '{{.Names}}\t{{.Image}}\t{{.State}}'", function(out)
      local list = {}
      for name, image, now in (out or ""):gmatch("([^\t\n]+)\t([^\t\n]*)\t([^\n]*)") do list[#list + 1] = { name = name, image = image:match("[^/]+$"), on = now == "running" } end
      self.list = list
    end)
  end,
  methods = {
    set = function(self, name, on)
      exec("$(command -v podman || command -v docker) " .. (on and "start " or "stop ") .. name, function() self.refresh() end)
    end,
  },
}

return function()
  if #containers.list == 0 then return end
  local rows = {}
  for i, c in ipairs(containers.list) do
    rows[i] = setting { key = c.name, text = c.name, help = c.image, switch { on = c.on, on_toggle = function(on) containers.set(c.name, on) end } }
  end
  return card { title = "Containers", rows }
end
