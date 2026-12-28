"""The other side: a program on the bus and a web server."""
import http.server
import json
import os
import sys
import threading
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

FACE, PROPS = "test.Fake", "org.freedesktop.DBus.Properties"


class Fake(dbus.service.Object):
    volume = dbus.UInt32(3)

    @dbus.service.method(FACE, in_signature="s", out_signature="s")
    def Hello(self, who):
        return "hi " + who

    @dbus.service.method(FACE, out_signature="si")
    def Pair(self):
        return "a", 2

    @dbus.service.method(FACE)
    def Quiet(self):
        pass

    @dbus.service.method(FACE, in_signature="s")
    def Fail(self, why):
        raise dbus.DBusException(why, name="test.Error")

    @dbus.service.method(FACE, in_signature="aya{sv}(us)", out_signature="aya{sv}(us)")
    def Echo(self, a, b, c):
        return a, b, c

    @dbus.service.method(FACE, async_callbacks=("ok", "bad"))
    def Slow(self, ok, bad):
        GLib.timeout_add(1000, ok)

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, face):
        return {"Volume": self.volume}

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, face, name, value):
        self.volume = value
        self.PropertiesChanged(face, {name: value}, [])

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, face, values, gone):
        pass

    @dbus.service.signal(FACE, signature="si")
    def Changed(self, a, b):
        pass


class Web(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n).decode()
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/final")
            self.send_header("Content-Length", "4")
            self.end_headers()
            self.wfile.write(b"nope")
            return
        if self.path == "/slow":
            time.sleep(2)
        out = json.dumps({"method": self.command, "path": self.path, "body": body, "key": self.headers.get("X-Key"), "type": self.headers.get("Content-Type")}).encode()
        if self.path == "/lines":
            out = b"one\ntwo\n"
        self.send_response(404 if self.path == "/missing" else 200)
        self.send_header("X-One", "1")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    do_POST = do_GET


DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
fake = Fake(bus, "/fake")
name = dbus.service.BusName(FACE, bus)
web = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Web)
threading.Thread(target=web.serve_forever, daemon=True).start()
with open(sys.argv[1] + ".new", "w") as f:
    f.write(f"http://127.0.0.1:{web.server_port}")
os.rename(sys.argv[1] + ".new", sys.argv[1])


def heard(_, condition):
    line = sys.stdin.readline()
    if line == "signal\n":
        fake.Changed("a", 1)
    return bool(line)


GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, heard)
GLib.MainLoop().run()
