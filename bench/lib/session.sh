#!/usr/bin/env bash
# Levanta un compositor sin pantalla, aislado de la sesión real, y corre un comando adentro.
# Uso: session.sh ESCALA COMANDO [ARGS...]
#   BENCH_MODE=1920x1200           la resolución
#   BENCH_GPU=1                    dibuja con la placa de video en vez de por software
#   BENCH_COMPOSITOR=hyprland      Hyprland anidado en una ventana de la sesión, en vez de Sway. No se
#                                  pudo probar todavía: si el monitor no queda como se pidió, corta.
set -euo pipefail
scale=$1; shift
mode=${BENCH_MODE:-1920x1200}
dir=$(mktemp -d "${TMPDIR:-/tmp}/bloodshell-sway.XXXXXX")
chmod 700 "$dir"
host=${XDG_RUNTIME_DIR:-/nada}/${WAYLAND_DISPLAY:-nada}
export XDG_RUNTIME_DIR=$dir
unset WAYLAND_DISPLAY DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
cleanup() { kill "$comp" 2>/dev/null || true; wait "$comp" 2>/dev/null || true; rm -rf "$dir"; }
if [[ ${BENCH_COMPOSITOR:-sway} == hyprland ]]; then
  cat > "$dir/hyprland.lua" <<CFG
hl.monitor({ output = "BENCH", mode = "${mode}@60", position = "0x0", scale = ${scale} })
hl.monitor({ output = "", disabled = true })
hl.config({
  animations = { enabled = false },
  ecosystem = { no_update_news = true, no_donation_nag = true },
  misc = { background_color = "rgb(504945)", disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0 },
})
CFG
  WAYLAND_DISPLAY=$host HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_TARGET=1 Hyprland -c "$dir/hyprland.lua" > "$dir/log" 2>&1 &
  comp=$!; trap cleanup EXIT
  ready() { sock=$(find "$dir" -maxdepth 1 -name 'wayland-?' -print -quit); ipc=$(find "$dir/hypr" -name .socket.sock -print -quit 2>/dev/null); [[ -n $sock && -n $ipc ]]; }
else
  cat > "$dir/config" <<CFG
xwayland disable
output HEADLESS-1 resolution ${mode}@60Hz scale ${scale} bg #504945 solid_color
default_border none
CFG
  renderer=pixman; [[ -z ${BENCH_GPU:-} ]] || renderer=gles2
  WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=$renderer "${SWAY_BIN:-sway}" -c "$dir/config" > "$dir/log" 2>&1 &
  comp=$!; trap cleanup EXIT
  ready() { sock=$(find "$dir" -maxdepth 1 -name 'wayland-?' -print -quit); ipc=$(find "$dir" -maxdepth 1 -name 'sway-ipc.*' -print -quit); [[ -n $sock && -n $ipc ]]; }
fi
for _ in $(seq 200); do ready && break; sleep 0.05; done
ready || { cat "$dir/log" >&2; exit 1; }
export BENCH_SCALE=$scale WAYLAND_DISPLAY=${sock##*/} BENCH_COMP_PID=$comp
if [[ ${BENCH_COMPOSITOR:-sway} == hyprland ]]; then
  sig=$(basename "$(dirname "$ipc")"); export BENCH_HYPR=$sig
  hyprctl -i "$sig" output create headless BENCH > /dev/null; sleep 0.5
  got=$(hyprctl -i "$sig" -j monitors | python3 -c 'import json,sys; print(*(f"{m["name"]} {m["width"]}x{m["height"]} {m["scale"]:g}" for m in json.load(sys.stdin)))')
  [[ $got == "BENCH $mode $scale" ]] || { echo "Hyprland quedó con «$got» y no con «BENCH $mode $scale»" >&2; exit 1; }
else
  export SWAYSOCK=$ipc
fi
set +e
dbus-run-session -- "$@"
