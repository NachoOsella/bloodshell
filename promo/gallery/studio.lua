-- An editor on the left and, on the right, what bloodshell draws with that same code. `source(step)` prints the
-- config of each step: plates.py runs it and saves the picture that is shown here.
local K = require("kit")
local ic, now, go = K.ic, K.now, K.go
local BEAT = 60 / 128
local S = {}

-- Each edit: the line it changes, what it says after, and the beats when it starts and when it is saved.
local code = {
  "window {",
  '  name = "bar", height = 44,',
  '  anchor = { "top", "left", "right" },',
  "  view = function()",
  "    return bar_layout {",
  "      h = 44, pad_x = 18,",
  '      bg = "#1b1b24",',
  '      left = text { "hello" },',
  '      center = text { time.format("%H:%M") },',
  "    }",
  "  end,",
  "}",
}
local edits = {
  { line = 7, keep = 12, text = '      bg = "#DC1F3A",', from = 6.3, saved = 8 },
  { line = 2, keep = 28, text = '  name = "bar", height = 44, margin = 14,', also = { 6, "      h = 44, pad_x = 18, radius = 22," }, from = 8.6, saved = 10 },
  { line = 10, new = true, keep = 0, text = "      right = meter { value = battery.percent / 100, w = 90 },", from = 10.6, saved = 12 },
}
local FIRST = 4 -- the beat of the first save

local function after(step)
  local out = {}
  for i, l in ipairs(code) do out[i] = l end
  for i = 1, step - 1 do
    local e = edits[i]
    if e.new then table.insert(out, e.line, e.text) else out[e.line] = e.text end
    if e.also then out[e.also[1]] = e.also[2] end
  end
  return out
end
function source(step) for _, l in ipairs(after(step)) do print("|" .. l) end end

local KEY, STR, NUM, FN, TXT = "#ff6a7c", "#ffd3a8", "#ffb02e", "#8fd3ff", "#e9dcd8"
local words = { ["function"] = KEY, ["return"] = KEY, ["end"] = KEY, window = FN, bar_layout = FN, text = FN, meter = FN }
local function paint(line)
  local out, i = { gap = 0 }, 1
  local function push(s, c) out[#out + 1] = text { s, size = 13, color = c } end
  while i <= #line do
    local s = line:match('^"[^"]*"?', i)
    local c = STR
    if not s then s = line:match("^[%a_]+", i); c = s and (words[s] or TXT) end
    if not s then s = line:match("^%d+", i); c = NUM end
    if not s then s = line:match("^%s+", i); c = TXT end
    if not s then s = line:sub(i, i); c = "#9c8480" end
    push(s, c)
    i = i + #s
  end
  return out
end

S.code = function()
  local b = now() / BEAT
  local step, lines, at, typing = 1, nil, nil, true
  if b < FIRST then
    -- The whole of the first version, typed at once.
    local left = 0
    for _, l in ipairs(code) do left = left + #l end
    left = math.floor(left * math.min(1, b / (FIRST - 0.4)))
    lines = {}
    for i, l in ipairs(code) do
      if left <= 0 and i > 1 then break end
      lines[i], at = l:sub(1, left), i
      left = left - #l
    end
    typing = b < FIRST - 0.4
    step = 0
  else
    for i, e in ipairs(edits) do if b >= e.saved then step = i + 1 end end
    lines = after(step)
    local e = edits[step]
    typing = false
    if e and b >= e.from then
      local u = math.min(1, (b - e.from) / (e.saved - e.from - 0.35))
      typing = u < 1
      at = e.line
      if e.new then table.insert(lines, e.line, e.text:sub(1, math.floor(#e.text * u)))
      else lines[e.line] = e.text:sub(1, e.keep + math.floor((#e.text - e.keep) * u)) end
      if e.also and u > 0.6 then lines[e.also[1]] = e.also[2] end
    end
  end
  local saved = step == 0 and -9 or step == 1 and FIRST or edits[step - 1].saved
  local since = (b - saved) * BEAT
  local rows = { gap = 0, pad = { 10, 0, 10, 0 } }
  for i, l in ipairs(lines) do
    local r = paint(l)
    if i == at and (typing or b % 1 < 0.5) then r[#r + 1] = row { w = 2, h = 18, bg = "#DC1F3A" } end
    rows[i] = row { w = 544, h = 24, gap = 14, bg = i == at and "#DC1F3A22" or nil, text { tostring(i), w = 34, size = 12, text_align = "end", color = i == at and "#ff6a7c" or "#5c4648" }, row(r) }
  end
  local dirty = step == 0 or typing or (edits[step] and b >= edits[step].from)
  local editor = col { w = 544, h = 392, radius = 14, clip = true, bg = "#120a0c", border = "#3a1018", shadow = { y = 14, blur = 30, color = "#00000066" },
    row { w = 544, h = 36, pad_x = 14, gap = 8, bg = "#1c1013", K.dot(11, "#DC1F3A"), K.dot(11, "#5a2a30"), K.dot(11, "#5a2a30"), spacer(8), text { "~/.config/bloodshell/init.lua", size = 12, color = "#c9b6b4" }, spacer(), dirty and K.dot(8, "#ffb02e") or ic("check", 15, "#7CFF6B") },
    col(rows), spacer(), row { w = 544, h = 28, pad_x = 14, bg = "#DC1F3A", text { dirty and "-- INSERT --" or "written. reloaded.", size = 12, weight = 700, color = "#ffffff" }, spacer(), text { "lua", size = 12, color = "#ffd3cf" } } }
  local pop = math.max(0, 1 - since / 0.35)
  local screen = stack { w = 350, h = 207, radius = 12, clip = true, bg = "#000000",
    image { src = K.img("studio" .. step), w = 350, h = 207, fit = "cover" },
    row { w = 350, h = 207, radius = 12, border = "#DC1F3A", border_width = 4, opacity = pop, bg = "#ffffff" .. string.format("%02x", math.floor(50 * pop)) } }
  return stack { w = 960, h = 540, col { w = 960, h = 540, pad = { 74, 0, 0, 20 }, align = "start", editor },
    col { w = 960, h = 540, pad = { 166, 0, 0, 580 }, align = "start", col { pad = 6, radius = 18, bg = "#120a0c", border = "#3a1018", shadow = { y = 14, blur = 30, color = "#00000066" }, screen } } }
end
return S
