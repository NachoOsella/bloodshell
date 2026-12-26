#!/usr/bin/env bash
# Todas las pruebas integrales, de a 4. Con los dotfiles, también la config completa.
#   tests/todas.sh [DOTFILES]
set -uo pipefail
cd "$(dirname "$0")/.." || exit
LOGS=$(mktemp -d); export LOGS; trap 'rm -rf "$LOGS"' EXIT
# shellcheck disable=SC2317  # la llama xargs
one() {
  case $1 in
    dbus | lock) tests/"$1"/run.sh ;;
    abrir-y-cerrar) tests/ventanas.sh "${VECES:-200}" ;;
    *) bench/lib/session.sh 1 bash tests/"$1"/run.sh ;;
  esac > "$LOGS/$1" 2>&1
  local rc=$?
  if [[ $rc == 0 ]]; then echo "bien $1"; else echo "MAL  $1"; tail -n 25 "$LOGS/$1"; fi
  return "$rc"
}
export -f one
rc=0
printf '%s\n' abrir-y-cerrar dbus lock system audio apps clipboard windows wm ventanas brightness teclado | xargs -P4 -I{} bash -c 'one {}' || rc=1
if [[ $# -gt 0 ]]; then tests/config/run.sh "$1" || rc=1; fi
exit $rc
