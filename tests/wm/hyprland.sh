#!/usr/bin/env bash
# wm contra el Hyprland de mentira del banco de pruebas: bench/lib/session.sh 1 bash tests/wm/hyprland.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export HYPRLAND_INSTANCE_SIGNATURE=prueba XDG_CURRENT_DESKTOP=Hyprland
python3 "$root/bench/world/hypr.py" & server=$!
until [[ -e $XDG_RUNTIME_DIR/hypr.ready ]]; do sleep 0.05; done
start "$root/tests/wm"
until_is "estado inicial" "hyprland 11@* 2\*v3@* 41@* | *" call all
echo "workspace 4" > "$XDG_RUNTIME_DIR/hypr.ctl"
until_is "sigue los cambios" "* 23@* 4\*v1@* | discord:Discord" call all
echo "raw urgent>>a1" > "$XDG_RUNTIME_DIR/hypr.ctl"
until_is "pide atención" "* 1!1@*" call all
call focus 2
call go 9
until_is "ir por id y por nombre" $'/dispatch workspace 2\n/dispatch workspace 9' cat "$XDG_RUNTIME_DIR/hypr.log"
call show false
sleep 0.2
echo "workspace 1" > "$XDG_RUNTIME_DIR/hypr.ctl"
call show true
until_is "al volver a mirar está al día" "hyprland 1\*v1@*" call all
kill "$server"
finish
