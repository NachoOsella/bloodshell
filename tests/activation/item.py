#!/usr/bin/python3
"""An icon of the tray that writes down what it is asked, in the file it is given."""
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
SNI = "org.kde.StatusNotifierItem"


def note(*what):
    with open(sys.argv[1], "a") as f:
        print(*what, file=f)


class Item(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return dbus.Dictionary({"Id": "it", "Title": "it", "Status": "Active", "IconName": "it"}, signature="sv")

    @dbus.service.method(SNI, in_signature="s")
    def ProvideXdgActivationToken(self, text):
        note("token" if len(text) > 8 else "bad token")

    @dbus.service.method(SNI, in_signature="ii")
    def Activate(self, x, y):
        note("activate")


item = Item(bus, "/StatusNotifierItem")
bus.get_object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher").RegisterStatusNotifierItem(bus.get_unique_name(), dbus_interface="org.kde.StatusNotifierWatcher")
GLib.MainLoop().run()
