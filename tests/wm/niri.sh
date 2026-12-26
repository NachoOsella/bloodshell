#!/usr/bin/env bash
# wm con un niri de verdad, adentro del Sway sin pantalla. Usa Nix para tener niri y un Mesa por software:
#   bench/lib/session.sh 1 bash tests/wm/niri.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export PATH=$PATH:/nix/var/nix/profiles/default/bin
niri=$(nix build --no-link --print-out-paths nixpkgs#niri)/bin/niri
mesa=$(nix build --no-link --print-out-paths nixpkgs#mesa.out)
export XDG_CONFIG_HOME=$XDG_RUNTIME_DIR/config-niri
mkdir "$XDG_CONFIG_HOME"
LIBGL_ALWAYS_SOFTWARE=1 LIBGL_DRIVERS_PATH=$mesa/lib/dri __EGL_VENDOR_LIBRARY_FILENAMES=$mesa/share/glvnd/egl_vendor.d/50_mesa.json \
  "$niri" 2> "$XDG_RUNTIME_DIR/niri.log" & server=$!
for _ in $(seq 100); do NIRI_SOCKET=$(find "$XDG_RUNTIME_DIR" -name 'niri.*.sock'); [[ -n $NIRI_SOCKET ]] && break; sleep 0.1; done
[[ -n $NIRI_SOCKET ]] || { tail "$XDG_RUNTIME_DIR/niri.log"; exit 1; }
# SWAYSOCK sigue puesto, como cuando un compositor corre adentro de otro.
export NIRI_SOCKET XDG_CURRENT_DESKTOP=niri WAYLAND_DISPLAY=wayland-2
act() { "$niri" msg action "$@" > /dev/null; }
open() { foot --app-id "$1" -T "$2" sh -c "${3:-sleep 60}" > /dev/null 2>&1 & }
start "$root/tests/wm" 1
until_is "estado inicial" "niri 1\*v0@winit | :" call all
open uno "Título uno"
until_is "ventana activa y un escritorio más" "niri 1\*v1@winit 20@winit | uno:Título uno" call all
open dos "Título dos" 'sleep 1; printf "\033]2;Otro título\007"; sleep 60'
until_is "el título cambia solo" "* 1\*v2@* | dos:Otro título" call all
call focus 2
until_is "ir por id" "niri 12@winit 2\*v0@winit | :" call all
call go 1
until_is "ir por posición" "* 1\*v2@* | dos:*" call all
act set-workspace-name casa
until_is "con nombre" "niri casa\*v2@* | dos:*" call all
call go 2
call go casa
until_is "ir por nombre" "niri casa\*v2@* | dos:*" call all
act close-window
until_is "cerrar una" "niri casa\*v1@* | uno:*" call all
call show false
sleep 0.2
act focus-workspace 2
call show true
until_is "al volver a mirar está al día" "niri casa1@* 2\*v0@* | :" call all
kill "$server"
finish
