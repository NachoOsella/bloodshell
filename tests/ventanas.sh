#!/usr/bin/env bash
# Abre y cierra 500 veces cada tipo de ventana, y saca y pone un monitor 20 veces. Falla si al
# terminar hay más memoria, más descriptores o una ventana de más. Uso: tests/ventanas.sh [VECES]
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z ${BENCH_SWAY_PID:-} ]]; then exec bench/lib/session.sh 1.25 "$PWD/tests/ventanas.sh" "$@"; fi
times=${1:-500}
bs=build/bloodshell
$bs run tests/ventanas & pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
sleep 0.5
pss() { awk '/^Pss:/ { print $2 }' "/proc/$pid/smaps_rollup"; }
fds() { find "/proc/$pid/fd" -mindepth 1 | wc -l; }
windows() { $bs inspect | grep -c '^[^ ].*@' || true; }
settle() { sleep 0.6; }
toggle() { for ((i = 0; i < $2; i++)); do $bs ipc call t "$1"; sleep "$3"; $bs ipc call t "$1"; sleep "$3"; done; }
toasts() { for ((i = 0; i < $1; i++)); do $bs ipc call t toast 60; sleep 0.05; done; sleep 1; }
fail=0
check() {
  local before=$1 fd=$2 name=$3 after; after=$(pss)
  echo "$name: $before -> $after KB, $fd -> $(fds) descriptores, $(windows) ventanas"
  (( after - before < 700 && $(fds) == fd )) || { echo "  FALLA"; fail=1; }
}
# La primera vuelta llena las cachés; lo que se mide es lo que crece después.
toggle popup 20 0.02; toggle overlay 20 0.02; toasts 45; settle
a=$(pss) f=$(fds)
toggle popup "$times" 0.012; settle; check "$a" "$f" "menú x$times"
a=$(pss); toggle overlay "$times" 0.012; settle; check "$a" "$f" "overlay x$times"
a=$(pss); toasts "$times"; settle; check "$a" "$f" "avisos x$times"
a=$(pss)
for _ in $(seq 20); do
  swaymsg -q create_output; sleep 0.12
  $bs ipc call t popup; sleep 0.03
  last=$(swaymsg -t get_outputs -r | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["name"])')
  swaymsg -q output "$last" unplug; sleep 0.06
  $bs ipc call t close; sleep 0.03
done
settle; check "$a" "$f" "monitor x20"
[[ $(windows) == 1 ]] || { echo "quedaron ventanas de más"; fail=1; }
kill -0 $pid
exit $fail
