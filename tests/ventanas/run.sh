#!/usr/bin/env bash
# Un menú que cambia de tamaño mientras está abierto. Sway 1.9 no sabe mover un popup y el 1.12 sí:
# para probar los dos, SWAY_BIN=/ruta/a/sway bench/lib/session.sh 1 bash tests/ventanas/run.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
start "$root/tests/ventanas"
# Alto pedido, y dónde y con qué tamaño quedó dibujado el agregado.
menu() { "$bs" inspect | awk '/^menu@/ { m = 1; print $2 } /^[^ ]/ && !/^menu@/ { m = 0 } m && /key=extra/ { print $3 }' | tr '\n' ' '; }
call popup
until_is "se abre" "320x[1-9]* " menu
before=$(menu | sed 's/.*x//; s/ //')
call extra 100
until_is "crece abierto" "320x$((before + 108)) 300x100 " menu
call extra 40
until_is "se achica" "320x$((before + 48)) 300x40 " menu
call popup
sleep 0.5
call extra 0
call popup
call extra 70
until_is "crece mientras se abre" "320x$((before + 78)) 300x70 " menu

# Con el puntero virtual, si está compilado (bench/lib/build.sh): el clic afuera cierra y el de adentro no.
if [[ -x $root/build/bench/input ]]; then
  coproc IN { "$root/build/bench/input"; }
  input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
  click() { input move "$1" "$2"; sleep 0.1; input click left; sleep 0.5; }
  input size 1920 1200
  click 1750 60
  check "un clic adentro no lo cierra" "320x*" "$(menu)"
  click 1900 15
  check "la barra sigue atendiendo" "" "$(menu)"
  click 1900 15
  check "y lo vuelve a abrir" "320x*" "$(menu)"
  click 600 700
  check "un clic afuera lo cierra" "" "$(menu)"
fi
finish
