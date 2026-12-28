#!/bin/sh
# The `brightnessctl` of the test world: `-m` reads and `set N%` writes in the fake folder.
d=$BLOODSHELL_SYS/class/backlight/intel
max=$(cat "$d/max_brightness")
for a in "$@"; do last=$a; done
case $last in
  *%) echo $((${last%\%} * max / 100)) > "$d/brightness" ;;
  [0-9]*) echo "$last" > "$d/brightness" ;;
esac
now=$(cat "$d/brightness")
echo "intel,backlight,$now,$((now * 100 / max))%,$max"
