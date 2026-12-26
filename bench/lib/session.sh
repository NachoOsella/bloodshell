#!/usr/bin/env bash
# Levanta un Sway sin pantalla, aislado de la sesión real, y corre un comando adentro.
# Uso: session.sh ESCALA COMANDO [ARGS...]   (BENCH_MODE cambia la resolución)
set -euo pipefail
scale=$1; shift
mode=${BENCH_MODE:-1920x1200}
dir=$(mktemp -d "${TMPDIR:-/tmp}/bloodshell-sway.XXXXXX")
chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir
unset WAYLAND_DISPLAY DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
cat > "$dir/config" <<CFG
xwayland disable
output HEADLESS-1 resolution ${mode}@60Hz scale ${scale} bg #504945 solid_color
default_border none
CFG
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
  "${SWAY_BIN:-sway}" -c "$dir/config" > "$dir/sway.log" 2>&1 &
sway_pid=$!
cleanup() { kill "$sway_pid" 2>/dev/null || true; wait "$sway_pid" 2>/dev/null || true; rm -rf "$dir"; }
trap cleanup EXIT
for _ in $(seq 100); do
  sock=$(find "$dir" -maxdepth 1 -name 'wayland-?' -print -quit)
  ipc=$(find "$dir" -maxdepth 1 -name 'sway-ipc.*' -print -quit)
  [[ -n $sock && -n $ipc ]] && break
  sleep 0.05
done
[[ -n ${sock:-} ]] || { cat "$dir/sway.log" >&2; exit 1; }
export WAYLAND_DISPLAY=${sock##*/} SWAYSOCK=$ipc BENCH_SWAY_PID=$sway_pid
set +e
dbus-run-session -- "$@"
