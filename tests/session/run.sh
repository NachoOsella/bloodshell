#!/usr/bin/env bash
# idle, shortcut and inhibit_shortcuts. The shortcuts, against an invented Hyprland on top of Sway.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
python3 "$root/tests/session/hyprland.py" "$XDG_RUNTIME_DIR/wayland-hypr" "$XDG_RUNTIME_DIR/orders" & fake=$!
trap 'kill $fake' EXIT
until [[ -S $XDG_RUNTIME_DIR/orders ]]; do sleep 0.05; done
order() { python3 -c 'import socket, sys
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(sys.argv[2].encode()); print(s.recv(4000).decode(), end="")' "$XDG_RUNTIME_DIR/orders" "$*"; }
cp -r "$root/tests/session" "$XDG_RUNTIME_DIR/shell"
real=$WAYLAND_DISPLAY
export WAYLAND_DISPLAY=wayland-hypr
start "$XDG_RUNTIME_DIR/shell"
check "registers its shortcuts" $'bloodshell:menu Opens the menu\nbloodshell:other other' "$(order list)"
until_is "notices that nobody is there" ff0000 eval "WAYLAND_DISPLAY=$real pixel 960 10"
check "and says so" "away" "$(call log)"
call clear
order press menu; order release menu
until_is "hears a shortcut go down and up" "down up" call log
sed -i 's/Opens the menu/Opens it/; s/name = "other"/name = "third"/' "$XDG_RUNTIME_DIR/shell/init.lua"
until_is "a reload changes them without repeating any" $'bloodshell:menu Opens it\nbloodshell:third third' order list
order press third
until_is "and they work" "*other" call log
check "a window that does not ask for it has no opacity" "" "$(order opacity)"
call veil true
until_is "opens with its opacity" "0.50 " order opacity
drawn() { "$bs" stats | awk '$1 ~ /^veil@/ { print $2 }'; }
before=$(drawn)
for v in 0.25 0.25 7 0; do call fade "$v"; done
until_is "changes it, once each and never out of range" "0.50 0.25 1.00 0.00 " order opacity
check "without drawing the window again" "$before" "$(drawn)"
call veil false; sleep 0.2; call fade 0.75; call veil true
until_is "closed it is forgotten, and it opens with the new one" "0.50 0.25 1.00 0.00 0.75 " order opacity
call veil false
if [[ -x $root/build/bench/input ]]; then
  coproc IN { WAYLAND_DISPLAY=$real "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  sleep 0.6; call clear
  input key a
  until_is "notices that somebody is back" "back*" call log
  swaymsg "bindsym Ctrl+b exec touch $XDG_RUNTIME_DIR/taken" > /dev/null
  input key ctrl+b
  until_is "the compositor has its keys" yes eval "[[ -e $XDG_RUNTIME_DIR/taken ]] && echo yes"
  rm -f "$XDG_RUNTIME_DIR/taken"
  call stop; call clear; call hold true; sleep 0.3
  input key ctrl+b
  until_is "a window can keep them" "ctrl+b" call log
  check "and then the compositor does not see them" no "$([[ -e $XDG_RUNTIME_DIR/taken ]] || echo no)"
  call hold false; sleep 0.3
  call clear
  input key ctrl+b
  until_is "and gives them back" yes eval "[[ -e $XDG_RUNTIME_DIR/taken ]] && echo yes"
  sleep 0.6
  check "after stop() it says no more" "" "$(call log)"
fi
kill "$pid"; wait "$pid" 2> /dev/null
export WAYLAND_DISPLAY=$real
start "$XDG_RUNTIME_DIR/shell"
check "without Hyprland the first config does not complain" "" "$(cat "$XDG_RUNTIME_DIR/bs.log")"
if [[ -x $root/build/bench/input ]]; then
  "$bs" binds sway "$XDG_RUNTIME_DIR/shell" | grep -v '^#' | while read -r line; do swaymsg -q -- "${line/exec bloodshell/exec $bs}"; done
  # The two calls are two processes, and the second one can arrive first.
  call stop; call clear
  "$bs" ipc call shortcut menu up; "$bs" ipc call shortcut menu
  check "let go before it went down, it still ends up" "down up" "$(call log)"
  "$bs" ipc call shortcut menu; "$bs" ipc call shortcut menu up
  check "and the next one does not wait" "down up down up" "$(call log)"
  sleep 0.4
  check "nor is any left over" "down up down up" "$(call log)"
  call clear; "$bs" ipc call shortcut menu up
  until_is "one that never went down is heard too" "up" call log
  # Without the idle notice, that would come between the two if this took long to get here.
  call stop; call clear; input key ctrl+alt+m
  until_is "in Sway, with what binds wrote" "down up" call log
fi
finish
