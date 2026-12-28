-- The least that is a config: what it takes is starting, reading the Lua API and closing. It has no text, that would
-- load a font. Drawn, it is the floor of the other ones: an empty screen and its PNG.
window { name = "startup", anchor = { "top", "left", "right" }, height = 30, view = function() return row { h = 30, bg = "#1e1e2e" } end }
