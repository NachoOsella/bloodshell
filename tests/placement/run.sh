#!/usr/bin/env bash
# Where things open: menus beside a vertical bar, above one at the bottom and hanging from another menu, the
# monitor's data, and clicks that go through what is not drawn.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
start "$root/tests/placement"
check "the monitor says where it is and its scale" "1 1920x1200+0+0 1 60" "$(call monitor)"
until_is "beside a vertical bar, lined up at the top" ff0000 pixel 71 201
check "with the offset asked for" 504945 "$(pixel 65 201)"
check "lined up at the bottom" 00ff00 "$(pixel 71 479)"
check "and it does not go past" 504945 "$(pixel 71 481)"
check "above a bar at the bottom" ffff00 "$(pixel 795 1131)"
call sub
until_is "a menu that hangs from another one" 0000ff pixel 191 251
call menus
until_is "closing the first one takes the second" 504945 pixel 191 251
call menus
until_is "and it comes back with it" 0000ff pixel 191 251
call menus
if [[ -x $root/build/bench/input ]]; then
  coproc IN { "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  input size 1920 1200
  input move 1550 50; sleep 0.1; input click left
  until_is "a click on what is drawn" "1 0" call clicks
  input move 1750 50; sleep 0.1; input click left
  until_is "a click on a gap goes to what is behind" "1 1" call clicks
fi
swaymsg output HEADLESS-1 scale 1.5 > /dev/null
until_is "another scale arrives by itself" "1 1280x800+0+0 1.5 60" call monitor
finish
