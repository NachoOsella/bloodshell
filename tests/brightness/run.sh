#!/usr/bin/env bash
# brightness: with a fake /sys, with and without permission to write, and a monitor that speaks DDC.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export BLOODSHELL_SYS=$XDG_RUNTIME_DIR/sys
sys=$BLOODSHELL_SYS
dev=$sys/class/backlight/fake
keys=$sys/class/leds/tpacpi::kbd_backlight
wire=$sys/class/drm/card1-DP-1
mkdir -p "$dev" "$keys" "$sys/class/leds/input3::capslock" "$wire" "$sys/devices/i2c-7" "$sys/class/drm/card1-HDMI-A-1"
echo 400 > "$dev/max_brightness"; echo 100 > "$dev/brightness"
echo 2 > "$keys/max_brightness"; echo 1 > "$keys/brightness"
echo connected > "$wire/status"; echo disconnected > "$sys/class/drm/card1-HDMI-A-1/status"
ln -s ../../../devices/i2c-7 "$wire/ddc"
python3 -c 'import sys; e = bytearray(b"\1" * 128); e[54:59] = b"\0\0\0\xfc\0"; e[59:72] = b"U2720Q\n      "; open(sys.argv[1], "wb").write(e)' "$wire/edid"
# From 0 to 80, and it remembers all it was told.
monitor=$XDG_RUNTIME_DIR/monitor; echo 40 > "$monitor"
cc -shared -fPIC "$root/tests/brightness/i2c.c" -o "$XDG_RUNTIME_DIR/i2c.so" -ldl
# Without permission, this one is asked. It stops saying no when `times` exists.
times=$XDG_RUNTIME_DIR/times
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do "$py" -c 'import dbus, gi' 2> /dev/null && break; done
"$py" "$root/tests/brightness/logind.py" "$sys/class" "$times" & logind=$!
export DBUS_SYSTEM_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS

start "$root/tests/brightness"
check "reads" "true 25*" "$(call get)"
echo 300 > "$dev/brightness"
until_is "notices a change from outside" "true 75*" call get
call set 50
until_is "writes" "200" cat "$dev/brightness"
call set 0
until_is "does not turn the screen off" "4" cat "$dev/brightness"
kill "$pid"; wait "$pid" 2>/dev/null

# Nothing stops root from writing, until it gives that up.
limited=(); if [[ $(id -u) == 0 ]]; then limited=(setpriv "--bounding-set=-dac_override,-dac_read_search"); fi
start_as() { LD_PRELOAD=$XDG_RUNTIME_DIR/i2c.so "${limited[@]}" "$bs" run "$root/tests/brightness" 2>"$XDG_RUNTIME_DIR/bs.log" & pid=$!; sleep 0.5; }
start_as
call all 1
until_is "all the lights" "panel fake fake 1, keyboard tpacpi::kbd_backlight tpacpi::kbd_backlight 50, monitor DP-1 U2720Q 50" call all
call set 0 tpacpi::kbd_backlight
until_is "the keyboard can be turned off" "0" cat "$keys/brightness"
call set 25 DP-1
until_is "a monitor" "20" tail -n1 "$monitor"
call drag DP-1
until_is "dragging one ends at the last value" "48" tail -n1 "$monitor"
check "and merges the requests" "yes" "$(if (($(wc -l < "$monitor") < 8)); then echo yes; else cat "$monitor"; fi)"
until_is "the other lights stay" "panel fake fake 1, keyboard * 0, monitor DP-1 U2720Q 60" call all
touch "$times"
chmod a-w "$dev/brightness" "$dev"
call drag
until_is "without permission it asks logind" "240" cat "$dev/brightness"
check "and merges the requests from a drag" "2" "$(wc -l < "$times")"
rm "$times"
call set 90
until_is "if it says no, it says so and goes back to the real one" "true 60 could not*" call get
kill "$logind" "$pid"; wait "$pid" 2>/dev/null

# A desktop computer has no screen of its own.
chmod u+w "$dev"; rm -r "$sys/class/backlight"; echo 40 > "$monitor"
start_as
until_is "without one, the main one is the monitor" "true 50*" call get
call set 100
until_is "and that is the one that changes" "80" tail -n1 "$monitor"
rm "$wire/ddc"; kill "$pid"; wait "$pid" 2>/dev/null
start_as
check "without anything" "false 0*" "$(call get)"
finish
