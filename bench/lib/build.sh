#!/usr/bin/env bash
# Compila las herramientas del banco en build/bench.
set -euo pipefail
cd "$(dirname "$0")"
out=../../build/bench
mkdir -p "$out"
wayland-scanner client-header wlr-screencopy-unstable-v1.xml "$out/wlr-screencopy.h"
wayland-scanner private-code wlr-screencopy-unstable-v1.xml "$out/wlr-screencopy.c"
cc -O2 -std=c11 -I"$out" pixelwait.c "$out/wlr-screencopy.c" -lwayland-client -o "$out/pixelwait"
read -ra cflags <<< "$(pkg-config --cflags freetype2 harfbuzz)"
cc -O2 -std=c11 -D_GNU_SOURCE "${cflags[@]}" ../min/floor.c ../../engine/csrc/gen/*.c \
  -lwayland-client -lxkbcommon -lfreetype -lharfbuzz -lfontconfig -o "$out/floor"
