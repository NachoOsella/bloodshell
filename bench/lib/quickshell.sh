#!/usr/bin/env bash
# Runs Quickshell. On Arch it uses the packaged one; on another distro, set QS_BIN and the Mesa variables.
exec "${QS_BIN:-qs}" "$@"
