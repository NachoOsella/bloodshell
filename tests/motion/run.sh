#!/usr/bin/env bash
# What moves in a window that stays open: how many times it changes size, what is seen halfway and what takes a click.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
log=$XDG_RUNTIME_DIR/bs.log
export WAYLAND_DEBUG=client
start "$root/tests/motion" 0.3
unset WAYLAND_DEBUG
# How many sizes were asked for with that width, and the last one.
sizes() { grep -a 'set_size(' "$log" | grep -ac "set_size($1, "; }
last() { grep -a "set_size($1, " "$log" | tail -n 1 | sed 's/.*set_size(//; s/).*//'; }
ask() { "$bs" ipc call t "$@" | tr -d '"'; }

# --- resize
before=$(sizes 210)
ask open > /dev/null
sleep 0.2
check "halfway, the window already has its last size" "210, 140" "$(last 210)"
check "what fits is seen" a9b665 "$(pixel 100 60)"
check "and what does not, no" 504945 "$(pixel 100 135)"
sleep 0.5
check "it arrives" a9b665 "$(pixel 100 135)"
check "it changed size once to grow" "$((before + 1))" "$(sizes 210)"
ask shut > /dev/null
sleep 0.15
check "while it shrinks it is still large" "210, 140" "$(last 210)"
sleep 0.6
check "it shrinks at the end" "210, 40" "$(last 210)"
check "also once" "$((before + 2))" "$(sizes 210)"

# --- a toast that takes the place of another
ask drop > /dev/null
sleep 0.35
check "the one that goes up is not cut on its way" 00ff00 "$(pixel 1870 45)"
sleep 0.6
check "it arrives" 00ff00 "$(pixel 1870 5)"
check "and then the surface shrinks" "100, 40" "$(last 100)"

if [[ -x $root/build/bench/input ]]; then
  coproc IN { "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  click() { input move "$1" "$2"; sleep 0.1; input click left; sleep 0.1; }
  input size 1920 1200
  # --- scale
  click 20 1100
  check "a click where it would be without scale does nothing" 0 "$(ask hits)"
  click 60 1100
  check "a click where it is seen does" 1 "$(ask hits)"
  # --- leave
  click 960 70
  check "it takes clicks before leaving" 2 "$(ask hits)"
  ask leave > /dev/null
  click 960 72
  check "while it leaves it does not" 2 "$(ask hits)"
  check "and it is still seen" "f?[01]?[01]?" "$(pixel 960 70)"
  sleep 0.8
else
  ask leave > /dev/null
  sleep 1
fi
check "it is gone" 504945 "$(pixel 960 70)"
grep -aE '^(error|warning|bloodshell)' "$log" > "$log.said"; mv "$log.said" "$log"
finish
