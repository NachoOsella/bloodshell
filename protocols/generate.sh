#!/usr/bin/env bash
# Regenerates engine/csrc/gen from the XML files in this folder. The output is committed
# so that building does not depend on wayland-scanner.
set -euo pipefail
cd "$(dirname "$0")"
out=../engine/csrc/gen
mkdir -p "$out"
for xml in *.xml; do
  name=${xml%.xml}
  wayland-scanner client-header "$xml" "$out/$name.h"
  wayland-scanner private-code "$xml" "$out/$name.c"
done
