#!/usr/bin/env bash
# Tests the D-Bus services on private buses. Needs: sway, dbus, python-dbus,
# python-gobject and glib2. Usage: tests/dbus/run.sh [battery power ...]
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -x build/bloodshell ]] || tools/build.sh
# With its own mount namespace, a fake polkit helper can be put in place without touching the system.
own=()
unshare -rm true 2>/dev/null && own=(env BS_OWN_MOUNTS=1 unshare -rm)
# The first Python that has the system modules.
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do
  "$py" -c 'import dbus, gi' 2>/dev/null && exec "${own[@]}" bench/lib/session.sh 1 "$py" tests/dbus/run.py "$@"
done
echo "python-dbus and python-gobject are missing" >&2
exit 1
