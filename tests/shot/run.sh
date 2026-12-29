#!/usr/bin/env bash
# `check` and `shot`, which work without a compositor: what they say is wrong, and that the picture is the one Sway shows.
# shellcheck disable=SC2317  # until_is calls the functions
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
here=$root/tests/shot
out=$XDG_RUNTIME_DIR
echo '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M12 2 L22 20 L2 20 Z" fill="#00ff00"/></svg>' > "$out/icon.svg"
alone() { env -u WAYLAND_DISPLAY "$bs" "$@" 2>&1; }
# json CODE: evaluates it with `d` as what came in.
json() { python3 -c 'import json, sys
d = json.load(sys.stdin)
def find(n, key):
    if n.get("key") == key or n.get("text") == key: return n
    return next((f for f in (find(c, key) for c in n.get("children", [])) if f), None)
print(eval(sys.argv[1]))' "$1"; }

# --- what is wrong
mkdir -p "$out/bad"
cat > "$out/bad/init.lua" <<'LUA'
theme { accent = "#ff0000" }
window { name = "x", anchor = { "topp" }, widht = 10, width = 100, height = 20, view = function()
  return row { key = "k", colr = "#fff", bg = "acent", w = "50%", align = "middel", shadow = { blurr = 3 }, animate = 10, ease = "fast",
    wipe = "50%", enter = { wipe = "none" }, exit = { wipe = "all" },
    text { "far too long for so little room", w = 40, color = "#12345" }, text { battery.percnt } }
end }
LUA
said=$(alone check "$out/bad")
check "it fails" 1 "$(alone check "$out/bad" > /dev/null; echo $?)"
for line in "unknown property 'colr'; did you mean 'color'" "there is no color 'acent' in the theme; did you mean 'accent'" "\`w\` is a number or a measure of the theme, not '50%'" "\`align\` does not know 'middel'" \
  "\`shadow\` has no field 'blurr'; did you mean 'blur'" "\`ease\` does not know 'fast'" "'#12345' is not a color" "unknown window property 'widht'; did you mean 'width'" "\`anchor\` does not know 'topp'" \
  "\`wipe\` is a number or a measure of the theme, not '50%'" "\`wipe\` is a number or a measure of the theme, not 'none'" "\`wipe\` is a number or a measure of the theme, not 'all'" \
  "the service \`battery\` has no 'percnt'; did you mean 'percent'" "x: row key='k'"; do
  check "it says: $line" "*$line*" "$said"
done
check "in JSON too" "False 13" "$(alone check --json "$out/bad" | json 'd["ok"], len(d["problems"])' | tr -d '(),')"
check "a text that does not fit is marked" True "$(alone shot --json "$out/bad" | json 'find(d["windows"][0]["tree"], "far too long for so little room")["cut"]')"
check "without a folder that exists" "could not read*" "$(alone check /nowhere)"

# --- what is not open
check "the menu starts closed" bar "$(alone shot --json "$here" | json '" ".join(w["name"] for w in d["windows"])')"
check "a click opens it" "bar menu" "$(alone shot --click menu --json "$here" | json '" ".join(w["name"] for w in d["windows"])')"
check "a command that does not exist is a problem" "*there is no group 'nope'*" "$(alone shot --ipc 'nope x' --tree "$here")"
check "a service filled in" "*\"80%\"*" "$(alone shot --eval 'fake("battery", { available = true, percent = 80 })' --tree "$here")"
printf 'window { name = "w", view = function() return text { system.cpu .. " " .. system.uptime } end }' > "$XDG_RUNTIME_DIR/parts.lua"
mkdir -p "$XDG_RUNTIME_DIR/parts" && mv "$XDG_RUNTIME_DIR/parts.lua" "$XDG_RUNTIME_DIR/parts/init.lua"
check "one that is made of parts" "*\"12 60\"*" "$(alone shot --eval 'fake("system", { cpu = 12, uptime = 60 })' --tree "$XDG_RUNTIME_DIR/parts")"

# --- what moves, at a given moment
mkdir -p "$out/move"
cat > "$out/move/init.lua" <<'LUA'
local ui = state { open = true, wide = false, late = false }
window { name = "w", width = 100, height = 20, visible = function() return ui.open end, view = function()
  return stack { row { h = 20, w = ui.wide and 100 or 20, bg = "#ff0000", animate = 100, ease = "linear", exit = { opacity = 0 } } }
end }
window { name = "late", width = 10, height = 10, visible = function() return ui.late end, view = function() return row {} end }
ipc.on("t", "wide", function() ui.wide = not ui.wide end)
ipc.on("t", "close", function() ui.open = false; timer(50, function() ui.late = true end) end)
LUA
# strip ARGS...: the size of the picture, and how many red pixels its first row has.
strip() {
  alone shot --window w --background '#000000' "$@" "$out/move" "$out/move.png" > /dev/null
  python3 - "$out/move.png" <<'PY'
import struct, sys, zlib
data, at, body = open(sys.argv[1], "rb").read(), 8, b""
while at < len(data):
    n, kind = struct.unpack(">I4s", data[at:at + 8])
    if kind == b"IHDR": w, h, _, color = struct.unpack(">IIBB", data[at + 8:at + 18])
    if kind == b"IDAT": body += data[at + 8:at + 8 + n]
    at += 12 + n
raw, k = zlib.decompress(body), 4 if color == 6 else 3
line = bytearray(raw[1:1 + w * k])
if raw[0] == 1:
    for i in range(k, len(line)): line[i] = line[i] + line[i - k] & 255
print("%dx%d" % (w, h), sum(line[i] > 200 for i in range(0, len(line), k)))
PY
}
check "without a moment, where it ends up" "100x20 100" "$(strip --ipc 't wide')"
check "halfway" "100x20 60" "$(strip --ipc 't wide' --at 50)"
check "one picture beside the other" "316x20 180" "$(strip --ipc 't wide' --at 0,50,100)"
check "a change halfway goes on from there" "100x20 60" "$(strip --ipc 't wide' --wait 50 --ipc 't wide' --at 0)"
windows_at() { alone shot --json "$@" "$out/move" | json '" ".join(w["name"] for w in d["windows"])'; }
check "a window that leaves is there until it is gone, and timers run" "w|w late|late" "$(windows_at --ipc 't close' --at 40)|$(windows_at --ipc 't close' --at 80)|$(windows_at --ipc 't close' --at 200)"
check "a moment that is not one" 2 "$(alone shot --at 80,40 "$out/move" > /dev/null; echo $?)"

# --- lock screen without locking
mkdir -p "$out/lock_ok" "$out/lock_bad"
cat > "$out/lock_ok/init.lua" <<'LUA'
window { name = "bar", anchor = { "top", "left", "right" }, height = 30, view = function()
  return row { button { key = "lock_btn", text = "Lock", on_click = session_lock } }
end }
lock_screen {
  view = function(monitor)
    return col {
      w_frac = 1, h_frac = 1, align = "center", justify = "center", gap = 8, bg = "#1d2021",
      text { "locked:" .. monitor.name },
      input { key = "pw", w = 240, h = 36, grow = 0, placeholder = lock.prompt },
      lock.caps_lock and text { "CAPS" },
      text { "err:" .. lock.error .. ":" .. lock.attempts },
    }
  end,
}
LUA
cat > "$out/lock_bad/init.lua" <<'LUA'
lock_screen {
  view = function() return col { colr = "#fff", text { lock.nope } } end,
}
LUA
check "check validates lock_screen even when unlocked" 1 "$(alone check "$out/lock_bad" > /dev/null; echo $?)"
bad_lock=$(alone check "$out/lock_bad")
check "check reports bad property inside lock_screen" "*unknown property 'colr'*" "$bad_lock"
check "check reports bad service field inside lock_screen" "*the service \`lock\` has no 'nope'*" "$bad_lock"
check "normal shot stays unlocked" bar "$(alone shot --json "$out/lock_ok" | json '" ".join(w["name"] for w in d["windows"])')"
check "shot --lock opens full-screen lock window" "1920 1200" "$(alone shot --lock --window lock --json "$out/lock_ok" | json 'd["windows"][0]["w"], d["windows"][0]["h"]' | tr -d '(),')"
check "shot --lock --type masks password input" "•••" "$(alone shot --lock --type secret --window lock --json "$out/lock_ok" | json 'find(d["windows"][0]["tree"], "pw")["text"]')"
check "shot --lock renders faked lock state" "*\"CAPS\"*" "$(alone shot --lock --eval 'fake("lock", { error = "Wrong", attempts = 2, caps_lock = true })' --window lock --tree "$out/lock_ok")"
check "shot --lock shows attempts and error" "*\"err:Wrong:2\"*" "$(alone shot --lock --eval 'fake("lock", { error = "Wrong", attempts = 2 })' --window lock --tree "$out/lock_ok")"
check "clicking a button calling session_lock opens lock in shot" "*\"locked:eDP-1\"*" "$(alone shot --click lock_btn --window lock --tree "$out/lock_ok")"
check "shot --lock without lock_screen shows built-in view" "*\"Session locked\"*" "$(alone shot --lock --window lock --tree "$here")"
check "shot --lock writes a PNG" 0 "$(alone shot --lock --type password "$out/lock_ok" "$out/lock_preview.png" > /dev/null; echo $?)"

rm -rf "$XDG_RUNTIME_DIR/new"
check "the first config, with what an editor needs" "*types/bloodshell.lua" "$(alone new "$XDG_RUNTIME_DIR/new")"

# --- the same as on the screen
size=$(swaymsg -t get_outputs | python3 -c 'import json, sys; r = json.load(sys.stdin)[0]["rect"]; print("%dx%d" % (r["width"], r["height"]))')
swaymsg -q output HEADLESS-1 bg '#5c6370' solid_color 2> /dev/null
apart() { python3 - "$out/$1.ppm" "$out/$2.png" <<'PY'
import struct, sys, zlib
ppm = open(sys.argv[1], "rb").read().split(b"\n", 3)
w, h = map(int, ppm[1].split())
data = open(sys.argv[2], "rb").read()
at, body = 8, b""
while at < len(data):
    n, kind = struct.unpack(">I4s", data[at:at + 8])
    if kind == b"IHDR": pw, ph, _, color = struct.unpack(">IIBB", data[at + 8:at + 18])
    if kind == b"IDAT": body += data[at + 8:at + 8 + n]
    at += 12 + n
raw, k = zlib.decompress(body), 4 if color == 6 else 3
if (pw, ph) != (w, h): sys.exit(print("another size: %dx%d and %dx%d" % (w, h, pw, ph)))
old, worst, stride = bytearray(pw * k), 0, pw * k
for y in range(150):  # The bar and the menu.
    kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
    for i in range(stride):
        a, b, c = line[i - k] if i >= k else 0, old[i], old[i - k] if i >= k else 0
        if kind == 1: line[i] = line[i] + a & 255
        elif kind == 2: line[i] = line[i] + b & 255
        elif kind == 3: line[i] = line[i] + (a + b >> 1) & 255
        elif kind == 4:
            p = a + b - c
            line[i] = line[i] + min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2] & 255
    old = line
    row = ppm[3][y * w * 3:(y + 1) * w * 3]
    for x in range(400): worst = max(worst, *(abs(line[x * k + i] - row[x * 3 + i]) for i in range(3)))
print("same" if worst <= 3 else "different by %d" % worst)
PY
}
start "$here"
drawn() { sleep 0.4; grim -o HEADLESS-1 -t ppm "$out/$1.ppm"; }
if [[ $(pixel 700 300) == 5c6370 ]]; then
  alone shot --size "$size" --click menu "$here" "$out/open.png" > /dev/null
  call set open true; drawn open
  check "the picture is the one of the screen, with a menu" same "$(apart open open)"
  call set open false
  alone shot --size "$size" --eval 'theme { back = "#403020" }' "$here" "$out/other.png" > /dev/null
  views() { "$bs" stats | awk '/^bar@/ {print $6}'; }
  a=$(views); call theme '#403020'; drawn other
  check "a new theme is painted" same "$(apart other other)"
  check "without running the view" "$a" "$(views)"
else echo "skip  the background of Sway could not be set"; fi

# --- a loop
frames() { "$bs" stats | awk '/^loop@/ {print $2}'; }
call set loop true; sleep 0.3
a=$(frames); sleep 1; b=$(frames)
check "a loop draws its steps and no more" yes "$( ((b - a >= 8 && b - a <= 11)) && echo yes || echo "$((b - a)) frames in a second")"
check "the tree of what is on the screen" True "$("$bs" inspect --json | json 'any(w["name"].startswith("loop") and w["tree"]["w"] == 60 for w in d)')"
woken() { awk '/^voluntary/ {print $2}' "/proc/$pid/status"; }
asleep() { local a; a=$(woken); sleep 1; echo "$(($(woken) - a))"; }
# The battery looks for the system bus again after 1, 2, 4... seconds if there is none: one of those can fall in the
# second that is measured, but a loop that goes on wakes it up in all of them.
call set hidden true; sleep 0.3
until_is "one that is not seen wakes up nobody" 0 asleep
call set hidden false; swaymsg -q output HEADLESS-1 power off; sleep 0.3
until_is "with the screen off, neither" 0 asleep
swaymsg -q output HEADLESS-1 power on

# --- with the graphics card
if [[ -f $out/open.png ]]; then
  "$bs" quit; wait "$pid"
  BLOODSHELL_ARGS=--gpu start "$here" 1
  call set open true
  # shellcheck disable=SC2317  # until_is calls it
  matches() { grim -o HEADLESS-1 -t ppm "$out/$1.ppm" && apart "$1" "$2"; }
  until_is "--gpu draws the same" same matches card open
fi

# --- the first config and the documentation
check "new writes a config that works" "ok*" "$(alone new "$out/first" > /dev/null; alone check "$out/first")"
echo "-- mine" > "$out/first/init.lua"; alone new "$out/first" > /dev/null
check "and does not touch what is there" "-- mine" "$(cat "$out/first/init.lua")"
for name in minimal full sway; do
  alone new --template "$name" "$out/$name" > /dev/null
  check "the template $name is its example" "" "$(for f in "$root/examples/$name"/*.lua; do cmp "$f" "$out/$name/${f##*/}" 2>&1; done)"
  check "and works" "ok*" "$(alone check "$out/$name")"
done
check "a template does not go next to a config" "*init.lua was already there*" "$(alone new --template full "$out/first" 2>&1)"
check "nor leaves half of it" "" "$(find "$out/first" -name bar.lua)"
check "one that does not exist says which ones do" "*'other'*full: *" "$(alone new --template other "$out/other" 2>&1)"
check "and none, too" "which template?*minimal: *" "$(alone new --template 2>&1)"
check "the documentation of a name" "*\`radius\`*" "$(alone docs radius)"
finish
