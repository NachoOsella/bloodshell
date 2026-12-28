-- A desktop to measure, with the same things in the same places as bench/config/quickshell: a bar, twelve menus, a
-- calculator, notifications, a volume indicator and marking a region of the screen.
local theme = require("theme")
defaults { font = "sans-serif", size = 12, color = theme.ink }
local MENUS = { "control", "notifications", "power", "calculator", "clipboard", "network", "sound", "bluetooth", "energy", "system", "media", "calendar" }
local ui = state { menu = "", monitor = "", copied = {}, toasts = {}, osd = false, region = false, marking = false, from = { 0, 0 }, to = { 0, 0 }, sum = "0" }

local function toggle(menu, monitor)
  ui.menu, ui.monitor = ui.menu == menu and "" or menu, monitor or monitors.list[1].name
  if ui.menu == "clipboard" then
    exec("cliphist list", function(out)
      local all = {}
      for line in (out or ""):gmatch("[^\n]+") do all[#all + 1] = { id = line:match("^%d+") or tostring(#all), text = line:gsub("^%d+\t", "") } end
      ui.copied = all
    end)
  end
end

---------------------------------------------------------------- the bar

local function chip(name, monitor)
  return button { key = name, w = 24, h = 22, radius = 6, text = name:sub(1, 2), size = 11, bg = ui.menu == name and theme.line or nil, hover_bg = theme.card,
    on_click = function() toggle(name, monitor) end }
end
local function percent(v) return math.floor(v * 100 + 0.5) .. "%" end
local function playing()
  for _, p in ipairs(media.players) do if p.status == "Playing" then return p end end
end

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    local spaces, right = { gap = 4 }, { gap = 4, align = "center" }
    for _, w in ipairs(hypr.workspaces) do
      local on = w.id == hypr.active_workspace
      spaces[#spaces + 1] = button { key = "w" .. w.id, w = 22, h = 22, radius = 6, text = tostring(w.id), bg = on and theme.accent or theme.card, color = on and theme.bar or theme.ink,
        on_click = function() hypr.dispatch("workspace " .. w.id) end }
    end
    local p = playing()
    if p then right[#right + 1] = text { p.title .. "  " .. math.floor(media.position(p)) .. "s", size = 11, max_w = 220, color = theme.weak } end
    right[#right + 1] = text { percent(audio.volume), w = 36, text_align = "end" }
    right[#right + 1] = text { battery.percent .. "%", w = 36, text_align = "end" }
    for _, name in ipairs(MENUS) do right[#right + 1] = chip(name, monitor.name) end
    return bar_layout { h = 30, pad_x = 10, bg = theme.bar,
      left = row { gap = 10, align = "center", row(spaces), text { hypr.window.title, max_w = 360, color = theme.weak } },
      center = text { time.format("%H:%M"), weight = 600 }, right = row(right) }
  end,
}

---------------------------------------------------------------- the menus

local function card(n) n.bg, n.radius, n.pad, n.gap, n.align = theme.card, 8, 10, 6, "stretch"; return col(n) end
local function line(name, value) return row { h = 20, align = "center", text { name, grow = 1, w = 0 }, text { value, color = theme.weak } } end
local function level(name, v, set) return col { gap = 6, align = "stretch", line(name, percent(v)), slider { value = v, h = 14, track = theme.line, color = theme.accent, on_change = set } } end

local views = {}
function views.sound()
  local n = { level("Speakers", audio.volume, audio.set_volume), level("Microphone", audio.mic_volume, audio.set_mic_volume) }
  for _, s in ipairs(audio.nodes) do if s.kind == "sink" then n[#n + 1] = line(s.description, s.id == audio.sink and "in use" or "") end end
  return card(n)
end
function views.control()
  local tiles = { cols = 2, gap = 8 }
  for i, t in ipairs { "Wi-Fi", "Bluetooth", "Silence", "Night", "Saving", "Record" } do
    tiles[i] = col { w = 164, h = 52, radius = 8, pad = 10, bg = i < 3 and theme.accent or theme.card, text { t, weight = 600, color = i < 3 and theme.bar or theme.ink } }
  end
  return col { gap = 8, align = "stretch", grid(tiles), views.sound(), card { level("Brightness", brightness.percent / 100, function(v) brightness.set(v * 100) end) } }
end
function views.notifications()
  local n = { gap = 8, align = "stretch" }
  for i, t in ipairs(notifications.list) do
    if i > 8 then break end
    n[i] = card { text { t.summary, weight = 600 }, text { t.body, color = theme.weak, lines = 3 } }
  end
  return #n > 0 and col(n) or card { text { "Nothing new" } }
end
function views.power()
  local n = {}
  for i, t in ipairs { "Lock", "Sleep", "Log out", "Restart", "Turn off" } do n[i] = button { text = t, h = 32, radius = 6, hover_bg = theme.line } end
  return card(n)
end
function views.network()
  local n = { line("Network", network.ssid) }
  for i, w in ipairs(network.networks) do if i < 11 then n[#n + 1] = line(w.name, percent(w.strength)) end end
  return card(n)
end
function views.bluetooth()
  local n = { line("Bluetooth", bluetooth.enabled and "on" or "off") }
  for _, d in ipairs(bluetooth.devices) do n[#n + 1] = line(d.name, d.connected and "connected" or "") end
  return card(n)
end
function views.energy()
  return card { line("Battery", battery.percent .. "%"), line("State", battery.state), line("Rate", string.format("%.1f W", battery.rate)),
    line("Health", math.floor(battery.health) .. "%"), line("Profile", power.profile) }
end
function views.system()
  local points = {}
  for i, v in ipairs(system.cpu_history) do points[i] = v / 100 end
  return card { line("Processor", math.floor(system.cpu) .. "%"), graph { points = points, h = 60, color = theme.accent }, line("Memory", percent(system.memory.ratio or 0)),
    line("Disk", percent((system.disk.used or 0) / math.max(system.disk.total or 1, 1))) }
end
function views.media()
  local p = media.players[1]
  if not p then return card { text { "Nothing playing" } } end
  return card { text { p.title, weight = 600, size = 14 }, text { p.artist, color = theme.weak }, meter { value = p.length > 0 and media.position(p) / p.length or 0, h = 4, track = theme.line, color = theme.accent },
    row { gap = 6, justify = "center", button { text = "<", w = 40, h = 28, on_click = function() media.previous(p.id) end },
      button { text = p.status == "Playing" and "Pause" or "Play", w = 70, h = 28, bg = theme.line, radius = 6, on_click = function() media.play_pause(p.id) end },
      button { text = ">", w = 40, h = 28, on_click = function() media.next(p.id) end } } }
end
function views.calendar() return card { text { time.format("%A %d"), weight = 600, size = 16 }, calendar { cell = 44, sunday = false, active_bg = theme.accent, active_color = theme.bar, weak = theme.weak } } end

-- Its buttons fill everything under the first 140 pixels, in 5 rows of 4: bench/lib/full.py clicks on them by place.
local KEYS = { "7", "8", "9", "/", "4", "5", "6", "*", "1", "2", "3", "-", "0", ".", "=", "+", "C", "(", ")", "<" }
local KEYS_BY_ROW = {}
for _, i in ipairs { 17, 18, 19, 20, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } do KEYS_BY_ROW[#KEYS_BY_ROW + 1] = KEYS[i] end
local function work(text)
  local a, op, b = text:match("^(%-?[%d.]+)([%+%-%*/])([%d.]+)$")
  a, b = tonumber(a), tonumber(b)
  if not a or not b then return text end
  return tostring(op == "+" and a + b or op == "-" and a - b or op == "*" and a * b or a / b)
end
local function press(k)
  if k == "C" then ui.sum = "0"
  elseif k == "=" then ui.sum = work(ui.sum)
  elseif k == "<" then ui.sum = #ui.sum > 1 and ui.sum:sub(1, -2) or "0"
  else ui.sum = (ui.sum == "0" and "" or ui.sum) .. k end
end
function views.calculator()
  local keys = { cols = 4 }
  for i, k in ipairs(KEYS_BY_ROW) do
    keys[i] = row { key = k, w = 84, h = 44, pad = 2, button { text = k, w = 80, h = 40, radius = 6, bg = theme.card, hover_bg = theme.line, on_click = function() press(k) end } }
  end
  return col { align = "stretch", col { h = 116, justify = "center", text { ui.sum, size = 28, text_align = "end", w = 336 } }, grid(keys) }
end
function views.clipboard()
  return list { items = ui.copied, h = 480, row = 32, render = function(c)
    return row { h = 32, pad_x = 8, radius = 6, align = "center", hover_bg = theme.card, text { c.text, w = 0, grow = 1 } }
  end }
end

window {
  name = "menu", each = "monitor", anchor = { "top", "right" }, margin = 8, width = 360, layer = "overlay",
  visible = function(monitor) return ui.menu ~= "" and ui.monitor == monitor.name end,
  view = function()
    return col { bg = theme.panel, border = theme.line, radius = 12, pad = 12, align = "stretch", animate = 150, enter = { opacity = 0, y = -8 }, exit = { opacity = 0 },
      (views[ui.menu] or views.power)() }
  end,
}

---------------------------------------------------------------- what appears by itself

notifications.on("added", function(n)
  local all = { { id = n.id, summary = n.summary, body = n.body } }
  for i = 1, math.min(#ui.toasts, 4) do all[i + 1] = ui.toasts[i] end
  ui.toasts = all
  timer(5000, function()
    local left = {}
    for _, t in ipairs(ui.toasts) do if t.id ~= n.id then left[#left + 1] = t end end
    ui.toasts = left
  end)
end)
toast_stack {
  name = "toasts", anchor = { "top", "right" }, margin = 8, width = 340, gap = 8, items = function() return ui.toasts end,
  render = function(t) return col { bg = theme.panel, border = theme.line, radius = 10, pad = 12, gap = 4, align = "stretch", text { t.summary, weight = 600 }, text { t.body, color = theme.weak, lines = 3 } } end,
}

local hide
overlay {
  name = "osd", anchor = { "bottom" }, margin = { bottom = 90 }, width = 260, click_through = true, visible = function() return ui.osd end,
  view = function()
    return row { h = 44, pad_x = 16, gap = 12, radius = 22, align = "center", bg = theme.panel, border = theme.line, animate = 120, enter = { opacity = 0 }, exit = { opacity = 0 },
      text { "Volume" }, meter { value = audio.volume, grow = 1, h = 6, radius = 3, track = theme.line, color = theme.accent }, text { percent(audio.volume), w = 36, text_align = "end" } }
  end,
}

overlay {
  name = "region", anchor = { "top", "bottom", "left", "right" }, margin = { top = -30 }, keyboard = "exclusive", visible = function() return ui.region end,
  on_key = function(key) if key == "r" then ui.marking = true elseif key == "Escape" then ui.region = false end end,
  view = function(monitor)
    local w, h = monitor.width, monitor.height
    local x, y = math.min(ui.from[1], ui.to[1]) * w, math.min(ui.from[2], ui.to[2]) * h
    local x2, y2 = math.max(ui.from[1], ui.to[1]) * w, math.max(ui.from[2], ui.to[2]) * h
    local function shade(l, t, r, b) return row { x = l, y = t, w = math.max(r - l, 0), h = math.max(b - t, 0), bg = theme.dim } end
    return stack { w = w, h = h,
      on_drag = function(px, py, stage)
        if not ui.marking then return end
        if stage == "start" then ui.from = { px, py } end
        ui.to = { px, py }
      end,
      shade(0, 0, w, y), shade(0, y2, w, h), shade(0, y, x, y2), shade(x2, y, w, y2),
      row { x = x, y = y, w = x2 - x, h = y2 - y, border = theme.accent, border_w = 2 } }
  end,
}

ipc.on("shell", "togglePopup", function(name) toggle(name) end)
ipc.on("shell", "closePopups", function() ui.menu, ui.region, ui.marking = "", false, false end)
ipc.on("shell", "toggleScreenshotMenu", function() ui.region, ui.marking, ui.from, ui.to = not ui.region, false, { 0, 0 }, { 0, 0 } end)
ipc.on("shell", "showVolumeOsd", function()
  ui.osd = true
  if hide then hide:stop() end
  hide = timer(1400, function() ui.osd = false end)
end)
