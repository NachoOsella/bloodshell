-- The widgets and the colors with a name, all in one window. It needs no compositor to be seen:
--   bloodshell shot --window sheet examples/widgets sheet.png
defaults { font = "sans-serif", size = 13, color = "text" }

local dark = { base = "#1e1e2e", raised = "#313244", text = "#cdd6f4", weak = "#7f849c", accent = "#89b4fa", good = "#a6e3a1", bad = "#f38ba8" }
local light = { base = "#eff1f5", raised = "#dce0e8", text = "#4c4f69", weak = "#8c8fa1", accent = "#1e66f5", good = "#40a02b", bad = "#d20f39" }
theme(dark)

styles {
  card = { pad = 14, gap = 12, radius = 12, bg = "raised", w = 236 },
  title = { size = 11, weight = 700, color = "weak" },
  chip = { h = 24, pad_x = 10, bg = "text/8", hover_bg = "text/16", border = "text/15", animate = 120 },
}

local ui = state { tab = 1, light = false, level = 0.62 }

local function card(title, ...) return col { style = "card", text { style = "title", title }, ... } end

local function rings()
  return card("RINGS", row { gap = 14,
    ring { value = ui.level, size = 56, thick = 6, color = "accent", track = "text/10", round = true, text { math.floor(ui.level * 100 + 0.5), weight = 600 } },
    ring { value = 0.8, size = 56, thick = 6, from = -0.35, to = 0.35, color = "good", track = "text/10", text { "GPU", size = 10 } },
    spinner { size = 28, thick = 3, color = "accent" },
    row { w = 10, h = 10, radius = 5, bg = "bad", loop = { opacity = 0.2, time = 700 } },
  })
end

local function levels()
  local wave = {}
  for i = 1, 28 do wave[i] = 0.5 + 0.45 * math.sin(i * 0.7) * math.cos(i * 0.23) end
  return card("LEVELS",
    slider { value = ui.level, h = 14, radius = 7, color = "accent", track = "text/10", on_change = function(v) ui.level = v end },
    meter { value = 0.35, h = 6, radius = 3, color = "good", track = "text/10" },
    bars { values = wave, w = 208, h = 36, color = { "accent", "good" }, align = "center", radius = 2 })
end

local function choices()
  return card("CHOICES",
    tabs { items = { "Day", "Week", "Month" }, selected = ui.tab, w = 208, bg = "text/8", active_bg = "accent", active_color = "base",
      on_select = function(i) ui.tab = i end },
    divider { color = "text/12" },
    -- A group of buttons: only the outer corners are round.
    row { gap = -1,
      button { style = "chip", text = "Left", radius = 8, corners = "left" },
      button { style = "chip", text = "Middle" },
      button { style = "chip", text = "Right", radius = 8, corners = "right" } },
    row { gap = 8, text { "Light" }, switch { key = "light", on = ui.light, color = "accent", track = "text/20", on_toggle = function(on)
      ui.light = on
      theme(on and light or dark)
    end }, spacer(), badge { 3, bg = "bad", color = "base" }, badge { "new", bg = "good", color = "base" } })
end

window {
  name = "bar", anchor = { "top", "left", "right" }, height = 44, reserve = 32, click_through = "background",
  view = function()
    return col {
      bar_layout { h = 32, pad_x = 10, bg = "base", left = text { "bloodshell", weight = 700, color = "accent" }, center = text { time.format("%H:%M") } },
      -- The bar joins the edges of the screen in a curve.
      row { corner { at = "top_left", size = 12, color = "base" }, spacer(), corner { at = "top_right", size = 12, color = "base" } },
    }
  end,
}

window {
  name = "sheet",
  view = function()
    -- The room around is for the shadow.
    return row { pad = 24, row { align = "start", pad = 16, gap = 16, radius = 18, bg = "base", shadow = { y = 6, blur = 24, color = "#00000066" },
      col { gap = 16, rings(), levels() },
      col { gap = 16, choices(), card("DECEMBER", calendar { year = 2026, month = 12, today = { year = 2026, month = 12, day = 27 }, cell = 29,
        active_bg = "accent", active_color = "base", weak = "weak" }) },
    } }
  end,
}
