#!/usr/bin/env bash
# system: cada parte arranca al leerla, mide de verdad y se apaga al dejar de leerla.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
cp "$(command -v bash)" "$XDG_RUNTIME_DIR/sh-busy"
"$XDG_RUNTIME_DIR/sh-busy" -c 'while :; do :; done' & busy=$!
start "$root/tests/system" 3.5
check "memoria" "$(awk '/MemTotal/{print $2}' /proc/meminfo)" "$(call get memory)"
check "núcleo" "$(uname -r)" "$(call get kernel)"
check "cpu con historia" "[2-9] $(nproc) *" "$(call get cpu)"
check "solo lo que se lee" "servicios: system.cpu system.memory system.uptime system.kernel" "$("$bs" stats | grep servicios)"
check "procesos apagados" "0 ? 0" "$(call get processes)"
call detail 1
sleep 2
read -r count share _ <<< "$(call get processes)"
one=$((100 / $(nproc)))
check "procesos: uno ocupa un núcleo entero ($count, $share %)" "1" "$((count > 5 && share > one * 7 / 10 && share <= one * 12 / 10))"
"$bs" stats | grep servicios
call top
until_is "memoria por programa" "*:*" call get top
call detail 0
sleep 0.2
check "se apagan solos" "*cpu*" "$("$bs" stats | grep servicios)"
[[ $("$bs" stats | grep servicios) != *processes* ]] || check "procesos siguen prendidos" "no" "sí"
kill "$busy"
finish
