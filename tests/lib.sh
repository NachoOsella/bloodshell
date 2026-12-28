#!/usr/bin/env bash
# Helpers for the integration tests. They run inside bench/lib/session.sh:
#   bench/lib/session.sh 1 bash tests/system/run.sh
set -u
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
bs=$root/build/bloodshell
fails=0
pid=
# BLOODSHELL_ARGS=--gpu or --cpu forces what draws; without it, the graphics card if the session has one.
# shellcheck disable=SC2086  # no argument is not an empty one
start() {
  [[ -x $bs ]] || { echo "build is missing: tools/build.sh"; exit 1; }
  "$bs" run ${BLOODSHELL_ARGS:-} "$1" 2>"$XDG_RUNTIME_DIR/bs.log" & pid=$!
  for _ in $(seq 100); do
    kill -0 "$pid" 2>/dev/null || break
    "$bs" ipc list >/dev/null 2>&1 && break
    sleep 0.05
  done
  sleep "${2:-0.1}"
}
call() { "$bs" ipc call t "$@"; }
# check NAME EXPECTED GOT: the expected value is a bash pattern.
check() {
  # shellcheck disable=SC2053
  if [[ $3 == $2 ]]; then echo "ok    $1"; else echo "FAIL  $1: expected «$2», got «$3»"; fails=$((fails + 1)); fi
}
# until_is NAME EXPECTED COMMAND...: retries for up to 3 s.
until_is() {
  local name=$1 want=$2 got=; shift 2
  for _ in $(seq 30); do
    got=$("$@")
    # shellcheck disable=SC2053
    [[ $got == $want ]] && break
    sleep 0.1
  done
  check "$name" "$want" "$got"
}
finish() {
  [[ -s $XDG_RUNTIME_DIR/bs.log ]] && sed 's/^/log   /' "$XDG_RUNTIME_DIR/bs.log"
  kill "$pid" 2> /dev/null
  exit "$((fails > 0))"
}
# pixel X Y: the color of a point on the first monitor, in pixels.
pixel() { grim -o HEADLESS-1 -t ppm - | python3 -c 'import sys
data = sys.stdin.buffer.read()
head = data.split(b"\n", 3)
at = (int(sys.argv[2]) * int(head[1].split()[0]) + int(sys.argv[1])) * 3
print(head[3][at:at + 3].hex())' "$1" "$2"; }
