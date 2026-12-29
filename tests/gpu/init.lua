-- One of each thing that can be drawn, and a few that change only their own piece of the window.
defaults { font = "sans-serif", size = 16, color = "#d4be98" }
local s = state { step = 0, wipe = -1, photo = false, large = false }
local shares = { [0] = 0, [1] = 0.35, [2] = 0.7, [3] = 1, [7] = 0.5 }
local function shared() if s.wipe >= 0 then return s.wipe end return shares[s.step] or 0.5 end
local function box(t) t.w, t.h = t.w or 60, 40; return row(t) end
window {
  name = "all", anchor = { "top", "left" }, width = 960, height = 520,
  view = function()
    local dense = {}
    for i = 1, 173 do dense[i] = ((i * 17 + s.step) % 23) / 22 end
    local arc = { "arc", 180, 50, 20, -0.1, 0.1 + s.step * 0.1, "#d3869b", 4 }
    local solid = s.step == 1 or s.step == 2
    return col { pad = 16, gap = 12, bg = solid and "#1d2021" or "#1d2021e0",
      radius = solid and 0 or 14, w_frac = 1, h_frac = 1,
      row { gap = 12,
        box { bg = "#ea6962", radius = 9, border = "#d4be98", border_width = 2 },
        box { bg = "#a9b66580", radius = 20 },
        box { bg = { "#7daea3", "#d3869b", "#d8a657", angle = 30 }, radius = 9 },
        box { bg = { "#e78a4e", "#e78a4e00", radial = true }, opacity = 0.7 },
        box { bg = "#504945", radius = 9, shadow = { y = 4, blur = 12, color = "#000000" } },
        box { border = { "#7daea3", "#d3869b" }, border_width = 3, radius = 9 },
        text { "opacity", opacity = 0.5 },
        text { "gradient", color = { "#7daea3", "#ea6962", angle = 90 }, size = 24 },
        text { "shadow", shadow = { x = 2, y = 2, blur = 4 }, size = 24 },
      },
      row { gap = 12, h = 120,
        canvas { w = 260, h = 120, draw = {
          { "rect", 4, 4, 40, 30, "#a9b665", 6 },
          { "circle", 24, 70, 18, { "#ffffff", "#dfe3f5" }, shadow = { y = 4, blur = 12, color = "#00000055" } },
          { "line", 60, 10, 120, 100, { "#ea6962", "#7daea3" }, 5 },
          { "arc", 180, 50, 34, 0, 0.7, "#7daea3", 8 }, arc,
          { "polygon", { 60, 110, 90, 60, 120, 110 }, "#d8a657" },
          { "text", 220, 90, "turned", "#d4be98", rotate = 30, size = 18 },
        } },
        graph { points = { 0.1, 0.6, 0.3, 0.9, s.step / 10 }, w = 160, h = 100, color = "#a9b665", fill = "#a9b66540" },
        image { paths.runtime .. "/picture.ppm", w = 160, h = 100, radius = 12, fit = "cover" },
        text { "😀 ✅ ñandú", size = 20 },
      },
      row { gap = 8,
        text { "step " .. s.step, size = 30, weight = 700 },
        row { w = 40 + s.step * 20, h = 20, bg = "#d8a657", radius = 10 },
        -- Cut by round corners: once, twice, and what the card does not know how to draw.
        row { w = 90, h = 40, radius = 20, clip = true, bg = "#504945", row { w = 40 + s.step * 7, h = 40, bg = "#7daea3", text { "over" } } },
        row { w = 90, h = 44, radius = 14, clip = true, border = "#d4be98", border_width = 2, image { paths.runtime .. "/picture.ppm", w = 90, h = 44, fit = "cover" } },
        row { w = 90, h = 40, radius = 12, clip = true, row { w = 60, h = 40, radius = 20, clip = true,
          row { w = 60, h = 40, bg = { "#7daea3", "#d3869b" }, graph { points = { 0.1, 0.9, s.step / 10 }, w = 60, h = 40, color = "#1d2021", fill = "#1d202180" } } } },
        row { w = 40, h = 20, bg = s.step % 2 == 0 and "#ea6962" or "#a9b665" },
        stack { w = 225, h = 22, pad_x = 3, opacity = 0.8, clip = true, bg = "#504945",
          row { w_frac = 0.3 + s.step * 0.01, h_frac = 1, radius = 9, bg = "#a9b665", animate = 120, ease = "linear" },
          text { "Playing", size = 14 },
        },
      },
      row { gap = 8,
        graph { points = { 1, 0, 0.8, 0.33 + s.step / 1000, 1, 0.2, 0.8 }, w = 279, h = 94,
          opacity = 0.65, color = { "#ea6962", "#d4be98", angle = 30 }, fill = { "#7daea3", "#7daea300" } },
        graph { points = dense, w = 51, h = 82, fill = "#ea696280" },
        row { clip = true, w = 115, h = 66,
          graph { points = { 0, 1, 0, 0.9, s.step / 10 }, x = -10, y = -15, w = 140, h = 94, fill = "#d3869b80" },
        },
        graph { points = { 0.5 }, w = 100, h = 40, fill = "#ea6962" },
        -- Two damaged rectangles that cross. The overlap must only be blended once.
        canvas { w = 120, h = 90, draw = {
          { "rect", 0, 40, 120, 10, s.step % 2 == 0 and "#ea696280" or "#a9b66580" },
          { "rect", 55, 0, 10, 90, s.step % 2 == 0 and "#a9b66580" or "#ea696280" },
        } },
      },
      row { gap = 12,
        -- A wiped card with a gradient, border, round corners, shadow and drawn-apart content.
        row { key = "wipe", w = 150, h = 100, radius = 12, clip = true, border = "#d4be98", border_width = 2,
          bg = { "#7daea3", "#d3869b", angle = 45 }, shadow = { x = 0, y = 4, blur = 10, color = "#00000095" },
          wipe = shared(), wipe_from = "top",
          row { w = 150, h = 100, gap = 8, pad_x = 10, align = "center",
            text { "wiped", rotate = 25, size = 18, shadow = { x = 2, y = 2, blur = 3 } },
            canvas { w = 54, h = 72, draw = {
              { "path", "M 4 6 L 42 16 L 12 60 Z", "#a9b665", shadow = { y = 3, blur = 5, color = "#00000080" } },
            } },
          },
        },
        row { w = 100, h = 100, radius = 10, corners = "top", border = "#a9b665", border_width = 2, bg = "#504945",
          shadow = { x = 2, y = 2, blur = 6, color = "#00000080" }, wipe = shared(), wipe_from = "left",
          row { w = 100, h = 100, bg = "#3c3836", text { "left" } },
        },
        -- Scaled: one that changes size, one with an opacity inside a round corner, and one inside another.
        row { w = 110, h = 90, pad = 8, gap = 6, radius = 14, bg = "#504945", border = "#d8a657", border_width = 2, scale = 0.6 + s.step * 0.1, scale_from = "left",
          shadow = { y = 4, blur = 10, color = "#00000095" }, text { "Scaled " .. s.step }, image { paths.runtime .. "/picture.ppm", w = 40, h = 40, radius = 8, fit = "cover" } },
        row { w = 90, h = 90, radius = 20, clip = true, bg = "#504945", row { w = 90, h = 90, bg = { "#7daea3", "#d3869b" }, scale = 1.2, x = 10, opacity = 0.6,
          text { "twice", scale = 1.5, color = "#1d2021" } } },
      },
    }
  end,
}
ipc.on("t", "step", function(n) s.step = tonumber(n) end)
ipc.on("t", "wipe", function(n) s.wipe = tonumber(n) end)

-- Larger than the decoded image cache. Closing it evicts both copies.
overlay {
  name = "photo", width = 800, height = 600, visible = function() return s.photo end,
  view = function() return image { paths.runtime .. "/picture.ppm", w = 800, h = 600 } end,
}
ipc.on("t", "photo", function(on) s.photo = on == "on" end)

-- Too many pixels for the CPU: it loads the driver.
overlay {
  name = "large", width = 1200, height = 900, visible = function() return s.large end,
  view = function() return row { w_frac = 1, h_frac = 1, bg = "#282828", text { "large" } } end,
}
ipc.on("t", "large", function(on) s.large = on == "on" end)

-- A non-aligned width exercises padded dma-buf strides. Several small updates
-- reuse buffers before adding a graph, which with --gpu switches the same layer to OpenGL.
window {
  name = "strip", width = 509, height = 35, anchor = { "bottom", "left" },
  view = function()
    return row { w_frac = 1, h_frac = 1, bg = "#282828ee", align = "center", gap = 7,
      row { w = 28, h = 25, radius = 4, bg = s.step % 2 == 0 and "#ea6962" or "#a9b665" },
      text { "Workspace " .. s.step },
      s.step == 7 and graph { w = 180, h = 30, points = { 0.1, 0.7, 0.4 }, color = "#d3869b" },
      spacer(), row { w = 12, h = 26, bg = s.step == 2 and "#ff0000" or "#ffffff" },
    }
  end,
}
