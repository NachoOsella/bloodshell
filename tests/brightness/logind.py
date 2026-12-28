#!/usr/bin/python3
"""A logind that only changes lights. Without the file `allow`, it says no."""
import os
import sys
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

lights, times = sys.argv[1:]
DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()


class Session(dbus.service.Object):
    @dbus.service.method("org.freedesktop.login1.Session", in_signature="ssu")
    def SetBrightness(self, subsystem, name, value):
        if not os.path.exists(times):
            raise dbus.DBusException("not allowed", name="org.freedesktop.DBus.Error.AccessDenied")
        with open(times, "a") as f:
            f.write("x\n")
        time.sleep(0.02)
        # The real one is root: what stops the shell does not stop it.
        light = f"{lights}/{subsystem}/{name}/brightness"
        os.chmod(light, 0o644)
        with open(light, "w") as f:
            f.write(str(value))
        os.chmod(light, 0o444)


session = Session(bus, "/org/freedesktop/login1/session/auto")
name = dbus.service.BusName("org.freedesktop.login1", bus)
GLib.MainLoop().run()
