-- Texts of every kind: many sizes and weights, several lines, ellipsis, numbers, other alphabets and icons. It is
-- choosing fonts, shaping, breaking lines and drawing glyphs. It uses the fonts of the machine: compare on the same one.
defaults { font = "sans-serif", size = 12, color = "#ebdbb2" }
local WORDS = "The quick brown fox jumps over the lazy dog while the bar waits for something to change and then draws only that. "
local WORLD = { "Ünïcödé àéîõü ñandú", "Ελληνικά και άλλα", "Русский текст здесь", "→ ⇒ ✓ ✗ ★ ● ■ ▲ ∑ √ ∞", "½ ¾ € £ ¥ © ® ™ § ¶", "fi fl ffi ffl AVA To" }
local ICONS = { "󰥔", "󰖩", "󰂯", "󰁹", "󰕾", "󰃠", "󰍛", "󰋊", "󰐥", "󰌾", "󰒲", "󰜉" }
local FONTS = { "sans-serif", "serif", "monospace" }

local function column(n) n.gap, n.w, n.grow, n.align = 4, 0, 1, "stretch"; return col(n) end

local function styles_of()
  local out = {}
  for _, font in ipairs(FONTS) do
    for size = 9, 20 do
      out[#out + 1] = text { font .. " " .. size .. " Handgloves", font = font, size = size, weight = size % 4 * 200 + 100, italic = size % 3 == 0 }
    end
  end
  return column(out)
end

local function paragraphs()
  local out = {}
  for i = 1, 14 do
    out[i] = text { i .. ". " .. WORDS:rep(2) .. "<b>bold " .. i .. "</b> &amp; <i>italic</i>", markup = true, lines = i % 3 + 2, size = 10 + i % 4,
      leading = 1.1 + i % 3 / 10, tracking = i % 5 / 10, text_align = ({ "start", "center", "end" })[i % 3 + 1] }
  end
  return column(out)
end

local function numbers()
  local out = {}
  for i = 1, 50 do
    local n = i * 7919 % 100003
    out[i] = row { gap = 8, text { ("%06d"):format(n), tnum = true, w = 60 }, text { ("%.3f"):format(n / 977), tnum = false, w = 60 },
      text { WORDS, grow = 1, w = 0, size = 11, color = "#a89984" }, text { ("%d%%"):format(n % 101), reserve = "100%", text_align = "end" } }
  end
  return column(out)
end

local function symbols()
  local out = {}
  for i = 1, 28 do
    local line = { gap = 6 }
    for k = 0, 5 do line[#line + 1] = icon { ICONS[(i + k) % #ICONS + 1], size = 12 + (i + k) % 8, font = "Symbols Nerd Font" } end
    line[#line + 1] = text { WORLD[i % #WORLD + 1], size = 11 + i % 5, grow = 1, w = 0 }
    out[i] = row(line)
  end
  return column(out)
end

window {
  name = "text", width = 1920, height = 1080,
  view = function()
    return row { w = 1920, h = 1080, pad = 10, gap = 14, bg = "#282828", align = "start", styles_of(), paragraphs(), numbers(), symbols() }
  end,
}
