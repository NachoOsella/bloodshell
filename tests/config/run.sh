#!/usr/bin/env bash
# Uses the full dotfiles config on a fake desktop, and fails if something does not respond.
#   tests/config/run.sh DOTFILES [SHOTS]
# Needs what bench/parity.sh needs, plus cliphist, qalc, jq, ImageMagick and pw-record.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd) root=$(cd "$(dirname "$0")/../.." && pwd)
dots=$(realpath "$1") shots=${2:-}
[[ -z $shots ]] || { mkdir -p "$shots"; shots=$(realpath "$shots"); }
logs=$(mktemp -d); trap 'rm -rf "$logs"' EXIT
pids=()
for name in bar menus states screenshot rest; do
  SC=1.25 DOTS=$dots timeout 100 "$root/bench/lib/session.sh" 1.25 "$root/bench/world/run.sh" \
    python3 "$here/driver.py" "$dots/bloodshell/.config/bloodshell" "$name" ${shots:+"$shots"} > "$logs/$name" 2>&1 & pids+=($!)
done
rc=0
for p in "${pids[@]}"; do wait "$p" || rc=1; done
for f in "$logs"/*; do echo "== ${f##*/}"; if [[ $rc == 0 ]]; then grep -c '^ok' "$f"; else grep "^FAIL\|^failures" "$f" || true; fi; done
exit $rc
