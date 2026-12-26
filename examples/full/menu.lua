local theme = require("theme")

local DAYS = { "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo" }
local MONTHS = { "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre" }

local function level(name, value, change)
  return row {
    gap = 12,
    text { name, w = 58, color = theme.dim },
    slider { value = value, on_change = change, grow = 1, h = 10, radius = 5, track = theme.line, color = theme.accent, hit_top = 7, hit_bottom = 7 },
    text { math.floor(value * 100 + 0.5) .. "%", w = 38, text_align = "end", tnum = true },
  }
end

local function option(name, on, toggle)
  return row { text { name }, spacer(), switch { on = on, on_toggle = toggle, color = theme.accent, track = theme.line, knob_color = theme.ink } }
end

-- Lo que suena, con los controles que acepte el reproductor.
local function player(p)
  local function key(name, act) return button { text = name, h = 26, pad_x = 10, radius = 6, bg = theme.hover, hover_bg = theme.line, on_click = act } end
  return col {
    key = p.id, gap = 8, pad = 12, radius = 8, bg = theme.raised,
    col { gap = 1, text { p.title ~= "" and p.title or p.identity, weight = 600 }, p.artist ~= "" and text { p.artist, color = theme.dim } or nil },
    p.length > 0 and meter { value = media.position(p) / p.length, h = 3, radius = 1.5, track = theme.line, color = theme.accent } or nil,
    row {
      gap = 6,
      p.can_previous and key("Anterior", function() media.previous(p.id) end),
      p.can_play and key(p.status == "Playing" and "Pausar" or "Seguir", function() media.play_pause(p.id) end),
      p.can_next and key("Siguiente", function() media.next(p.id) end),
    },
  }
end

local function notice(n)
  return row {
    key = tostring(n.id), h = 48, pad_x = 12, gap = 10, radius = 8, bg = theme.raised, hover_bg = theme.hover, cursor = "pointer",
    on_click = function() notifications.dismiss(n.id) end,
    col { grow = 1, shrink = 1, gap = 1, text { n.summary, weight = 600 }, text { n.app, size = 12, color = theme.dim } },
    text { time.format("%H:%M", n.time), size = 12, color = theme.dim, tnum = true },
  }
end

return function(ui)
  popup {
    name = "menu", parent = "bar", anchor_to = "status", each = "monitor", offset = 6, width = 348, keyboard = true,
    visible = function(monitor) return ui.menu == monitor.name end,
    on_close = function() ui.menu = "" end,
    view = function()
      local now = time.date()
      local out = {
        pad = 16, gap = 14, bg = theme.bg, border = theme.line, radius = theme.radius,
        animate = 140, enter = { opacity = 0, y = -8 }, exit = { opacity = 0, y = -8 },
        text { DAYS[now.weekday] .. " " .. now.day .. " de " .. MONTHS[now.month], size = 17, weight = 600 },
        audio.available and level("Volumen", math.min(audio.volume, 1), audio.set_volume),
        brightness.available and level("Brillo", brightness.percent / 100, function(v) brightness.set(math.max(1, math.floor(v * 100))) end),
        bluetooth.available and option("Bluetooth", bluetooth.enabled, bluetooth.set_enabled),
        option("No molestar", ui.quiet, function(on) ui.quiet = on end),
      }
      for _, p in ipairs(media.players) do
        if p.status ~= "Stopped" then out[#out + 1] = player(p); break end
      end
      local list = notifications.list
      if #list > 0 then
        out[#out + 1] = row {
          text { "Avisos", color = theme.dim }, spacer(),
          button { text = "Borrar todo", color = theme.accent, on_click = function() for _, n in ipairs(list) do notifications.dismiss(n.id) end end },
        }
        local shown = { gap = 6 }
        for i = 1, math.min(#list, 4) do shown[i] = notice(list[i]) end
        out[#out + 1] = col(shown)
      end
      -- El menú se corre para entrar en la pantalla: este espacio lo separa del borde.
      return col { pad_right = 8, col(out) }
    end,
  }
  -- Para abrirlo con una tecla: en el monitor que tiene el foco.
  ipc.on("menu", "toggle", function()
    local name = ""
    for _, m in ipairs(wm.monitors) do if m.focused or name == "" then name = m.name end end
    ui.menu = ui.menu == "" and name or ""
  end)
  wm.keep()
end
