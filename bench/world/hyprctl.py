#!/usr/bin/env python3
"""El `hyprctl` del Hyprland de mentira: `hyprctl clients -j`."""
import os
import socket
import sys

words = [a for a in sys.argv[1:] if not a.startswith("-")]
s = socket.socket(socket.AF_UNIX)
s.connect(f"{os.environ['XDG_RUNTIME_DIR']}/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}/.socket.sock")
s.sendall((("j/" if "-j" in sys.argv else "/") + " ".join(words)).encode())
s.shutdown(socket.SHUT_WR)
while data := s.recv(65536):
    sys.stdout.write(data.decode())
