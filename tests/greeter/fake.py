"""The other side of greetd: a user "ana" with the password "pässword" and a second question. Writes down each request,
and starts the session like greetd does (session/worker.rs): the command joined with spaces, for a shell."""
import json
import os
import socket
import struct
import subprocess
import sys
import time

server = socket.socket(socket.AF_UNIX)
server.bind(sys.argv[1])
server.listen()
log = open(sys.argv[2], "a", buffering=1)
while True:
    link, _ = server.accept()
    link = link.makefile("rwb")
    step = user = None

    def say(**m):
        data = json.dumps(m, ensure_ascii=False).encode()
        # In pieces, the length included: nothing guarantees that it arrives whole.
        for piece in (struct.pack("=I", len(data))[:2], struct.pack("=I", len(data))[2:] + data[:5], data[5:]):
            link.write(piece)
            link.flush()
            time.sleep(0.01)

    while head := link.read(4):
        m = json.loads(link.read(struct.unpack("=I", head)[0]))
        log.write(json.dumps(m, ensure_ascii=False, sort_keys=True) + "\n")
        kind = m["type"]
        if kind == "cancel_session":
            step = None
            say(type="success")
        elif kind == "start_session":
            if step == "ready":
                subprocess.run(["/bin/sh", "-c", "exec " + " ".join(m["cmd"])], env=os.environ | dict(v.split("=", 1) for v in m["env"]))
            say(**({"type": "success"} if step == "ready" else {"type": "error", "error_type": "error", "description": "no session"}))
        elif kind == "create_session" and step is None:
            user, step = m["username"], "info"
            say(type="auth_message", auth_message_type="info", auth_message="Welcome")
        elif kind == "create_session":
            say(type="error", error_type="error", description="a session is already being configured")
        elif step == "info":
            step = "password"
            say(type="auth_message", auth_message_type="secret", auth_message="Password:")
        elif step == "password" and (user, m.get("response")) == ("ana", "pässword"):
            step = "code"
            say(type="auth_message", auth_message_type="visible", auth_message="Code:")
        elif step == "code" and m.get("response") == "42":
            step = "ready"
            say(type="success")
        else:
            say(type="error", error_type="auth_error", description="pam_authenticate: AUTH_ERR")
