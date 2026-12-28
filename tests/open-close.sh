#!/usr/bin/env bash
# Opens and closes each kind of window 500 times, and unplugs and plugs a monitor 60 times. Each case runs in
# its own Sway, all at once. It fails if the second half ends with more private memory than the
# first, with more descriptors or with one more window. Usage: tests/open-close.sh [TIMES]
# To exercise just the linear buffers without opening GL popups on every output:
#   BENCH_GPU=1 bench/lib/session.sh 1.25 tests/open-close.sh 60 bar-monitor
set -euo pipefail
cd "$(dirname "$0")/.."
times=${1:-500}
if [[ -z ${BENCH_COMP_PID:-} ]]; then
  err=$(mktemp -d)
  trap 'rm -rf "$err"' EXIT
  pids=()
  for kind in popup overlay toast monitor; do
    bench/lib/session.sh 1.25 "$PWD/tests/open-close.sh" "$times" "$kind" 2>"$err/$kind" & pids+=($!)
  done
  fail=0
  for p in "${pids[@]}"; do wait "$p" || fail=1; done
  for kind in popup overlay toast monitor; do grep -v dbus-daemon "$err/$kind" >&2 || true; done
  exit $fail
fi
kind=$2
bs=build/bloodshell
# shellcheck disable=SC2086  # same optional flags as tests/lib.sh
$bs run ${BLOODSHELL_ARGS:-} tests/popups & pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
for _ in $(seq 100); do
  kill -0 "$pid" 2>/dev/null || break
  "$bs" ipc list >/dev/null 2>&1 && break
  sleep 0.05
done
sleep 0.1
memory() { awk '/^Pss_Anon:/ { print $2 }' "/proc/$pid/smaps_rollup"; }
fds() { find "/proc/$pid/fd" -mindepth 1 | wc -l; }
windows() { $bs inspect | grep -c '^[^ ].*@' || true; }
once() {
  case $kind in
    popup | overlay) $bs ipc call t "$kind"; sleep 0.012; $bs ipc call t "$kind"; sleep 0.012 ;;
    toast) $bs ipc call t toast 60; sleep 0.05 ;;
    monitor | bar-monitor)
      swaymsg -q create_output; sleep 0.12
      if [[ $kind == monitor ]]; then $bs ipc call t popup; sleep 0.03; fi
      last=$(swaymsg -t get_outputs -r | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["name"])')
      swaymsg -q output "$last" unplug; sleep 0.06
      $bs ipc call t close; sleep 0.03 ;;
  esac
}
# The first half fills the caches: with fewer rounds, what grows says nothing.
[[ $kind == monitor || $kind == bar-monitor ]] && times=$((times < 60 ? times : 60))
half=$((times / 2))
for ((i = 0; i < half; i++)); do once; done
# Two seconds after the last window closes, bloodshell gives back what it does not need, the graphics driver included.
sleep 3; before=$(memory) fd=$(fds)
if [[ $kind == bar-monitor ]]; then "$bs" stats | grep '^direct: bar@'; fi
for ((i = half; i < times; i++)); do once; done
sleep 3; after=$(memory)
echo "$kind x$times: $before -> $after KB private, $fd -> $(fds) descriptors, $(windows) windows"
if (( after - before > 400 || $(fds) != fd || $(windows) != 1 )); then echo "  FAIL"; exit 1; fi
kill -0 $pid
