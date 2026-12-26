#!/usr/bin/env bash
# The picture and the capture of a monitor that is turned or mirrored come out the right way up.
# shellcheck disable=SC2317  # until_is calls the functions
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
swaymsg create_output > /dev/null
swaymsg 'output HEADLESS-2 resolution 1600x800 position 3000 0; focus output HEADLESS-1' > /dev/null
start "$root/tests/preview/turned" 0.8
quarters() { echo "$(pixel 50 50) $(pixel 150 50) $(pixel 50 150) $(pixel 150 150)"; }
saved() { python3 -c 'import sys
head, size, _, px = open(sys.argv[1], "rb").read().split(b"\n", 3)
w, h = map(int, size.split())
print(*(px[(y * w + x) * 3:][:3].hex() for y in (9, h - 9) for x in (9, w - 9)))' "$1" 2> /dev/null; }
right="ff0000 00ff00 0000ff ffff00"
turns=(normal 90 180 270 flipped flipped-90 flipped-180 flipped-270)
# Sway 1.9 shows nothing on a mirrored monitor when it draws in software.
swaymsg -t get_version | grep -q '1\.9' && turns=(normal 90 180 270)
for turn in "${turns[@]}"; do
  swaymsg "output HEADLESS-2 transform $turn" > /dev/null
  sleep 0.2
  until_is "$turn, the picture" "$right" quarters
  call save "$XDG_RUNTIME_DIR/$turn.ppm"
  until_is "$turn, the capture" "$right" saved "$XDG_RUNTIME_DIR/$turn.ppm"
done
finish
