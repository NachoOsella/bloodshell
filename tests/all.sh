#!/usr/bin/env bash
# All the integration tests, four at a time. With the dotfiles, the full config runs too.
#   tests/all.sh [DOTFILES]
set -uo pipefail
cd "$(dirname "$0")/.." || exit
LOGS=$(mktemp -d); export LOGS; trap 'rm -rf "$LOGS"' EXIT
# shellcheck disable=SC2317  # xargs calls it
one() {
  case $1 in
    store) tests/plugins/store.sh ;;
    dbus | lock) tests/"$1"/run.sh ;;
    open-close) tests/open-close.sh "${ROUNDS:-200}" ;;
    preview-turned) bench/lib/session.sh 1 bash tests/preview/turned.sh ;;
    preview-hyprland) FAKE=1 bench/lib/session.sh 1 bash tests/preview/run.sh ;;
    session-alpha) NO_FADE=1 bench/lib/session.sh 1 bash tests/session/run.sh ;;
    wm-hyprland) bench/lib/session.sh 1 bash tests/wm/hyprland.sh ;;
    wm-hyprland-classic) HYPR_CLASSIC=1 bench/lib/session.sh 1 bash tests/wm/hyprland.sh ;;
    *) bench/lib/session.sh 1 bash tests/"$1"/run.sh ;;
  esac > "$LOGS/$1" 2>&1
  local rc=$?
  if [[ $rc == 0 ]]; then echo "ok   $1"; else echo "FAIL $1"; tail -n 25 "$LOGS/$1"; grep "FAIL" "$LOGS/$1"; fi
  return "$rc"
}
export -f one
rc=0
printf '%s\n' open-close dbus open plugins store kit lock system audio apps activation animated crash clipboard windows wm wm-hyprland wm-hyprland-classic popups placement app-window session session-alpha lua greeter gpu shot preview preview-hyprland preview-turned brightness keyboard | xargs -P4 -I{} bash -c 'one {}' || rc=1
if [[ $# -gt 0 ]]; then tests/config/run.sh "$1" || rc=1; fi
exit $rc
