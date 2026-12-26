-- Un escritorio entero: barra, menú rápido, avisos, indicador de volumen y brillo, y lanzador.
-- Con el compositor se abre así: bloodshell ipc call launcher toggle · bloodshell ipc call menu toggle
local theme = require("theme")
defaults { font = "sans-serif", size = 13, color = theme.ink }

-- Lo que comparten las ventanas: qué está abierto y en qué monitor, y si se muestran los avisos.
local ui = state { menu = "", launcher = false, quiet = false }

require("bar")(ui)
require("menu")(ui)
require("toasts")(ui)
require("osd")
require("launcher")(ui)
