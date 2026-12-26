#!/usr/bin/env bash
# A menu that changes size while it is open. Sway 1.9 cannot move a popup and 1.12 can:
# to test both, SWAY_BIN=/path/to/sway bench/lib/session.sh 1 bash tests/popups/run.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
start "$root/tests/popups"
# Requested height, and where and at what size the aggregate was drawn.
menu() { "$bs" inspect | awk '/^menu@/ { m = 1; print $2 } /^[^ ]/ && !/^menu@/ { m = 0 } m && /key=extra/ { print $3 }' | tr '\n' ' '; }
call popup
until_is "opens" "320x[1-9]* " menu
before=$(menu | sed 's/.*x//; s/ //')
call extra 100
until_is "grows while open" "320x$((before + 108)) 300x100 " menu
call extra 40
until_is "shrinks" "320x$((before + 48)) 300x40 " menu
call popup
sleep 0.5
call extra 0
call popup
call extra 70
until_is "grows while it opens" "320x$((before + 78)) 300x70 " menu

# With the virtual pointer, if it is built (bench/lib/build.sh): a click outside closes it and one inside does not.
if [[ -x $root/build/bench/input ]]; then
  coproc IN { "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  click() { input move "$1" "$2"; sleep 0.1; input click left; sleep 0.5; }
  input size 1920 1200
  click 1750 60
  check "a click inside does not close it" "320x*" "$(menu)"
  click 1900 15
  check "the bar keeps responding" "" "$(menu)"
  click 1900 15
  check "and it opens it again" "320x*" "$(menu)"
  click 600 700
  check "a click outside closes it" "" "$(menu)"
fi
finish
