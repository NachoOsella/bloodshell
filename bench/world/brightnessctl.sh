#!/bin/sh
# El `brightnessctl` del mundo de prueba: `-m` lee y `set N%` escribe en la carpeta falsa.
d=$BLOODSHELL_BACKLIGHT/intel
max=$(cat "$d/max_brightness")
for a in "$@"; do last=$a; done
case $last in
  *%) echo $((${last%\%} * max / 100)) > "$d/brightness" ;;
  [0-9]*) echo "$last" > "$d/brightness" ;;
esac
now=$(cat "$d/brightness")
echo "intel,backlight,$now,$((now * 100 / max))%,$max"
