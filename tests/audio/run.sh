#!/usr/bin/env bash
# audio: against its own PipeWire and WirePlumber, with virtual outputs and a microphone.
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
  # WirePlumber 0.4 in two parts, without the Bluetooth one: that one closes itself if there is no logind.
  wireplumber -c main.conf > /dev/null 2>&1 & wp=$!
  wireplumber -c policy.conf > /dev/null 2>&1 & policy=$!
  sleep 1
  null_node one "Output one" Audio/Sink "FL FR"
  null_node two "Output two" Audio/Sink "FL FR"
  null_node mic "Microphone" Audio/Source/Virtual MONO
}
down() { kill "$wp" "$policy" "$pw"; wait "$wp" "$policy" "$pw" 2> /dev/null; }

start "$root/tests/audio"
check "starts without PipeWire" "false" "$(call get available)"
up
until_is "connects when it appears" "true" call get available
until_is "output" "sink|Output one|1|false|*" call node one
until_is "microphone" "source|Microphone|1|false|*" call node mic
wpctl set-default "$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "two"/{print i}' | tr -d ,)"
until_is "default chosen outside" "two" call default sink
call call set_default one
until_is "default chosen from Lua" "one" call default sink
call call set_volume 0.4
until_is "volume" "Volume: 0.40" wpctl get-volume @DEFAULT_AUDIO_SINK@
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.7
until_is "volume changed outside" "0.7" call get volume
call call set_muted true
until_is "muted" "Volume: 0.70 \[MUTED\]" wpctl get-volume @DEFAULT_AUDIO_SINK@
until_is "muted in Lua" "true" call get muted
call call set_node_volume mic 0.25
until_is "node volume" "source|Microphone|0.25|false|*" call node mic
call call set_node_muted two true
until_is "node muted" "sink|Output two|1|true|*" call node two
call drag
check "dragging shows at once" "1" "$(call get volume)"
until_is "dragging ends at the last value" "Volume: 1.00*" wpctl get-volume @DEFAULT_AUDIO_SINK@

python3 -c 'import sys, wave
w = wave.open(sys.argv[1], "wb"); w.setparams((2, 2, 48000, 0, "NONE", "")); w.writeframes(bytes(4000000))' "$XDG_RUNTIME_DIR/silence.wav"
pw-cat -p -P '{ application.name = Music }' "$XDG_RUNTIME_DIR/silence.wav" > /dev/null 2>&1 & player=$!
pw-cat -r --format s16 --rate 48000 --channels 1 -P '{ application.name = Recorder }' "$XDG_RUNTIME_DIR/recorded.raw" > /dev/null 2>&1 & recorder=$!
until_is "a program that plays sound" "stream|*|1|false|false" call node Music
until_is "a program that records" "capture|*" call node Recorder
kill "$player" "$recorder"
until_is "and it leaves the list" "not found" call node Music

read -ra flags <<< "$(pkg-config --cflags --libs libpipewire-0.3)"
if cc -std=gnu11 "$root/tests/audio/card.c" "${flags[@]}" -o "$XDG_RUNTIME_DIR/card"; then
  "$XDG_RUNTIME_DIR/card" & card=$!
  sleep 0.5
  id=$(pw-cli ls Device | awk '/^\tid/{i=$2} /device.name = "card"/{print i}' | tr -d ,)
  null_node speakers "Speakers" Audio/Sink "FL FR" "device.id=$id card.profile.device=0"
  sink=$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "speakers"/{print i}' | tr -d ,)
  sleep 0.5  # WirePlumber sets its initial volume
  wpctl set-volume "$sink" 0.6
  until_is "the volume of a card is on its output" "sink|Speakers|0.6|false|*" call node speakers
  wpctl set-mute "$sink" 1
  until_is "with its mute" "sink|Speakers|0.6|true|*" call node speakers
  call call set_node_volume speakers 0.8
  call call set_node_muted speakers false
  until_is "and the requests go there" "Volume: 0.80" wpctl get-volume "$sink"
  until_is "and they come back" "sink|Speakers|0.8|false|*" call node speakers
  kill "$card"
fi
"$bs" stats | grep PSS
down
until_is "PipeWire closes" "false" call get available
up
until_is "and it comes back" "sink|Output one|1|*" call node one
down
finish
