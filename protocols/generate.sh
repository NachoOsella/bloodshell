#!/usr/bin/env bash
# Regenera engine/csrc/gen a partir de los XML de esta carpeta. Lo generado se commitea
# para que compilar no dependa de wayland-scanner.
set -euo pipefail
cd "$(dirname "$0")"
out=../engine/csrc/gen
mkdir -p "$out"
for xml in *.xml; do
  name=${xml%.xml}
  wayland-scanner client-header "$xml" "$out/$name.h"
  wayland-scanner private-code "$xml" "$out/$name.c"
done
