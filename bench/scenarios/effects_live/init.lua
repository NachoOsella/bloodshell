-- Live animations, springs, transparency, shadows, compositor blur, and graph pacing fixture.
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

local mode = env.BS_EFFECTS_MODE or "all"
local s = state { step = 0 }

ipc.on("bench", "ping", function() return "ok" end)
timer { every = 16, run = function() s.step = s.step + 1 end }

window {
  name = "effects",
  layer = "overlay",
  anchor = { "top", "left" },
  margin = { top = 40, left = 40 },
  width = 568,
  height = 408,
  view = function()
    local n = s.step
    local phase = (n % 60) / 60
    local active = (n % 40) < 20
    local pts = {}
    for i = 1, 96 do
      pts[i] = 0.5 + 0.35 * math.sin((n + i) * 0.16) * math.cos((n + i) * 0.05)
    end
    return row {
      pad = 24,
      col {
        w = 520, h = 360, pad = 16, gap = 12, radius = 14,
        bg = "#1d2021cc",
        blur = (mode == "all" or mode == "blur") or nil,
        shadow = (mode == "all" or mode == "shadow") and { blur = 22, y = 6, color = "#00000088" } or nil,
        border = "#665c54",
        row {
          align = "center", gap = 12,
          row {
            w = 20, h = 20, radius = 10,
            bg = active and "#fabd2f" or "#83a598",
            animate = 250,
            loop = (mode == "all" or mode == "anim") and { opacity = 0.25, time = 800 } or nil,
          },
          text { string.format("Effects (%s) frame %04d", mode, n), weight = 600, tnum = true },
          spacer(),
          row {
            w = 80, h = 24, radius = 12,
            bg = active and "#b8bb26cc" or "#d3869bcc",
            scale = (mode == "all" or mode == "anim") and (active and 1.0 or 0.92) or 1.0,
            animate = 200,
            align = "center", justify = "center",
            text { active and "ACTIVE" or "IDLE", color = "#1d2021", weight = 700 },
          },
        },
        meter { value = phase, h = 10, radius = 5, color = "#83a598", track = "#3c3836" },
        (mode == "all" or mode == "graph")
          and graph { w = 488, h = 180, points = pts, color = "#8ec07c", fill = { "#8ec07c", "#8ec07c22" } }
          or row { w = 488, h = 180, radius = 10, bg = "#282828aa" },
      },
    }
  end,
}
