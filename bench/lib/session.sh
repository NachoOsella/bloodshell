#!/usr/bin/env bash
# Starts a compositor without a screen, isolated from the real session, and runs a command inside it.
# Usage: session.sh SCALE COMMAND [ARGS...]
#   BENCH_MODE=1920x1200           the resolution
#   BENCH_OUTPUTS=2                a second monitor, of 1920x1080 at scale 1, to the right
#   BENCH_GPU=1                    draws with the graphics card instead of in software
#   BENCH_COMPOSITOR=hyprland      Hyprland instead of Sway. It always draws with the graphics card. It cannot start
#                                  without a window, although here that output is off and nothing is drawn in it.
#   BENCH_HOST=SOCKET              the Wayland where that window opens, instead of the open session
set -euo pipefail
scale=$1; shift
mode=${BENCH_MODE:-1920x1200}
dir=$(mktemp -d "${TMPDIR:-/tmp}/bs.XXXXXX")  # short: with the long name of Hyprland, its sockets do not fit in 108 letters
chmod 700 "$dir"
host=${BENCH_HOST:-${XDG_RUNTIME_DIR:-/none}/${WAYLAND_DISPLAY:-none}}
export XDG_RUNTIME_DIR=$dir
unset WAYLAND_DISPLAY DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
cleanup() {
  kill "$comp" 2>/dev/null || true
  for _ in $(seq 30); do
    kill -0 "$comp" 2>/dev/null || break
    sleep 0.05
  done
  if kill -0 "$comp" 2>/dev/null; then
    pkill -KILL -P "$comp" 2>/dev/null || true
    kill -KILL "$comp" 2>/dev/null || true
  fi
  wait "$comp" 2>/dev/null || true
  rm -rf "$dir"
}
if [[ ${BENCH_COMPOSITOR:-sway} == hyprland ]]; then
  cat > "$dir/hyprland.lua" <<CFG
hl.monitor({ output = "BENCH", mode = "${mode}@60", position = "0x0", scale = ${scale} })
hl.monitor({ output = "BENCH2", mode = "1920x1080@60", position = "auto", scale = 1 })
hl.monitor({ output = "", disabled = true })
hl.config({
  animations = { enabled = false },
  xwayland = { enabled = false },
  ecosystem = { no_update_news = true, no_donation_nag = true },
  misc = { background_color = "rgb(504945)", disable_hyprland_logo = true, disable_splash_rendering = true, disable_watchdog_warning = true, force_default_wallpaper = 0 },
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
  if [[ ${BENCH_OUTPUTS:-1} == 2 ]]; then echo "output HEADLESS-2 resolution 1920x1080@60Hz position 3000 0 scale 1 bg #504945 solid_color" >> "$dir/config"; fi
  renderer=pixman; [[ -z ${BENCH_GPU:-} ]] || renderer=gles2
  WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=${BENCH_OUTPUTS:-1} WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=$renderer "${SWAY_BIN:-sway}" -c "$dir/config" > "$dir/log" 2>&1 &
  comp=$!; trap cleanup EXIT
  ready() { sock=$(find "$dir" -maxdepth 1 -name 'wayland-?' -print -quit); ipc=$(find "$dir" -maxdepth 1 -name 'sway-ipc.*' -print -quit); [[ -n $sock && -n $ipc ]]; }
fi
for _ in $(seq 200); do ready && break; sleep 0.05; done
ready || { cat "$dir/log" >&2; exit 1; }
export BENCH_SCALE=$scale WAYLAND_DISPLAY=${sock##*/} BENCH_COMP_PID=$comp
if [[ ${BENCH_COMPOSITOR:-sway} == hyprland ]]; then
  sig=$(basename "$(dirname "$ipc")"); export BENCH_HYPR=$sig
  hyprctl -i "$sig" output create headless BENCH > /dev/null
  if [[ ${BENCH_OUTPUTS:-1} == 2 ]]; then hyprctl -i "$sig" output create headless BENCH2 > /dev/null; fi
  sleep 0.5
  got=$(hyprctl -i "$sig" -j monitors | python3 -c 'import json,sys; print(*(f"{m["name"]} {m["width"]}x{m["height"]} {m["scale"]:g}" for m in json.load(sys.stdin)))')
  [[ $got == "BENCH $mode $scale"* ]] || { echo "Hyprland ended with «$got» and not with «BENCH $mode $scale»" >&2; exit 1; }
else
  export SWAYSOCK=$ipc
fi
set +e
# What the bus starts by itself (the desktop portal) also writes: only the command keeps the output.
exec 3>&1
dbus-run-session -- sh -c 'exec "$@" >&3 3>&-' _ "$@" >&2
