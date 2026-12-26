#!/usr/bin/env bash
# windows and wm in a labwc without screen, which can maximize, minimize, and speaks ext-workspace-v1.
# It uses Nix to get it:
#   bench/lib/session.sh 1 bash tests/windows/labwc.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export PATH=$PATH:/nix/var/nix/profiles/default/bin XDG_CONFIG_HOME=$XDG_RUNTIME_DIR/config-labwc
unset XDG_CURRENT_DESKTOP SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET
labwc=${LABWC_BIN:-$(nix build --no-link --print-out-paths nixpkgs#labwc)/bin/labwc}
mkdir -p "$XDG_CONFIG_HOME/labwc"
echo '<labwc_config><desktops><names><name>web</name><name>code</name><name>chat</name></names></desktops></labwc_config>' > "$XDG_CONFIG_HOME/labwc/rc.xml"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 "$labwc" 2> "$XDG_RUNTIME_DIR/labwc.log" & server=$!
for _ in $(seq 100); do [[ -S $XDG_RUNTIME_DIR/wayland-0 ]] && break; sleep 0.05; done
export WAYLAND_DISPLAY=wayland-0
open() { foot --app-id "$1" -T "$2" sh -c 'sleep 60' > /dev/null 2>&1 & }
start "$root/tests/windows"
open one "Title one"
until_is "sees the window" "one:Title one\*@HEADLESS-1" call names
call maximize one true
until_is "maximizes" "true false false nil" call states one
call maximize one false
until_is "and restores" "false false false nil" call states one
call minimize one true
until_is "minimizes" "false true false nil" call states one
call focus one
until_is "focusing brings it back" "false false false nil" call states one
kill "$pid"; wait "$pid"

start "$root/tests/wm"
until_is "the generic workspaces" "wayland web\*v0@HEADLESS-1 code0@HEADLESS-1 chat0@HEADLESS-1 | one:Title one" call all
call focus chat
until_is "goes to one by its id" "wayland web0@* code0@* chat\*v0@* | *" call all
call go web
until_is "and by its name" "wayland web\*v0@* code0@* chat0@* | *" call all
call show false
sleep 0.2
call go code  # nobody is looking: it has to find out first which ones there are
sleep 0.3
call show true
until_is "even without having read them" "wayland web0@* code\*v0@* chat0@* | *" call all
kill "$pid"; wait "$pid"
kill "$server"
exit "$((fails > 0))"
