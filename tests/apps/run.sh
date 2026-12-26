#!/usr/bin/env bash
# apps: con carpetas de datos propias. Lista, idioma, instalar, lanzar e íconos con herencia.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
r=$XDG_RUNTIME_DIR
export HOME=$r/home XDG_DATA_HOME=$r/home/data XDG_DATA_DIRS=$r/sistema XDG_CONFIG_HOME=$r/home/config
{ export LANG=es_AR.UTF-8; } 2> /dev/null
export XDG_CURRENT_DESKTOP=Hyprland TERMINAL=$r/terminal
unset LC_ALL LC_MESSAGES
: > "$r/salida"
: > "$r/terminal.txt"
sys=$XDG_DATA_DIRS/applications
mkdir -p "$sys/kde" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME/gtk-3.0" "$r/una carpeta"
desktop() { printf '[Desktop Entry]\nType=Application\n%b' "$2" > "$1.desktop"; }
desktop "$sys/org.prueba.Eco" "Name=Echo\nName[es]=Ñandú\nIcon=propio\nStartupWMClass=VentanaEco\nPath=$r/una carpeta\nExec=\"$r/un programa\" --nombre=%c %U \"50%%\"\n"
desktop "$sys/kde/texto" "Name=Consola\nTerminal=true\nExec=top -d 3\n"
desktop "$sys/oculto" "Name=Oculto\nNoDisplay=true\nExec=true\n"
desktop "$sys/ajeno" "Name=Ajeno\nOnlyShowIn=GNOME;\nExec=true\n"
desktop "$sys/ausente" "Name=Ausente\nTryExec=no-existe-tal-cosa\nExec=true\n"
desktop "$sys/roto" "Name=Roto\nExec=/no/existe\n"
printf '#!/bin/sh\necho "$@" > %s/terminal.txt\n' "$r" > "$TERMINAL"; chmod +x "$TERMINAL"

printf '#!/bin/sh\npwd > %s/salida\necho "$#" "$@" >> %s/salida\n' "$r" "$r" > "$r/un programa"; chmod +x "$r/un programa"

icons=$XDG_DATA_DIRS/icons
mkdir -p "$icons"/{hijo/{16,64}/apps,padre/scalable/apps,hicolor/48x48/apps} "$XDG_DATA_DIRS/pixmaps"
printf '[Settings]\ngtk-icon-theme-name = hijo\n' > "$XDG_CONFIG_HOME/gtk-3.0/settings.ini"
printf '[Icon Theme]\nInherits=padre\nDirectories=16/apps,64/apps\n[16/apps]\nSize=16\n[64/apps]\nSize=64\n' > "$icons/hijo/index.theme"
printf '[Icon Theme]\nDirectories=scalable/apps\n[scalable/apps]\nSize=16\nMinSize=8\nMaxSize=512\nType=Scalable\n' > "$icons/padre/index.theme"
printf '[Icon Theme]\nDirectories=48x48/apps\n[48x48/apps]\nSize=48\nType=Threshold\n' > "$icons/hicolor/index.theme"
svg='<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="red"/></svg>'
for f in hijo/16/apps/propio hijo/64/apps/propio padre/scalable/apps/propio padre/scalable/apps/heredado hicolor/48x48/apps/comun; do echo "$svg" > "$icons/$f.svg"; done
echo "$svg" > "$XDG_DATA_DIRS/pixmaps/viejo.svg"

start "$root/tests/apps"
check "lista en su idioma y sin los ocultos" "Consola,Roto,Ñandú" "$(call names)"
check "ícono del tema, en el tamaño más útil" "$icons/hijo/64/apps/propio.svg" "$(call icon propio)"
check "ícono heredado" "$icons/padre/scalable/apps/heredado.svg" "$(call icon heredado)"
check "ícono de hicolor, con extensión" "$icons/hicolor/48x48/apps/comun.svg" "$(call icon comun.png)"
check "ícono suelto en pixmaps" "$XDG_DATA_DIRS/pixmaps/viejo.svg" "$(call icon viejo)"
check "ícono por ruta" "$icons/hijo/16/apps/propio.svg" "$(call icon "file://$icons/hijo/16/apps/propio.svg")"
check "ícono que no está" "no está" "$(call icon nada)"
for k in org.prueba.Eco ventanaeco Ñandú eco org.prueba.eco.desktop; do check "find $k" "org.prueba.Eco" "$(call find "$k")"; done
check "find por la orden" "kde-texto" "$(call find top)"
check "find que no está" "no está" "$(call find nada)"
call launch org.prueba.Eco
until_is "lanza en su carpeta y con sus argumentos" "$r/una carpeta"$'\n'"2 --nombre=Ñandú 50%" cat "$r/salida"
call launch kde-texto
until_is "lanza en una terminal" "-e top -d 3" cat "$r/terminal.txt"
call launch roto
until_is "avisa si no pudo" "roto" call failed
sleep 0.2
check "no deja procesos terminados sin despedir" "" "$(pgrep -P "$pid" -r Z)"

mkdir -p "$XDG_DATA_HOME/applications"
desktop "$XDG_DATA_HOME/applications/roto" "Name=Roto\nHidden=true\n"
desktop "$XDG_DATA_HOME/applications/nuevo" "Name=Alfa\nExec=true\nIcon=nada\n"
echo "$svg" > "$icons/hicolor/48x48/apps/nada.svg"
until_is "se entera de lo instalado y lo tapado" "Alfa,Consola,Ñandú" call names
check "y de sus íconos" "$icons/hicolor/48x48/apps/nada.svg" "$(call icon nada)"
rm "$XDG_DATA_HOME/applications/nuevo.desktop"
until_is "y de lo borrado" "Consola,Ñandú" call names
call bench falta
finish
