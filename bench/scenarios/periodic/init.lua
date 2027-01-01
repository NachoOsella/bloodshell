-- Parameterized periodic widget benchmark.
-- Env:
--   BS_PERIOD_MS : timer interval in ms (100, 500, 1000, 2000, 5000, 12000, 60000; default 2000)
--   BS_TEXT_MODE : "num" (42% / 12:34), "unit" (7.8G / 142M / 45C), "text" (rotating words),
--                  "mixed" (staggered 100ms, 500ms, 1s, 2s, 5s, 12s, 60s widgets together)
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }

local period = tonumber(env.BS_PERIOD_MS or "2000") or 2000
local mode = env.BS_TEXT_MODE or "unit"

local s = state { tick = 0, p100 = 0, p500 = 0, p1000 = 0, p2000 = 0, p5000 = 0, p12000 = 0, p60000 = 0 }

ipc.on("bench", "ping", function() return "ok" end)

if mode == "mixed" then
  timer { every = 100, run = function() s.p100 = s.p100 + 1 end }
  timer { every = 500, run = function() s.p500 = s.p500 + 1 end }
  timer { every = 1000, run = function() s.p1000 = s.p1000 + 1 end }
  timer { every = 2000, run = function() s.p2000 = s.p2000 + 1 end }
  timer { every = 5000, run = function() s.p5000 = s.p5000 + 1 end }
  timer { every = 12000, run = function() s.p12000 = s.p12000 + 1 end }
  timer { every = 60000, run = function() s.p60000 = s.p60000 + 1 end }
else
  timer { every = period, run = function() s.tick = s.tick + 1 end }
end

local words = { "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet" }

local label = component(function()
  if mode == "mixed" then
    return row {
      gap = 10, align = "center",
      text { string.format("100ms:%03d", s.p100 % 1000), tnum = true },
      text { string.format("500ms:%02d%%", s.p500 % 100), tnum = true },
      text { string.format("1s:%02d:%02d", math.floor(s.p1000 / 60) % 60, s.p1000 % 60), tnum = true },
      text { string.format("2s:%.1fG", 4.0 + (s.p2000 % 60) * 0.1), tnum = true },
      text { string.format("5s:%dM", 120 + (s.p5000 % 80)), tnum = true },
      text { string.format("12s:%dW", 8 + (s.p12000 % 25)), tnum = true },
      text { string.format("60s:%s", words[(s.p60000 % #words) + 1]) },
    }
  end
  local n = s.tick
  if mode == "num" then
    return text { string.format("%02d%%  %02d:%02d", n % 100, math.floor(n / 60) % 60, n % 60), tnum = true }
  elseif mode == "text" then
    return text { string.format("status %s #%d", words[(n % #words) + 1], n) }
  else
    return row {
      gap = 12, align = "center",
      text { string.format("CPU %02d%%", (n * 7) % 100), tnum = true },
      text { string.format("RAM %.1fG", 6.0 + (n % 35) * 0.1), tnum = true },
      text { string.format("NET %dK", 100 + (n * 13) % 900), tnum = true },
    }
  end
end)

window {
  name = "bar",
  layer = "top",
  anchor = { "top", "left", "right" },
  height = 30,
  reserve = true,
  view = function()
    return row {
      h = 30, pad_x = 12, align = "center", gap = 12, bg = "#1d2021",
      text { "periodic", weight = 600 },
      spacer(),
      label(),
    }
  end,
}
