#!/usr/bin/env bash
# Saca cada pantalla de la config completa en Quickshell y en bloodshell, a la vez y con los mismos
# datos, y las deja de a pares (izquierda Quickshell, derecha bloodshell).
#   bench/paridad.sh DOTFILES SALIDA [ESCALAS...]
# QS_BIN elige el Quickshell (por defecto `qs`). Hace falta un Sway con xdg_wm_base 3 o más: con uno
# más viejo Quickshell cierra sus propios menús. Pide grim, notify-send y Python con Pillow.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ -z ${BENCH_SWAY_PID:-} ]]; then
  dots=$(realpath "$1") out=$(realpath -m "$2"); shift 2
  raw=$(mktemp -d); trap 'rm -rf "$raw"' EXIT
  for scale in "${@:-1.25}"; do
    pids=()
    for kind in qs bs; do
      "$here/lib/session.sh" "$scale" "$here/world/run.sh" "$0" "$kind" "$dots" "$raw/$scale-$kind" 2> "$raw/$scale-$kind.log" & pids+=($!)
    done
    for p in "${pids[@]}"; do wait "$p" || { tail -n 20 "$raw/$scale-"*.log >&2; exit 1; }; done
    python3 "$here/paridad.py" "$raw/$scale-qs" "$raw/$scale-bs" "$out/$scale"
  done
  exit
fi
kind=$1 dots=$2 out=$3
mkdir -p "$out"
if [[ $kind == qs ]]; then
  conf=$dots/quickshell/.config/quickshell
  "${QS_BIN:-qs}" -p "$conf" > "$out/log" 2>&1 & pid=$!
  ipc() { "${QS_BIN:-qs}" ipc -p "$conf" call "$@" > /dev/null; }
else
  bs=$here/../build/bloodshell
  "$bs" run "$dots/bloodshell/.config/bloodshell" > "$out/log" 2>&1 & pid=$!
  ipc() { "$bs" ipc call "$@" > /dev/null; }
fi
trap 'kill $pid 2> /dev/null || true' EXIT
shot() { grim "$out/$1.png"; }
fake() { gdbus call --session -d test.Fake -o /fake -m test.Fake.Run "$1" > /dev/null; }
for _ in $(seq 60); do ipc shell closePopups 2> /dev/null && break; sleep 0.25; done
sleep 3; shot barra
for m in control network sound bluetooth energy system media calendar power clipboard calculator; do
  ipc shell togglePopup "$m"; sleep 1.4; shot "menu-$m"; ipc shell closePopups; sleep 0.4
done
ipc shell toggleCalculator; sleep 0.4; ipc calculator evaluate "sqrt(144) * 3" 2> /dev/null || true; sleep 1; shot calculadora-resultado; ipc shell closePopups; sleep 0.4
ipc shell showVolumeOsd; sleep 0.5; shot osd-volumen; sleep 0.5
ipc shell showBrightnessOsd; sleep 0.5; shot osd-brillo
notify-send -a Discord "Marina" "¿Venís a comer el <b>domingo</b>? Hacemos asado."
notify-send -a Correo "Nuevo mensaje" "Resumen de la semana con todos los pendientes del proyecto y las fechas de entrega que quedaron para enero."
notify-send -u critical -a Sistema "Batería baja" "Queda 5 %"
sleep 0.6; shot avisos
ipc shell toggleNotificationCenter; sleep 1; shot menu-notifications
ipc shell closePopups; sleep 0.4
fake "start_tray()"; fake "player.put(MP + '.Player', 'PlaybackStatus', 'Playing')"
ipc session toggleIdleInhibit; ipc notifications toggleDoNotDisturb; sleep 1.2; shot barra-estados
ipc shell toggleScreenshotMenu; sleep 1.2; shot captura
