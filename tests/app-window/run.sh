#!/usr/bin/env bash
# app_window: what Sway sees of our normal windows, and what they learn from it.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
swaymsg 'for_window [app_id="bloodshell.settings"] floating enable' > /dev/null
start "$root/tests/app-window"
# app|title|floating|width of every window.
seen() { swaymsg -t get_tree | python3 -c 'import json, sys
def walk(n):
    if n.get("pid"): print(n["app_id"], n["name"], n["type"], str(n["window_rect"]["width"]) + "x" + str(n["window_rect"]["height"]), sep="|")
    for c in n["nodes"] + n["floating_nodes"]: walk(c)
walk(json.load(sys.stdin))'; }
check "starts closed" "" "$(seen)"
call show
until_is "opens with its size, title and program" "bloodshell.settings|Settings|floating_con|500x300" seen
until_is "knows it has the focus" "open 500x300 focused" call now
call title "Other"
until_is "the title follows what it reads" "bloodshell.settings|Other|*" seen
swaymsg '[app_id="bloodshell.settings"] resize set 640 400' > /dev/null
until_is "the compositor resizes it" "open 640x400 focused" call now
until_is "and it is drawn whole" 00ff00 pixel 735 495
call full true
until_is "full screen" "open 1920x1200 focused full" call now
call full false
until_is "and back" "open 640x400 focused" call now
call ask
until_is "one that belongs to it floats" "bloodshell|Sure?|floating_con|120x60" eval "seen | grep Sure"
swaymsg '[title="Sure"] kill' > /dev/null
until_is "asked to close, the config decides" "false" call asking
if [[ -x $root/build/bench/input ]]; then
  coproc IN { "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  input size 1920 1200
  swaymsg '[app_id="bloodshell.settings"] move absolute position 100 100' > /dev/null; sleep 0.3
  input key a
  until_is "keys arrive" a call key
  input move 130 155; sleep 0.1; input click left
  until_is "a menu inside the window" ff00ff pixel 101 172
  input move 1500 900; sleep 0.1; input click left
  until_is "a click outside closes it" "false" call menu
  input move 300 110; sleep 0.1; input down left; sleep 0.2; input move 400 210; sleep 0.1; input up left
  until_is "dragging the header moves it" 0000ff pixel 230 210
fi
swaymsg '[app_id="bloodshell.settings"] kill' > /dev/null
until_is "closing it" "closed *" call now
until_is "nothing is left" "" seen
call show
until_is "opens again" "*|500x300" seen
finish
