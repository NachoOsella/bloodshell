-- A whole desktop: bar, quick menu, toasts, volume and brightness indicator, and launcher.
-- From the compositor, open them like this: bloodshell ipc call launcher toggle · bloodshell ipc call menu toggle
local theme = require("theme")
defaults { font = "sans-serif", size = 13, color = theme.ink }

-- What the windows share: what is open and on which monitor, and whether toasts are shown.
local ui = state { menu = "", launcher = false, quiet = false }

require("bar")(ui)
require("menu")(ui)
require("toasts")(ui)
require("osd")
require("launcher")(ui)
