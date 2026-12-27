-- What the whole gallery uses. `now()` is the second of the film that is being drawn: the pieces move with it and not
-- with the clock, so any instant can be drawn again.
local K = { film = state { t = 0, name = "", kind = "" } }

function K.now() return K.film.t end
-- From 0 to 1 between two instants, slowing down at the end.
function K.go(from, time)
  local u = math.max(0, math.min((K.now() - from) / (time or 0.4), 1))
  return 1 - (1 - u) ^ 4
end
function K.wave(speed, phase) return 0.5 + 0.5 * math.sin(K.now() * speed + (phase or 0)) end
-- Jumps every `every` seconds, for what changes from one thing to another.
function K.step(every, count) return math.floor(K.now() / every) % count + 1 end

function K.ic(name, size, color, line)
  return text { name, font = line and "IconsLine" or "Icons", size = size or 16, color = color, w = size or 16, h = size or 16, text_align = "center", leading = 1, tnum = false }
end
-- A config does not know where it is: plates.py says it, and by hand it is run from the root of the repository.
local pictures = env.GALLERY_IMG or "promo/gallery/img"
function K.img(name) return pictures .. "/" .. name .. ".png" end
function K.dot(size, color, more)
  local n = { w = size, h = size, radius = size / 2, bg = color }
  for k, v in pairs(more or {}) do n[k] = v end
  return row(n)
end
-- Sound levels, as if music were playing: each one with its own pulse on the beat of the film (128 a minute).
function K.levels(count, seed)
  local out, beat = {}, (K.now() * 128 / 60) % 1
  for i = 1, count do
    local a = math.sin(i * 1.7 + (seed or 0) + K.now() * (3 + i % 5)) * 0.5 + 0.5
    local b = math.sin(i * 0.9 - K.now() * 5.3 + (seed or 0) * 2) * 0.5 + 0.5
    out[i] = math.max(0.06, math.min(1, 0.12 + 0.45 * a * b + 0.55 * (1 - beat) ^ 2 * (0.35 + 0.65 * a)))
  end
  return out
end
function K.curve(count, seed, speed)
  local out = {}
  for i = 1, count do
    local x = i + K.now() * (speed or 6)
    out[i] = 0.42 + 0.22 * math.sin(x * 0.31 + seed) + 0.16 * math.sin(x * 0.83 + seed * 3) + 0.1 * math.sin(x * 1.9 + seed)
  end
  return out
end
function K.clock() local s = 34 + math.floor(K.now()); return string.format("09:41:%02d", s % 60) end
return K
