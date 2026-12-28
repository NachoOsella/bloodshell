#!/usr/bin/env bash
# Local CI: the same checks that have to pass before each commit.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/env.sh
python3 tools/embed.py --check
blood check
blood lint
blood test
(cd engine && blood build --release --lto "${BLOOD_LTO:-full}" -o ../build/bloodshell)
shellcheck -x install.sh bench/lib/*.sh packaging/*.sh protocols/generate.sh tools/*.sh tests/lib.sh tests/*/*.sh
for config in examples/*/; do build/bloodshell check "$config"; done
python3 tools/docs.py
