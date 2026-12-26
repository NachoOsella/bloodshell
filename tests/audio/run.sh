#!/usr/bin/env bash
# audio: contra un PipeWire y un WirePlumber propios, con salidas y micrófono virtuales.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state XDG_CONFIG_HOME=$XDG_RUNTIME_DIR/cfg
export PIPEWIRE_RUNTIME_DIR=$XDG_RUNTIME_DIR
mkdir -p "$XDG_STATE_HOME" "$XDG_CONFIG_HOME"
null_node() {
  pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$1 node.description=\"$2\" media.class=$3 object.linger=true audio.position=[$4] ${5:-} }" > /dev/null
}
up() {
  pipewire > /dev/null 2>&1 & pw=$!
  sleep 0.3
  # WirePlumber 0.4 en dos partes, sin la de Bluetooth: esa se cierra si no hay logind.
  wireplumber -c main.conf > /dev/null 2>&1 & wp=$!
  wireplumber -c policy.conf > /dev/null 2>&1 & policy=$!
  sleep 1
  null_node uno "Salida uno" Audio/Sink "FL FR"
  null_node dos "Salida dos" Audio/Sink "FL FR"
  null_node mic "Micrófono" Audio/Source/Virtual MONO
}
down() { kill "$wp" "$policy" "$pw"; wait "$wp" "$policy" "$pw" 2> /dev/null; }

start "$root/tests/audio"
check "arranca sin PipeWire" "false" "$(call get available)"
up
until_is "se conecta cuando aparece" "true" call get available
until_is "salida" "sink|Salida uno|1|false|*" call node uno
until_is "micrófono" "source|Micrófono|1|false|*" call node mic
wpctl set-default "$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "dos"/{print i}' | tr -d ,)"
until_is "predeterminada elegida afuera" "dos" call default sink
call call set_default uno
until_is "predeterminada elegida desde Lua" "uno" call default sink
call call set_volume 0.4
until_is "volumen" "Volume: 0.40" wpctl get-volume @DEFAULT_AUDIO_SINK@
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.7
until_is "volumen cambiado afuera" "0.7" call get volume
call call set_muted true
until_is "mudo" "Volume: 0.70 \[MUTED\]" wpctl get-volume @DEFAULT_AUDIO_SINK@
until_is "mudo en Lua" "true" call get muted
call call set_node_volume mic 0.25
until_is "volumen de un nodo" "source|Micrófono|0.25|false|*" call node mic
call call set_node_muted dos true
until_is "mudo de un nodo" "sink|Salida dos|1|true|*" call node dos
call drag
check "arrastrar se ve en el acto" "1" "$(call get volume)"
until_is "arrastrar termina en el último valor" "Volume: 1.00*" wpctl get-volume @DEFAULT_AUDIO_SINK@

python3 -c 'import sys, wave
w = wave.open(sys.argv[1], "wb"); w.setparams((2, 2, 48000, 0, "NONE", "")); w.writeframes(bytes(4000000))' "$XDG_RUNTIME_DIR/silencio.wav"
pw-cat -p -P '{ application.name = Musica }' "$XDG_RUNTIME_DIR/silencio.wav" > /dev/null 2>&1 & player=$!
pw-cat -r --format s16 --rate 48000 --channels 1 -P '{ application.name = Grabador }' "$XDG_RUNTIME_DIR/grabado.raw" > /dev/null 2>&1 & recorder=$!
until_is "un programa que suena" "stream|*|1|false|false" call node Musica
until_is "un programa que graba" "capture|*" call node Grabador
kill "$player" "$recorder"
until_is "y se va de la lista" "no está" call node Musica

read -ra flags <<< "$(pkg-config --cflags --libs libpipewire-0.3)"
if cc -std=gnu11 "$root/tests/audio/placa.c" "${flags[@]}" -o "$XDG_RUNTIME_DIR/placa"; then
  "$XDG_RUNTIME_DIR/placa" & card=$!
  sleep 0.5
  id=$(pw-cli ls Device | awk '/^\tid/{i=$2} /device.name = "placa"/{print i}' | tr -d ,)
  null_node parlantes "Parlantes" Audio/Sink "FL FR" "device.id=$id card.profile.device=0"
  sink=$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "parlantes"/{print i}' | tr -d ,)
  sleep 0.5  # WirePlumber le pone su volumen inicial
  wpctl set-volume "$sink" 0.6
  until_is "el volumen de una placa está en su salida" "sink|Parlantes|0.6|false|*" call node parlantes
  wpctl set-mute "$sink" 1
  until_is "con su mudo" "sink|Parlantes|0.6|true|*" call node parlantes
  call call set_node_volume parlantes 0.8
  call call set_node_muted parlantes false
  until_is "y los pedidos van ahí" "Volume: 0.80" wpctl get-volume "$sink"
  until_is "y vuelven" "sink|Parlantes|0.8|false|*" call node parlantes
  kill "$card"
fi
"$bs" stats | grep PSS
down
until_is "PipeWire se cierra" "false" call get available
up
until_is "y vuelve" "sink|Salida uno|1|*" call node uno
down
finish
