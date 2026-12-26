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
WAYLAND_DISPLAY=$real start "$XDG_RUNTIME_DIR/shell"
check "without Hyprland it says how to do it" 2 "$(grep -c 'only Hyprland' "$XDG_RUNTIME_DIR/bs.log")"
: > "$XDG_RUNTIME_DIR/bs.log"
finish
