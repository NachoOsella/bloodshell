return plugin { id = "far/sound", api = 1, provides = { audio = {
  run = function(self) self.available, self.volume = true, 42 end,
  methods = { set_volume = function(self, v) self.volume = v end },
} } }
