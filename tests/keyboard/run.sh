#!/usr/bin/env bash
# Dead keys with a Spanish keyboard layout: what is typed has to arrive composed in the field.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
start "$root/tests/keyboard"
coproc KEYS { INPUT_LAYOUT=es LC_ALL=C.UTF-8 "$root/build/bench/input"; }
key() { for k in "$@"; do echo "key $k" >&"${KEYS[1]}"; read -r _ <&"${KEYS[0]}"; done; }
# The compositor sends the keymap with the first key.
key space BackSpace; until_is "ready" "" call text
key dead_acute a; until_is "´ and a" "á" call text
key dead_diaeresis u; until_is "¨ and u" "áü" call text
key ntilde; until_is "the ñ has its own key" "áüñ" call text
key dead_acute dead_acute; until_is "twice, the accent alone" "áüñ´" call text
key dead_acute q; until_is "a pair that does not exist types nothing" "áüñ´" call text
key dead_acute BackSpace; key BackSpace; until_is "delete" "áüñ" call text
key dead_acute E; until_is "uppercase" "áüñÉ" call text
finish
