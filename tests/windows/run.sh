#!/usr/bin/env bash
# windows: con terminales de verdad en Sway.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
open() { foot --app-id "$1" -T "$2" sh -c 'sleep 60' > /dev/null 2>&1 & }
open uno "Título uno"
sleep 0.7
start "$root/tests/windows"
until_is "ve la que ya estaba" "uno:Título uno\*@HEADLESS-1" call names
open dos "Título dos"
until_is "ve la nueva, con el foco" "uno:Título uno@HEADLESS-1 dos:Título dos\*@HEADLESS-1" call names
call focus uno
until_is "da el foco" "uno:Título uno\*@HEADLESS-1 dos:Título dos@HEADLESS-1" call names
check "según Sway también" "uno" "$(swaymsg -t get_tree | python3 -c 'import json, sys
def walk(n):
    if n.get("focused"): print(n.get("app_id"))
    for c in n["nodes"] + n["floating_nodes"]: walk(c)
walk(json.load(sys.stdin))')"
call show false
sleep 0.2
open tres "Título tres"
sleep 0.7
call show true
until_is "al volver a mirar está todo" "*tres:Título tres\*@*" call names
check "sin repetir" "3" "$(call names | grep -o HEADLESS | wc -l)"
call close dos
until_is "cierra una" "2" eval "call names | grep -o HEADLESS | wc -l"
check "la que se pidió" "" "$(call names | grep -o dos)"
for _ in $(seq 20); do call show false; call show true; done
until_is "prender y apagar seguido" "2" eval "call names | grep -o HEADLESS | wc -l"
call close uno
call close tres
until_is "vacía" "" call names
finish
