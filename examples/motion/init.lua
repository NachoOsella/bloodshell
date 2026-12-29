-- What can move: springs, a height that follows its content, cards that come and go, and a mark that slides.
-- Clicking the bar opens the menu; clicking a song, its details.
local spring, soft = { spring = 32 }, { spring = 24, bounce = 0.3 }
defaults { font = "sans-serif", size = 13, color = "#ebdbb2" }
theme { accent = "#a9b665" }

local ui = state { open = false, song = 2, more = false, volume = 0.4, toasts = {} }
local songs = {
  { id = 1, name = "Stormy night", by = "The Wanderers" }, { id = 2, name = "Paper boats", by = "Lena Moss" },
  { id = 3, name = "Low tide", by = "Harbor" }, { id = 4, name = "Nine lamps", by = "Ada & the Owls" },
}

window {
  name = "bar", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function()
    return row { bg = "#1d2021", pad_x = 8, gap = 6, align = "center",
      button { key = "music", h = 22, pad_x = 10, radius = 7, hover_bg = "#3c3836", animate = 120,
        on_click = function() ui.open = not ui.open end, text { songs[ui.song].name } },
    }
  end,
}

local function toast(what)
  local id = #ui.toasts > 0 and ui.toasts[1].id + 1 or 1
  local list = { { id = id, text = what } }
  for i, t in ipairs(ui.toasts) do list[i + 1] = t end
  ui.toasts = list
  timer(2500, function()
    local left = {}
    for _, t in ipairs(ui.toasts) do if t.id ~= id then left[#left + 1] = t end end
    ui.toasts = left
  end)
end

-- The sheet is as high as what it has inside, and the window changes size only once.
popup {
  name = "menu", anchor_to = "music", side = "bottom", offset = 4, width = 260, visible = function() return ui.open end,
  on_close = function() ui.open = false end,
  view = function()
    return col { bg = "#282828", radius = 14, pad = 10, gap = 10, stagger = 25,
      resize = true, animate = true, ease = spring, scale_from = "top",
      enter = { scale = 0.94, opacity = 0 }, exit = { scale = 0.96, opacity = 0, ms = 120, ease = { 0.25, 0.8, 0.4, 1 } },
      list { items = songs, row = 34, h = 136, selected = ui.song, mark = { bg = "#3c3836", radius = 8, animate = true, ease = spring },
        render = function(s, i)
          return row { h = 34, pad_x = 10, align = "center", justify = "between",
            on_click = function()
              if i == ui.song then ui.more = not ui.more else ui.song = i; toast(s.name) end
            end,
            text { s.name }, text { s.by, color = "#928374", size = 11 } }
        end },
      ui.more and col { key = "more", gap = 8, pad_x = 10, pad_bottom = 4,
        enter = { opacity = 0, y = -8 }, leave = { opacity = 0, ms = 90 }, animate = true, ease = spring,
        text { songs[ui.song].by, size = 16 }, text { "Click it again to close this.", color = "#928374", size = 11 } } or nil,
      slider { key = "volume", value = ui.volume, h = 8, radius = 4, track = "#3c3836", snap = 0.1, fill_animate = true, fill_ease = soft,
        on_change = function(v) ui.volume = v end },
    }
  end,
}

toast_stack {
  name = "toasts", anchor = { "top", "right" }, margin = { top = 10, right = 10 }, width = 220, gap = 8, scale_from = "right", ease = spring,
  enter = { scale = 0.9, opacity = 0 }, exit = { scale = 0.96, opacity = 0, ms = 120 },
  items = function() return ui.toasts end,
  render = function(t) return row { bg = "#282828", radius = 10, pad = 12, text { "♪ " .. t.text } } end,
}
