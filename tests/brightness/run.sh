#!/usr/bin/env bash
# brightness: with a fake folder instead of /sys/class/backlight, with and without write permission.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export BLOODSHELL_BACKLIGHT=$XDG_RUNTIME_DIR/light
dev=$BLOODSHELL_BACKLIGHT/fake
mkdir -p "$dev" "$XDG_RUNTIME_DIR/bin"
echo 400 > "$dev/max_brightness"
echo 100 > "$dev/brightness"
# Without permission the service calls this program, which notes how many times it ran.
cat > "$XDG_RUNTIME_DIR/bin/brightnessctl" <<'X'
#!/bin/sh
[ "$*" = "-q -c backlight -d fake set $7" ] || exit 3
echo x >> "$XDG_RUNTIME_DIR/times"
sleep 0.02
chmod u+w "$BLOODSHELL_BACKLIGHT/fake/brightness"
echo "$7" > "$BLOODSHELL_BACKLIGHT/fake/brightness"
chmod a-w "$BLOODSHELL_BACKLIGHT/fake/brightness"
X
chmod +x "$XDG_RUNTIME_DIR/bin/brightnessctl"
export PATH=$XDG_RUNTIME_DIR/bin:$PATH
start "$root/tests/brightness"
check "reads" "true 25*" "$(call get)"
echo 300 > "$dev/brightness"
until_is "notices a change from outside" "true 75*" call get
call set 50
until_is "writes" "200" cat "$dev/brightness"
call set 0
until_is "does not turn the screen off" "4" cat "$dev/brightness"
kill "$pid"; wait "$pid" 2>/dev/null

chmod a-w "$dev/brightness"
setpriv --bounding-set=-dac_override,-dac_read_search "$bs" run "$root/tests/brightness" 2>"$XDG_RUNTIME_DIR/bs.log" & pid=$!
sleep 0.5
call drag
until_is "without permission it uses brightnessctl" "240" cat "$dev/brightness"
check "and merges the requests from a drag" "2" "$(wc -l < "$XDG_RUNTIME_DIR/times")"
printf '#!/bin/sh\nexit 1\n' > "$XDG_RUNTIME_DIR/bin/brightnessctl"
call set 90
until_is "if it cannot either, it says so and goes back to the real one" "true 60 could not*" call get
finish
