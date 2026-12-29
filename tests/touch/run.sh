#!/usr/bin/env bash
# touch: a finger clicks, drags, scrolls and holds. The finger is the pointer, disguised by finger.py.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
[[ -x $root/build/bench/input ]] || "$root/bench/lib/build.sh"
real=$WAYLAND_DISPLAY
python3 "$root/tests/touch/finger.py" "$XDG_RUNTIME_DIR/wayland-finger" & fake=$!
coproc INPUT { "$root/build/bench/input"; }
trap 'kill $fake $INPUT_PID 2> /dev/null' EXIT
until [[ -S $XDG_RUNTIME_DIR/wayland-finger ]]; do sleep 0.05; done
hand() { for order in "$@"; do echo "$order" >&"${INPUT[1]}"; read -r _ <&"${INPUT[0]}"; done; }
color() { WAYLAND_DISPLAY=$real pixel "$@"; }
export WAYLAND_DISPLAY=wayland-finger
start "$root/tests/touch" 0.3
# The button is looked at away from the finger: older versions of Sway draw the cursor in what is captured.
hand "size 1920 1200" "move 100 25"
check "without touching there is nothing" "202020" "$(color 160 40)"

hand "down left"
until_is "lit under the finger" "00ff00" color 160 40
hand "up left"
until_is "a tap is a click, where it was" "click 100,25" call said
until_is "and nothing stays lit" "202020" color 160 40
hand "down left" "move 104 28" "up left"
until_is "a finger that trembles also clicks" "click 100,25" call said

hand "down left" "sleep 650"
until_is "still for a while it is the right click" "right" call said
hand "up left"; sleep 0.1
check "and letting go is not another one" "" "$(call said)"
hand "move 100 375" "down left" "sleep 650" "up left"
until_is "without a right click it goes on being a click" "in|plain|out" call said

hand "move 50 75" "down left" "move 100 75" "move 300 75" "up left"
until_is "drags, even out of the window" "start 25|*|end 100" call said
hand "move 100 75" "down left" "sleep 650" "up left"
until_is "a drag that is still is a drag" "start 50|end 50" call said

check "the first row" "ff0000" "$(color 100 110)"
hand "move 100 260" "down left" "move 100 240" "move 100 190" "up left"
until_is "scrolls what it drags" "0000ff" color 100 110
check "without clicking on it" "" "$(call said)"
hand "move 100 110" "click left"
until_is "and what is there now can be tapped" "row 2" call said
hand "move 100 150" "down left" "move 100 170" "move 100 390" "up left"
until_is "back to the beginning" "ff0000" color 100 110
hand "move 100 120" "click left"
until_is "where it stops" "row 1" call said
hand "move 100 150" "down left" "move 100 170" "move 100 290" "up left"; sleep 0.1
check "one that cannot go further does not click either" "" "$(call said)"

hand "move 100 25" "down left" "down right" "up right" "up left"
until_is "a second finger does not count" "click 100,25" call said
hand "down left" "down middle" "up middle" "up left"; sleep 0.1
check "one that the compositor takes away does nothing" "" "$(call said)"
until_is "and leaves nothing lit" "202020" color 160 40
hand "click left"
until_is "the next one works" "click 100,25" call said

hand "move 100 325" "click left"
until_is "opens a menu" "true" call menu
sleep 0.3
hand "move 240 325" "click left"
until_is "taps inside of it" "inside" call said
hand "move 900 900" "click left"
until_is "and a tap outside closes it" "closed" call said
check "closed" "false" "$(call menu)"
finish
