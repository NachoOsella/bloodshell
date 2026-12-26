#!/usr/bin/env bash
# Takes a screenshot of each screen of the full config in Quickshell and in bloodshell, at the same time and
# with the same data, and leaves them in pairs (Quickshell on the left, bloodshell on the right).
#   bench/parity.sh DOTFILES OUTPUT [SCALES...]
# QS_BIN picks the Quickshell (default `qs`). It needs a Sway with xdg_wm_base 3 or newer: with an older one
# Quickshell closes its own menus. It needs grim, notify-send and Python with Pillow.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ -z ${BENCH_COMP_PID:-} ]]; then
  dots=$(realpath "$1") out=$(realpath -m "$2"); shift 2
  raw=$(mktemp -d); trap 'rm -rf "$raw"' EXIT
  # All the scales at once: nothing is measured here.
  [[ $# -gt 0 ]] || set -- 1.25
  pids=()
  for scale in "$@"; do
    for kind in qs bs; do
      "$here/lib/session.sh" "$scale" "$here/world/run.sh" "$0" "$kind" "$dots" "$raw/$scale-$kind" 2> "$raw/$scale-$kind.log" & pids+=($!)
    done
  done
  for p in "${pids[@]}"; do wait "$p" || { tail -n 20 "$raw/"*.log >&2; exit 1; }; done
  for scale in "$@"; do python3 "$here/parity.py" "$raw/$scale-qs" "$raw/$scale-bs" "$out/$scale"; done
  exit
fi
kind=$1 dots=$2 out=$3
mkdir -p "$out"
if [[ $kind == qs ]]; then
  conf=$dots/quickshell/.config/quickshell
  "${QS_BIN:-qs}" -p "$conf" > "$out/log" 2>&1 & pid=$!
  ipc() { "${QS_BIN:-qs}" ipc -p "$conf" call "$@" > /dev/null; }
else
  bs=$here/../build/bloodshell
  "$bs" run "$dots/bloodshell/.config/bloodshell" > "$out/log" 2>&1 & pid=$!
  ipc() { "$bs" ipc call "$@" > /dev/null; }
fi
trap 'kill $pid 2> /dev/null || true' EXIT
shot() { grim "$out/$1.png"; }
fake() { gdbus call --session -d test.Fake -o /fake -m test.Fake.Run "$1" > /dev/null; }
for _ in $(seq 60); do ipc shell closePopups 2> /dev/null && break; sleep 0.25; done
sleep 3; shot bar
# Quickshell freezes in Sway if a menu changes size while it appears: the clipboard and the control
# center grow when their data arrives. The second time, they already have it.
for m in clipboard control; do ipc shell togglePopup "$m"; sleep 0.8; ipc shell closePopups; sleep 0.4; done
for m in control network sound bluetooth energy system media calendar power clipboard calculator; do
  ipc shell togglePopup "$m"; sleep 1.4; shot "menu-$m"; ipc shell closePopups; sleep 0.4
done
ipc shell toggleCalculator; sleep 0.4; ipc calculator evaluate "sqrt(144) * 3" 2> /dev/null || true; sleep 1; shot calculator-result; ipc shell closePopups; sleep 0.4
ipc shell showVolumeOsd; sleep 0.5; shot osd-volume; sleep 0.5
ipc shell showBrightnessOsd; sleep 0.5; shot osd-brightness
notify-send -a Discord "Marina" "Coming to lunch on <b>Sunday</b>? We are grilling."
notify-send -a Mail "New message" "Weekly summary with all the open items of the project and the delivery dates left for January."
notify-send -u critical -a System "Battery low" "5% left"
sleep 2.2; shot toasts
ipc shell toggleNotificationCenter; sleep 1; shot menu-notifications
ipc shell closePopups; sleep 0.4
fake "start_tray()"; fake "player.put(MP + '.Player', 'PlaybackStatus', 'Playing')"
ipc session toggleIdleInhibit; ipc notifications toggleDoNotDisturb; sleep 1.2; shot bar-states
ipc shell toggleScreenshotMenu; sleep 1.2; shot screenshot
