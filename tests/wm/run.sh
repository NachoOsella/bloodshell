#!/usr/bin/env bash
# wm: en el Sway de la sesión. Con otro: SWAY_BIN=/ruta/a/sway bench/lib/session.sh 1 bash tests/wm/run.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
unset XDG_CURRENT_DESKTOP
open() { foot --app-id "$1" -T "$2" sh -c "${3:-sleep 60}" > /dev/null 2>&1 & }
swaymsg -q create_output
swaymsg -q 'workspace 1; move workspace to output HEADLESS-1; focus output HEADLESS-1'
start "$root/tests/wm"
until_is "estado inicial" "sway 1\*v0@HEADLESS-1 2v0@HEADLESS-2 | :" call all
check "monitores" "HEADLESS-1=1* HEADLESS-2=2" "$(call monitors)"
open uno "Título uno"
until_is "ventana activa" "* 1\*v1@* | uno:Título uno" call all
open dos "Título dos" 'sleep 1; printf "\033]2;Otro título\007"; sleep 60'
until_is "dos ventanas" "* 1\*v2@* | dos:Título dos" call all
until_is "el título cambia solo" "* | dos:Otro título" call all
call go 'raro "3"'
until_is "crear uno por su nombre" '* 12@* raro "3"\*v0@* | :' call all
call go 1
until_is "volver" "sway 1\*v2@HEADLESS-1 2v0@HEADLESS-2 | dos:*" call all
call focus 2
until_is "ir por id a otro monitor" "HEADLESS-1=1 HEADLESS-2=2*" call monitors
swaymsg -q '[app_id="uno"] urgent enable'
until_is "pide atención" "* 1v!2@*" call all
call show false
sleep 0.2
fds=$(find "/proc/$pid/fd" -lname 'socket:*' | wc -l)
swaymsg -q workspace 7
call show true
until_is "al volver a mirar está al día" "* 7\*v0@*" call all
check "apagado no deja la conexión abierta" "$((fds + 1))" "$(find "/proc/$pid/fd" -lname 'socket:*' | wc -l)"
for i in $(seq 60); do swaymsg -q workspace "$((i % 9 + 1))"; done
until_is "una ráfaga de cambios" "* 7\*v0@*" call all
finish
