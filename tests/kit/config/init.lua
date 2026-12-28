-- The pieces of the kit in a bar and a window, and a theme from a color that is also written for others.
defaults { size = 13, color = "ink" }
palette { seed = "#8839ef", dark = true, write = { "kitty", "gtk", { from = "templates/x.txt", to = env.XDG_RUNTIME_DIR .. "/x.txt", run = { "touch", env.XDG_RUNTIME_DIR .. "/ran" } } } }
local ui = state { menu = false, asking = false, notes = "one", log = "", form = false }
local function log(v) ui.log = ui.log .. v .. " " end
window { name = "bar", anchor = { "top", "left", "right" }, height = 32, view = function()
  return row { h = 32, bg = "bg", gap = "gap", chip { key = "more", "More", on = ui.menu, on_click = function() ui.menu = true end },
    tooltip { "some words", key = "hint", chip { "Hover" } }, spacer(), chip { "end" } }
end }
menu { name = "menu", parent = "bar", anchor_to = "more", visible = function() return ui.menu end, on_close = function() ui.menu = false end,
  items = function() return { "Title", { "Off", disabled = true, on_click = function() log "off" end }, { "First", on_click = function() log "first" end }, "-", { "Second", stay = true, on_click = function() log "second" end } } end }
dialog { name = "ask", title = "Delete it?", text = function() return "It cannot be undone" end, visible = function() return ui.asking end, on_close = function() ui.asking = false; log "closed" end,
  actions = { { "Cancel" }, { "Delete", kind = "danger", on_click = function() log "deleted" end } } }
window { name = "form", width = 320, height = 300, keyboard = "exclusive", visible = function() return ui.form end, view = function()
  return col { bg = "bg", pad = "gap_l", gap = "gap", align = "stretch", textarea { label = "Notes", text = ui.notes, focus = true, lines = 3, on_change = function(t) ui.notes = t end, on_submit = function() log "sent" end },
    card { title = "Box", tile { "Tile", detail = "on", on = true }, setting { "Setting", switch { on = true } }, choices { options = { "a", { "b", "B" } }, value = "b" } } }
end }
ipc.on("t", "log", function() local l = ui.log; ui.log = ""; return l end)
ipc.on("t", "set", function(k, v) ui[k] = v == "true" end)
ipc.on("t", "notes", function() return ui.notes end)
ipc.on("t", "dark", function(on) palette { dark = on == "true" } end)
ipc.on("t", "seed", function(c) palette { seed = c } end)
ipc.on("t", "image", function(p) palette { image = p } end)
-- The worst contrast of what is read on something.
ipc.on("t", "contrast", function()
  local worst = 21
  for _, p in ipairs { { "ink", "bg" }, { "ink", "surface" }, { "ink", "raised" }, { "muted", "surface" }, { "on_accent", "accent" }, { "on_soft", "soft" }, { "on_danger", "danger" }, { "accent", "bg" }, { "warning", "surface" }, { "success", "surface" } } do
    worst = math.min(worst, contrast(p[1], p[2]))
  end
  return worst >= 4.5 and "ok" or ("%.2f"):format(worst)
end)
ipc.on("t", "colors", function() return palette.colors.primary .. " " .. palette.colors.surface end)
