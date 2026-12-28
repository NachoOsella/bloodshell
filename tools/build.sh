#!/usr/bin/env bash
# Builds build/bloodshell from scratch, or with whatever has changed.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/env.sh
python3 tools/embed.py
(cd engine && blood build --release --lto full -o ../build/bloodshell)
