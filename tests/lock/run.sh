#!/usr/bin/env bash
# Tests the screen lock in a Sway without a screen, with the real PAM and a fake policy.
# The policy is mounted over /etc/pam.d in its own mount namespace (`unshare`): the system does not
# notice, and the binary is the usual one, with nothing that enables a fake verifier.
# Needs: sway, foot, util-linux and Python. Usage: tests/lock/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -x build/bloodshell ]] || tools/build.sh
[[ -x build/bench/input ]] || bench/lib/build.sh || [[ -x build/bench/input ]]
unshare -rmpf --mount-proc true || { echo "unshare with user namespaces is needed" >&2; exit 1; }
exec unshare -rmpf --mount-proc bench/lib/session.sh 1 python3 tests/lock/run.py
