#!/usr/bin/env bash
# Ayudas de las pruebas integrales. Se corren adentro de bench/lib/session.sh:
#   bench/lib/session.sh 1 bash tests/system/run.sh
set -u
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
bs=$root/build/bloodshell
fails=0
pid=
start() { [[ -x $bs ]] || { echo "falta compilar: tools/build.sh"; exit 1; }; "$bs" run "$1" 2>"$XDG_RUNTIME_DIR/bs.log" & pid=$!; sleep "${2:-0.5}"; }
call() { "$bs" ipc call t "$@"; }
# check NOMBRE ESPERADO OBTENIDO: el esperado es un patrón de bash.
check() {
  # shellcheck disable=SC2053
  if [[ $3 == $2 ]]; then echo "bien  $1"; else echo "MAL   $1: esperaba «$2», dio «$3»"; fails=$((fails + 1)); fi
}
# until_is NOMBRE ESPERADO ÓRDEN...: reintenta hasta 3 s.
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
  kill "$pid"
  exit "$((fails > 0))"
}
