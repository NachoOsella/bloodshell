#!/usr/bin/env bash
# preview: another monitor and other windows, seen live.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
swaymsg create_output > /dev/null
swaymsg 'output HEADLESS-2 resolution 1600x800 position 3000 0; focus output HEADLESS-1' > /dev/null
# Sway copies windows since 1.11; Hyprland does it in its own way, which is imitated with FAKE=1.
WINDOWS=$(swaymsg -t get_version -r | python3 -c 'import json, sys; v = json.load(sys.stdin); print(int((v["major"], v["minor"]) >= (1, 11)))')
if [[ -n ${FAKE:-} ]]; then
  python3 "$root/tests/session/hyprland.py" "$XDG_RUNTIME_DIR/wayland-hypr" "$XDG_RUNTIME_DIR/orders" & fake=$!
  trap 'kill $fake' EXIT
  until [[ -S $XDG_RUNTIME_DIR/orders ]]; do sleep 0.05; done
  real=$WAYLAND_DISPLAY; export WAYLAND_DISPLAY=wayland-hypr
  grab() { WAYLAND_DISPLAY=$real pixel "$@"; }
else grab() { pixel "$@"; }; fi
start "$root/tests/preview" 1
until_is "a monitor, with its own shape" ff0000 grab 10 1050
check "it is as tall as it has to be" "202020 ffffff" "$(grab 150 1098) $(grab 150 1102)"
call color "#ffff00"
until_is "a change arrives by itself" ffff00 grab 10 1050
# Without the last column: the memory goes down by itself two seconds after starting.
frames() { "$bs" stats | grep -o 'previews.*' | sed 's/ *[0-9]*$//'; }
# shellcheck disable=SC2317  # until_is calls it
quiet() { local before; before=$(frames); sleep 0.6; [[ $before == "$(frames)" ]] && echo yes; }
if [[ -n ${FAKE:-} ]]; then
  # The imitation hands over its pictures a second later, which can fall in the middle.
  until_is "with nothing new, nothing is drawn" yes quiet
else
  # The last frame of the change may still be on its way.
  sleep 0.4
  before=$(frames); sleep 0.6
  check "with nothing new, nothing is drawn" "$before" "$(frames)"
fi
if [[ -n ${FAKE:-} ]]; then
  # The invented one paints each window with a color of its own, upside down, and says it changed every second.
  until_is "a window, the Hyprland way" ff8000 grab 260 1045
  until_is "and the right way up" 0080ff grab 260 1095
  until_is "a change" "80ff00" grab 260 1045
elif [[ $WINDOWS == 1 ]]; then
  until_is "a window" 0000ff grab 260 1045
  until_is "another one with the same name" 00ff00 grab 370 1045
  call second "#00ffff"
  until_is "a window that changes" 00ffff grab 370 1045
  call open false
  until_is "a window that closes" ffffff grab 370 1045
fi
call color "#ff00ff"
until_is "the rest go on" ff00ff grab 10 1050
call show false; sleep 0.3; call color "#123456"; call show true
until_is "it starts again when it is shown" 123456 grab 10 1050
finish
