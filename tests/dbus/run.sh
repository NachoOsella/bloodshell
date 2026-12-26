#!/usr/bin/env bash
# Prueba los servicios de D-Bus con buses privados. Hace falta: sway, dbus, python-dbus,
# python-gobject y glib2. Uso: tests/dbus/run.sh [battery power ...]
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -x build/bloodshell ]] || tools/build.sh
# Con un espacio de montaje propio se puede poner un ayudante de polkit falso sin tocar el sistema.
own=()
unshare -rm true 2>/dev/null && own=(env BS_OWN_MOUNTS=1 unshare -rm)
# El primer Python que tenga los módulos del sistema.
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do
  "$py" -c 'import dbus, gi' 2>/dev/null && exec "${own[@]}" bench/lib/session.sh 1 "$py" tests/dbus/run.py "$@"
done
echo "faltan python-dbus y python-gobject" >&2
exit 1
