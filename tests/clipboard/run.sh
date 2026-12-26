#!/usr/bin/env bash
# clipboard: contra wl-copy y wl-paste, en las dos direcciones, con textos que no entran de una vez.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
paste() { timeout 3 wl-paste -n; }
open_fds() { find "/proc/$pid/fd" -type l | wc -l; }
printf 'de antes' | wl-copy
start "$root/tests/clipboard"
until_is "lee lo que ya estaba" "de antes" call get
printf 'ñandú\ny otra línea' | wl-copy
until_is "se entera de un cambio" $'ñandú\ny otra línea' call get
printf 'no es texto' | wl-copy -t image/png
until_is "una imagen no es texto" "" call get
call copy "desde Lua"
until_is "copia aunque se cierre el menú" "desde Lua" paste
until_is "y lo ve como propio" "desde Lua" call get
call copy "otra vez"
until_is "copia dos veces seguidas" "otra vez" paste
call copy_big 900000
until_is "copia algo grande" "900000" eval "paste | wc -c"
until_is "lee algo grande" "900000" call length
(paste | head -c 10 > /dev/null) 2> /dev/null
check "un lector que se va no molesta" "900000" "$(paste | wc -c)"
printf 'ajeno' | wl-copy
until_is "deja de servir lo propio cuando otro copia" "ajeno" call get
call show false
sleep 0.2
fds=$(open_fds)
printf 'sin mirar' | wl-copy
call ask
until_is "una lectura suelta" "sin mirar" call asked
printf 'otro' | wl-copy
call ask
until_is "y otra" "otro" call asked
check "no deja descriptores abiertos" "$fds" "$(open_fds)"
wl-copy --clear
call show true
until_is "vacío" "" call get
finish
