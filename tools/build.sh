#!/usr/bin/env bash
# Compila build/bloodshell desde cero o con lo que haya cambiado.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
python3 tools/embed.py
(cd engine && blood build --release -o ../build/bloodshell)
