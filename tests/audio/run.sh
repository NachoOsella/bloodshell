#!/usr/bin/env bash
# audio: against its own PipeWire and WirePlumber, with virtual outputs and a microphone.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state XDG_CONFIG_HOME=$XDG_RUNTIME_DIR/cfg
export PIPEWIRE_RUNTIME_DIR=$XDG_RUNTIME_DIR
mkdir -p "$XDG_STATE_HOME" "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d"
echo 'wireplumber.profiles = { main = { hardware.audio = disabled, hardware.bluetooth = disabled, hardware.video-capture = disabled } }' > "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d/no-hardware.conf"
null_node() {
  pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$1 node.description=\"$2\" media.class=$3 object.linger=true audio.position=[$4] ${5:-} }" > /dev/null
}
up() {
  pipewire > /dev/null 2>&1 & pw=$!
  sleep 0.3
  # Without the Bluetooth part, that closes itself if there is no logind. In 0.4 the others are two programs.
  if [[ $(wireplumber --version) == *0.4.* ]]; then
    wireplumber -c main.conf > /dev/null 2>&1 & wp=($!)
    wireplumber -c policy.conf > /dev/null 2>&1 & wp+=($!)
  else
    wireplumber > /dev/null 2>&1 & wp=($!)
  fi
  sleep 1
  null_node one "Output one" Audio/Sink "FL FR"
  null_node two "Output two" Audio/Sink "FL FR"
  null_node mic "Microphone" Audio/Source/Virtual MONO
}
down() { kill "${wp[@]}" "$pw"; wait "${wp[@]}" "$pw" 2> /dev/null; }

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
until_is "where it sounds" "*|1/1|one" call more Music
kill "$player" "$recorder"
until_is "and it leaves the list" "not found" call node Music

call balance one 0.5 0.8
until_is "a volume per channel" "*|0.5/0.8|*" call more one
check "whose average is the volume" "sink|Output one|0.65|*" "$(call node one)"
call balance one 0.5
until_is "one is missing" "set_channels expects one volume per channel" call get error
call balance one 1 1
# A tone at 0.5 on the left and at 0.25 on the right.
python3 -c 'import math, struct, sys, wave
w = wave.open(sys.argv[1], "wb"); w.setparams((2, 2, 48000, 0, "NONE", ""))
w.writeframes(b"".join(struct.pack("<hh", int(16384 * math.sin(i / 10)), int(8192 * math.sin(i / 10))) for i in range(480000)))' "$XDG_RUNTIME_DIR/tone.wav"
threads=$(find "/proc/$pid/task" -mindepth 1 -maxdepth 1 | wc -l)
pw-cat -p -P '{ application.name = Tone }' "$XDG_RUNTIME_DIR/tone.wav" > /dev/null 2>&1 & player=$!
until_is "a program that plays a tone" "stream|*" call node Tone
call listen one
until_is "how loud it sounds, per channel" "2: 0.5 0.2" call heard
sleep 1; n=$(call times)
check "about 30 times per second" yes "$( ((n > 20 && n < 60)) && echo yes || echo "$n")"
call deaf; sleep 0.2
check "when it stops, it stops" "stopped" "$(call heard)"
check "and its thread ends" "$threads" "$(find "/proc/$pid/task" -mindepth 1 -maxdepth 1 | wc -l)"
call listen Tone
until_is "a single program" "2: 0.5 0.2" call heard
pw-cli send-command "$(call id Tone)" Pause '{}' > /dev/null 2>&1
until_is "paused, it is silent" "2: 0.0 0.0" call heard
kill "$player"
until_is "until it leaves" "gone" call heard

read -ra flags <<< "$(pkg-config --cflags --libs libpipewire-0.3)"
if cc -std=gnu11 "$root/tests/audio/card.c" "${flags[@]}" -o "$XDG_RUNTIME_DIR/card"; then
  "$XDG_RUNTIME_DIR/card" & card=$!
  sleep 0.5
  id=$(pw-cli ls Device | awk '/^\tid/{i=$2} /device.name = "card"/{print i}' | tr -d ,)
  null_node speakers "Speakers" Audio/Sink "FL FR" "device.id=$id card.profile.device=0"
  sink=$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "speakers"/{print i}' | tr -d ,)
  # WirePlumber sets its initial volume: 0.4 by itself, and 0.5 right after the first change it sees.
  sleep 0.5; wpctl set-volume "$sink" 0.3; sleep 0.5
  wpctl set-volume "$sink" 0.6
  until_is "the volume of a card is on its output" "sink|Speakers|0.6|false|*" call node speakers
  wpctl set-mute "$sink" 1
  until_is "with its mute" "sink|Speakers|0.6|true|*" call node speakers
  call call set_node_volume speakers 0.8
  call call set_node_muted speakers false
  until_is "and the requests go there" "Volume: 0.80" wpctl get-volume "$sink"
  until_is "and they come back" "sink|Speakers|0.8|false|*" call node speakers
  call balance speakers 0.4 0.6
  until_is "and the volume of each channel" "*|0.4/0.6|*" call more speakers
  kill "$card"
fi
"$bs" stats | grep PSS
down
until_is "PipeWire closes" "false" call get available
up
until_is "and it comes back" "sink|Output one|1|*" call node one
down
finish
