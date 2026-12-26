#!/usr/bin/env bash
# Abre y cierra 500 veces cada tipo de ventana, y saca y pone un monitor 60 veces. Cada caso corre en
# su propio Sway, todos a la vez. Falla si la segunda mitad termina con más memoria privada que la
# primera, con más descriptores o con una ventana de más. Uso: tests/ventanas.sh [VECES]
set -euo pipefail
cd "$(dirname "$0")/.."
times=${1:-500}
if [[ -z ${BENCH_COMP_PID:-} ]]; then
  pids=()
  for kind in popup overlay toast monitor; do
    bench/lib/session.sh 1.25 "$PWD/tests/ventanas.sh" "$times" "$kind" 2> >(grep -v dbus-daemon >&2) & pids+=($!)
  done
  fail=0
  for p in "${pids[@]}"; do wait "$p" || fail=1; done
  exit $fail
fi
kind=$2
bs=build/bloodshell
$bs run tests/ventanas & pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
sleep 0.6
memory() { awk '/^Pss_Anon:/ { print $2 }' "/proc/$pid/smaps_rollup"; }
fds() { find "/proc/$pid/fd" -mindepth 1 | wc -l; }
windows() { $bs inspect | grep -c '^[^ ].*@' || true; }
once() {
  case $kind in
    popup | overlay) $bs ipc call t "$kind"; sleep 0.012; $bs ipc call t "$kind"; sleep 0.012 ;;
    toast) $bs ipc call t toast 60; sleep 0.05 ;;
    monitor)
      swaymsg -q create_output; sleep 0.12
      $bs ipc call t popup; sleep 0.03
      last=$(swaymsg -t get_outputs -r | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["name"])')
      swaymsg -q output "$last" unplug; sleep 0.06
      $bs ipc call t close; sleep 0.03 ;;
  esac
}
# La primera mitad llena las cachés: con menos vueltas, lo que crece no dice nada.
[[ $kind == monitor ]] && times=$((times < 60 ? times : 60))
half=$((times / 2))
for ((i = 0; i < half; i++)); do once; done
sleep 1.5; before=$(memory) fd=$(fds)
for ((i = half; i < times; i++)); do once; done
sleep 1.5; after=$(memory)
echo "$kind x$times: $before -> $after KB privados, $fd -> $(fds) descriptores, $(windows) ventanas"
if (( after - before > 400 || $(fds) != fd || $(windows) != 1 )); then echo "  FALLA"; exit 1; fi
kill -0 $pid
