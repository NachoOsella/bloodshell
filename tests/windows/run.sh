#!/usr/bin/env bash
# windows: with real terminals in Sway.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
open() { foot --app-id "$1" -T "$2" sh -c 'sleep 60' > /dev/null 2>&1 & }
open one "Title one"
sleep 0.7
start "$root/tests/windows"
until_is "sees the one that was already there" "one:Title one\*@HEADLESS-1" call names
open two "Title two"
until_is "sees the new one, with focus" "one:Title one@HEADLESS-1 two:Title two\*@HEADLESS-1" call names
call focus one
until_is "gives focus" "one:Title one\*@HEADLESS-1 two:Title two@HEADLESS-1" call names
check "Sway agrees too" "one" "$(swaymsg -t get_tree | python3 -c 'import json, sys
def walk(n):
    if n.get("focused"): print(n.get("app_id"))
    for c in n["nodes"] + n["floating_nodes"]: walk(c)
walk(json.load(sys.stdin))')"
call fullscreen one true
until_is "full screen" "false false true nil" call states one
call fullscreen one false
until_is "and back" "false false false nil" call states one
call show false
sleep 0.2
open three "Title three"
sleep 0.7
call show true
until_is "when looking again, everything is there" "*three:Title three\*@*" call names
check "without repeating" "3" "$(call names | grep -o HEADLESS | wc -l)"
call close two
until_is "closes one" "2" eval "call names | grep -o HEADLESS | wc -l"
check "the one that was asked for" "" "$(call names | grep -o two)"
for _ in $(seq 20); do call show false; call show true; done
until_is "turn on and off in a row" "2" eval "call names | grep -o HEADLESS | wc -l"
call close one
call close three
until_is "empty" "" call names
finish
