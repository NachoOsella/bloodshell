#!/usr/bin/env bash
# Builds the bench tools into build/bench.
set -euo pipefail
cd "$(dirname "$0")"
out=../../build/bench
mkdir -p "$out"
for name in wlr-screencopy wlr-virtual-pointer virtual-keyboard; do
  wayland-scanner client-header "$name-unstable-v1.xml" "$out/$name.h"
  wayland-scanner private-code "$name-unstable-v1.xml" "$out/$name.c"
done
cc -O2 -std=c11 -I"$out" pixelwait.c "$out/wlr-screencopy.c" -lwayland-client -o "$out/pixelwait"
cc -O2 -std=c11 -D_GNU_SOURCE -I"$out" input.c "$out/wlr-virtual-pointer.c" "$out/virtual-keyboard.c" -lwayland-client -lxkbcommon -o "$out/input"
read -ra cflags <<< "$(pkg-config --cflags freetype2 harfbuzz)"
cc -O2 -std=c11 -D_GNU_SOURCE "${cflags[@]}" ../min/floor.c ../../engine/csrc/{capture,clipboard,session,spaces,windows}.c ../../engine/csrc/gen/*.c \
  -lwayland-client -lxkbcommon -lfreetype -lharfbuzz -lfontconfig -o "$out/floor"
