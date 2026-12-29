#!/usr/bin/env bash
# All the integration tests, four at a time. With the dotfiles, the full config runs too.
#   tests/all.sh [DOTFILES]
set -uo pipefail
cd "$(dirname "$0")/.." || exit
LOGS=$(mktemp -d); export LOGS; trap 'rm -rf "$LOGS"' EXIT
# shellcheck disable=SC2317  # xargs calls it
one() {
  local t0=$SECONDS limit=${TEST_TIMEOUT:-120}
  case $1 in
    dbus | lock) timeout -k 5 "$limit" tests/"$1"/run.sh ;;
    open-close) timeout -k 5 "$limit" tests/open-close.sh "${ROUNDS:-200}" ;;
    preview-turned) timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/preview/turned.sh ;;
    preview-hyprland) FAKE=1 timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/preview/run.sh ;;
    session-alpha) NO_FADE=1 timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/session/run.sh ;;
    wm-hyprland) timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/wm/hyprland.sh ;;
    wm-hyprland-classic) HYPR_CLASSIC=1 timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/wm/hyprland.sh ;;
    *) timeout -k 5 "$limit" bench/lib/session.sh 1 bash tests/"$1"/run.sh ;;
  esac > "$LOGS/$1" 2>&1
  local rc=$? dt=$((SECONDS - t0))
  if [[ $rc == 0 ]]; then echo "ok   $1 (${dt}s)"; else
    echo "FAIL $1 (${dt}s, rc=$rc)"
    tail -n 25 "$LOGS/$1"
    grep "FAIL" "$LOGS/$1"
  fi
  return "$rc"
}
export -f one
rc=0
# Slowest tests first so they overlap across workers instead of straggling at the end.
printf '%s\n' open-close crash lock audio gpu dbus shot preview preview-hyprland preview-turned open kit system apps activation animated clipboard windows wm wm-hyprland wm-hyprland-classic popups placement app-window session session-alpha lua greeter brightness keyboard touch hardware layouts motion | xargs -P"${JOBS:-4}" -I{} bash -c 'one {}' || rc=1
if [[ $# -gt 0 ]]; then tests/config/run.sh "$1" || rc=1; fi
exit $rc
