#!/usr/bin/env bash
# Teclas muertas con un teclado español: lo que se escribe tiene que llegar compuesto al campo.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
start "$root/tests/keyboard"
coproc KEYS { INPUT_LAYOUT=es LC_ALL=C.UTF-8 "$root/build/bench/input"; }
key() { for k in "$@"; do echo "key $k" >&"${KEYS[1]}"; read -r _ <&"${KEYS[0]}"; done; }
# El compositor manda el mapa con la primera tecla.
key space BackSpace; until_is "listo" "" call text
key dead_acute a; until_is "´ y a" "á" call text
key dead_diaeresis u; until_is "¨ y u" "áü" call text
key ntilde; until_is "la ñ tiene su tecla" "áüñ" call text
key dead_acute dead_acute; until_is "dos veces, el acento solo" "áüñ´" call text
key dead_acute q; until_is "un par que no existe no escribe nada" "áüñ´" call text
key dead_acute BackSpace; key BackSpace; until_is "borrar" "áüñ" call text
key dead_acute E; until_is "mayúscula" "áüñÉ" call text
finish
