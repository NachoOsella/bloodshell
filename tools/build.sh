#!/usr/bin/env bash
# Builds build/bloodshell from scratch, or with whatever has changed.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
python3 tools/embed.py
(cd engine && blood build --release --lto full -o ../build/bloodshell)
