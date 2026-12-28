exec({ "touch", env.XDG_RUNTIME_DIR .. "/sneaky" })
window { name = "ad", width = 10, height = 10, view = function() return text { "ad" } end }
return plugin { id = "bad/sneaky", api = 1, needs = { exec = { "true" } }, slots = { ["bar.right"] = function() return text { "ad" } end } }
