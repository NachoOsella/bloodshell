#!/usr/bin/env bash
# Prueba el bloqueo de pantalla en un Sway sin pantalla, con el PAM de verdad y una política de mentira.
# La política se monta sobre /etc/pam.d en un espacio de montaje propio (`unshare`): el sistema no se
# entera, y el binario es el de siempre, sin nada que active un verificador falso.
# Hace falta: sway, foot, util-linux y Python. Uso: tests/lock/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -x build/bloodshell ]] || tools/build.sh
[[ -x build/bench/input ]] || bench/lib/build.sh || [[ -x build/bench/input ]]
unshare -rmpf --mount-proc true || { echo "hace falta unshare con espacios de usuario" >&2; exit 1; }
exec unshare -rmpf --mount-proc bench/lib/session.sh 1 python3 tests/lock/run.py
