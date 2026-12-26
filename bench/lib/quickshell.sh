#!/usr/bin/env bash
# Ejecuta Quickshell. En Arch usa el del paquete; en otra distro, QS_BIN y las variables de Mesa.
exec "${QS_BIN:-qs}" "$@"
