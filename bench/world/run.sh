#!/usr/bin/env bash
# A fake computer that shows the same thing to both bars: Hyprland, battery, Wi-Fi,
# Bluetooth, player, tray and audio. It runs inside bench/lib/session.sh:
#   bench/lib/session.sh 1.25 bench/world/run.sh COMMAND...
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# With permission, its own network with a connected Wi-Fi card. Without it, the machine's network shows.
if [[ -z ${WORLD_NET:-} ]] && unshare -nm true 2> /dev/null; then
  export WORLD_NET=1
  exec unshare -nm "$0" "$@"
elif [[ ${WORLD_NET:-} == 1 ]]; then
  export WORLD_NET=2
  mount -t sysfs s /sys
  ip link set lo up; ip link add wlan9 type veth peer name air
  ip addr add 192.168.0.23/24 dev wlan9; ip link set air up; ip link set wlan9 up
  ip route add default via 192.168.0.1
fi
export HYPRLAND_INSTANCE_SIGNATURE=fake XDG_CURRENT_DESKTOP=Hyprland TZ=America/Argentina/Buenos_Aires
export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state PIPEWIRE_RUNTIME_DIR=$XDG_RUNTIME_DIR
mkdir -p "$XDG_STATE_HOME"
pids=()
cleanup() { kill "${pids[@]}" 2> /dev/null || true; }
trap cleanup EXIT
python3 "$here/hypr.py" & pids+=($!)

# The first Python that has the system modules.
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do "$py" -c 'import dbus, gi' 2> /dev/null && break; done
# iwd-client.py, from the Quickshell config, asks for a plain `python3`.
mkdir -p "$XDG_RUNTIME_DIR/bin"; ln -s "$(command -v "$py")" "$XDG_RUNTIME_DIR/bin/python3"; cp "$here/hyprctl.py" "$XDG_RUNTIME_DIR/bin/hyprctl"; export PATH=$XDG_RUNTIME_DIR/bin:$PATH
# Brightness: bloodshell watches the folder and Quickshell asks `brightnessctl`.
export BLOODSHELL_SYS=$XDG_RUNTIME_DIR/sys
mkdir -p "$BLOODSHELL_SYS/class/backlight/intel"; echo 400 > "$BLOODSHELL_SYS/class/backlight/intel/max_brightness"; echo 240 > "$BLOODSHELL_SYS/class/backlight/intel/brightness"
cp "$here/brightnessctl.sh" "$XDG_RUNTIME_DIR/bin/brightnessctl"
export XDG_CACHE_HOME=$XDG_RUNTIME_DIR/cache
if command -v cliphist > /dev/null; then
  for t in "https://wiki.archlinux.org/title/Wayland" "git rebase --interactive origin/main" "The road ahead"; do printf %s "$t" | cliphist store; sleep 0.01; done
fi
cat > "$XDG_RUNTIME_DIR/system.conf" << CONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>system</type><listen>unix:path=$XDG_RUNTIME_DIR/system</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
CONF
dbus-daemon --nofork --config-file "$XDG_RUNTIME_DIR/system.conf" & pids+=($!)
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/system
until [[ -S $XDG_RUNTIME_DIR/system ]]; do sleep 0.02; done
"$py" "$here/dbus_world.py" & pids+=($!)

if command -v pipewire > /dev/null && [[ -z ${WORLD_SILENT:-} ]]; then
  export XDG_CONFIG_HOME=$XDG_RUNTIME_DIR/cfg; mkdir -p "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d"
  # Only the invented devices. Otherwise it opens the sound card of the machine, that already belongs to the session:
  # with several worlds at once, the driver of an Intel card crashed inside the kernel.
  echo 'wireplumber.profiles = { main = { hardware.audio = disabled, hardware.bluetooth = disabled, hardware.video-capture = disabled } }' > "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d/no-hardware.conf"
  pipewire > /dev/null 2>&1 & pids+=($!)
  until [[ -S $XDG_RUNTIME_DIR/pipewire-0 ]]; do sleep 0.02; done
  if [[ $(wireplumber --version) == *0.4.* ]]; then
    wireplumber -c main.conf > /dev/null 2>&1 & pids+=($!)
    wireplumber -c policy.conf > /dev/null 2>&1 & pids+=($!)
  else
    wireplumber > /dev/null 2>&1 & pids+=($!)
  fi
  sleep 1
  node() { pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$1 node.description=\"$2\" media.class=$3 object.linger=true audio.position=[$4] }" > /dev/null; }
  node alsa_output.pci "Built-in Audio Speakers" Audio/Sink "FL FR"
  node bluez_output.xm4 "WH-1000XM4" Audio/Sink "FL FR"
  node alsa_input.pci "Built-in Audio Microphone" Audio/Source MONO
  sleep 0.3
  wpctl set-default "$(pw-cli ls Node | awk '/^\tid/{i=$2} /node.name = "alsa_output.pci"/{print i}' | tr -d ,)"
  wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.45
  unset XDG_CONFIG_HOME
fi
for _ in $(seq 250); do [[ -e $XDG_RUNTIME_DIR/hypr.ready && -e $XDG_RUNTIME_DIR/dbus.ready ]] && break; sleep 0.02; done
[[ -e $XDG_RUNTIME_DIR/hypr.ready && -e $XDG_RUNTIME_DIR/dbus.ready ]] || { echo "could not start the test world" >&2; exit 1; }
"$@"
