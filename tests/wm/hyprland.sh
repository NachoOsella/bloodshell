#!/usr/bin/env bash
# wm against the fake Hyprland of the test bench, with its config in Lua, or the classic one with HYPR_CLASSIC=1:
#   bench/lib/session.sh 1 bash tests/wm/hyprland.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export HYPRLAND_INSTANCE_SIGNATURE=fake XDG_CURRENT_DESKTOP=Hyprland
python3 "$root/bench/world/hypr.py" & server=$!
until [[ -e $XDG_RUNTIME_DIR/hypr.ready ]]; do sleep 0.05; done
start "$root/tests/wm"
until_is "initial state" "hyprland 11@* 2\*v3@* 41@* | *" call all
echo "workspace 4" > "$XDG_RUNTIME_DIR/hypr.ctl"
until_is "follows the changes" "* 23@* 4\*v1@* | discord:Discord" call all
echo "raw urgent>>a1" > "$XDG_RUNTIME_DIR/hypr.ctl"
until_is "asks for attention" "* 1!1@*" call all
call focus 2
call go 9
if [[ ${HYPR_CLASSIC:-} ]]; then went=$'/dispatch workspace 2\n/dispatch workspace 9'
else went=$'/dispatch hl.dsp.focus({workspace = 2})\n/dispatch hl.dsp.focus({workspace = 9})'; fi
until_is "go by id and by name" "$went" cat "$XDG_RUNTIME_DIR/hypr.log"
call command togglefloating
until_is "a command" $'*\n/dispatch togglefloating' cat "$XDG_RUNTIME_DIR/hypr.log"
check "nobody asked for the windows" "" "$(call windows)"
call look true
until_is "all the windows" "foot@1:760 zen@2:900 foot@2:620 org.gnome.Nautilus@2:700f discord@4:1500\*" call windows
echo "workspace 2" > "$XDG_RUNTIME_DIR/hypr.ctl"
until_is "and the one with focus" "foot@1:760 zen@2:900\* *" call windows
call look false
call show false
sleep 0.2
echo "workspace 1" > "$XDG_RUNTIME_DIR/hypr.ctl"
call show true
until_is "when looking again it is up to date" "hyprland 1\*v1@*" call all
kill "$server"
finish
