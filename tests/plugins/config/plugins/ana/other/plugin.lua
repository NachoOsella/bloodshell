return plugin { id = "ana/other", api = 1, settings = { size = { type = "number", default = 1 } }, slots = {
  ["bar.right"] = { order = -1, view = function() return text { "size " .. settings.size .. tostring(leaked) } end },
  launcher = function(q) return q:find("boom") and error("boom") or "other" end,
} }
