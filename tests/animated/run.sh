#!/usr/bin/env bash
# `play` in an image: a GIF moves, stops when it says, and costs nothing while nobody can see it.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
python3 - "$XDG_RUNTIME_DIR" <<'PY'
import sys
# 2 by 1, one color per frame: red, green, blue.
def gif(ms, turns):
    out = b"GIF89a" + bytes([2, 0, 1, 0, 0x81, 0, 0, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255])
    if turns is not None: out += b"\x21\xff\x0bNETSCAPE2.0" + bytes([3, 1, turns, 0, 0])
    for c in (1, 2, 3):
        bits = 4 | c << 3 | c << 6 | 5 << 9
        out += bytes([0x21, 0xf9, 4, 4, ms // 10, 0, 0, 0, 0x2c, 0, 0, 0, 0, 2, 0, 1, 0, 0, 2, 2, bits & 255, bits >> 8, 0])
    return out + b"\x3b"
open(sys.argv[1] + "/a.gif", "wb").write(gif(50, 0))
open(sys.argv[1] + "/once.gif", "wb").write(gif(50, None))
PY
frames() { "$bs" stats | awk '/^all@/ {print $2}'; }
# The colors seen at a point during a while.
seen() { for _ in $(seq 25); do pixel "$1" 20; done | sort -u | tr '\n' ' '; }
start "$root/tests/animated"
check "it goes through its frames" "0000ff 00ff00 ff0000 " "$(seen 10)"
check "without play it stays on the first one" "ff0000 " "$(seen 50)"
check "without a loop it plays once" "0000ff " "$(seen 90)"
a=$(frames); sleep 1; b=$(frames)
check "each frame is drawn once" yes "$( ((b - a >= 17 && b - a <= 22)) && echo yes || echo "$((b - a)) frames in a second")"
call set play false; sleep 0.2
a=$(frames); sleep 0.5
check "stopped, it draws nothing, not even for the one that is cut out" "$a" "$(frames)"
check "and it is on the first frame" "ff0000 " "$(seen 10)"
call set play true
check "it can go on" "0000ff 00ff00 ff0000 " "$(seen 10)"
woken() { awk '/^voluntary/ {print $2}' "/proc/$pid/status"; }
asleep() { local a; a=$(woken); sleep 1; echo "$(($(woken) - a))"; }
swaymsg -q output HEADLESS-1 power off; sleep 0.3
check "with the screen off nothing wakes up" 0 "$(asleep)"
swaymsg -q output HEADLESS-1 power on; sleep 0.3
check "and it goes on when it is back" "0000ff 00ff00 ff0000 " "$(seen 10)"
call set open false; sleep 0.2
check "closed, neither" 0 "$(asleep)"
finish
