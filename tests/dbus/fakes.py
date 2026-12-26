#!/usr/bin/python3
"""Servicios falsos de los dos buses. `test.Fake.Run(código)` los maneja desde la prueba."""
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

PROPS = "org.freedesktop.DBus.Properties"
OM = "org.freedesktop.DBus.ObjectManager"
DBusGMainLoop(set_as_default=True)
system = dbus.bus.BusConnection(os.environ["DBUS_SYSTEM_BUS_ADDRESS"])
session = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
calls = []  # lo que nos pidió bloodshell


def sv(d):
    return dbus.Dictionary(d, signature="sv")


class Obj(dbus.service.Object):
    """Un objeto con propiedades en varias interfaces."""

    def __init__(self, bus, path, faces, manager=None):
        super().__init__(bus, path)
        self.path, self.faces, self.manager = path, faces, manager
        if manager:
            manager.children[path] = self
            manager.InterfacesAdded(path, {k: sv(v) for k, v in faces.items()})

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        if iface not in self.faces:
            raise dbus.DBusException("no hay esa interfaz", name="org.freedesktop.DBus.Error.UnknownInterface")
        return sv(self.faces[iface])

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        return self.faces[iface][name]

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, iface, name, value):
        calls.append(("Set", self.path, name, value))
        self.put(iface, name, value)

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, gone):
        pass

    def put(self, iface, name, value):
        self.faces[iface][name] = value
        self.PropertiesChanged(iface, sv({name: value}), [])

    def gone(self):
        self.remove_from_connection()
        if self.manager:
            del self.manager.children[self.path]
            self.manager.InterfacesRemoved(self.path, list(self.faces))


class Manager(dbus.service.Object):
    def __init__(self, bus, path="/"):
        self.children = {}
        super().__init__(bus, path)

    @dbus.service.method(OM, out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return dbus.Dictionary({p: dbus.Dictionary({k: sv(v) for k, v in o.faces.items()}, signature="sa{sv}") for p, o in self.children.items()}, signature="oa{sa{sv}}")

    @dbus.service.signal(OM, signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, faces):
        pass

    @dbus.service.signal(OM, signature="oas")
    def InterfacesRemoved(self, path, faces):
        pass


# ------------------------------------------------------------------ UPower y perfiles de energía
UP = "org.freedesktop.UPower"
D = dbus.Double


class UPower(Obj):
    devices = {}

    @dbus.service.method(UP, out_signature="ao")
    def EnumerateDevices(self):
        return dbus.Array(list(self.devices), signature="o")

    @dbus.service.signal(UP, signature="o")
    def DeviceAdded(self, path):
        pass

    @dbus.service.signal(UP, signature="o")
    def DeviceRemoved(self, path):
        pass

    def add(self, name, **props):
        path = "/org/freedesktop/UPower/devices/" + name
        self.devices[path] = Obj(system, path, {UP + ".Device": props})
        self.DeviceAdded(path)
        return self.devices[path]


def start_upower():
    global upower, display, laptop
    upower = UPower(system, "/org/freedesktop/UPower", {UP: {"OnBattery": True}})
    base = dict(Type=dbus.UInt32(2), PowerSupply=True, IsPresent=True, State=dbus.UInt32(2), Percentage=D(57.4), TimeToEmpty=dbus.Int64(7200), TimeToFull=dbus.Int64(0), EnergyRate=D(8.5), Energy=D(30.0), EnergyFull=D(52.0))
    display = Obj(system, "/org/freedesktop/UPower/devices/DisplayDevice", {UP + ".Device": base})
    laptop = upower.add("battery_BAT0", Capacity=D(91.6), Model="BAT", **base)
    upower.add("line_power_AC", Type=dbus.UInt32(1), Online=False)
    upower.add("mouse_x", Type=dbus.UInt32(5), IsPresent=True, Percentage=D(80.0), Model="MX Master", PowerSupply=False)
    system.request_name(UP)


def start_ppd(name="org.freedesktop.UPower.PowerProfiles"):
    global ppd
    path = "/" + name.replace(".", "/")
    ppd = Obj(system, path, {name: {"ActiveProfile": "balanced", "Profiles": dbus.Array([sv({"Profile": p, "Driver": "x"}) for p in ("power-saver", "balanced", "performance")], signature="a{sv}")}})
    system.request_name(name)


# ------------------------------------------------------------------ reproductores
MP = "org.mpris.MediaPlayer2"


class Player(Obj):
    def __init__(self, name, **props):
        self.bus = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
        meta = sv({"mpris:trackid": dbus.ObjectPath("/pista/1"), "xesam:title": "Canción ñ", "xesam:artist": dbus.Array(["Ana", "Beto"], signature="s"), "xesam:album": "Disco", "mpris:artUrl": "file:///x.png", "mpris:length": dbus.Int64(200_000_000)})
        face = dict(PlaybackStatus="Paused", Metadata=meta, Position=dbus.Int64(42_000_000), Rate=D(1), CanGoNext=True, CanGoPrevious=False, CanPlay=True, CanPause=True, CanSeek=True, CanControl=True, Shuffle=False, LoopStatus="None")
        super().__init__(self.bus, "/org/mpris/MediaPlayer2", {MP: {"Identity": name.title(), "DesktopEntry": name}, MP + ".Player": {**face, **props}})
        self.bus.request_name(MP + "." + name)

    @dbus.service.method(MP + ".Player")
    def PlayPause(self):
        calls.append("PlayPause")
        self.put(MP + ".Player", "PlaybackStatus", "Playing" if self.faces[MP + ".Player"]["PlaybackStatus"] == "Paused" else "Paused")

    @dbus.service.method(MP + ".Player")
    def Next(self):
        calls.append("Next")

    @dbus.service.method(MP + ".Player", in_signature="ox")
    def SetPosition(self, track, at):
        calls.append(("SetPosition", str(track), int(at)))

    @dbus.service.signal(MP + ".Player", signature="x")
    def Seeked(self, at):
        pass


# ------------------------------------------------------------------ manejo desde la prueba
class Fake(dbus.service.Object):
    @dbus.service.method("test.Fake", in_signature="s", out_signature="s")
    def Run(self, code):
        try:
            return repr(eval(code, globals()))
        except SyntaxError:
            exec(code, globals())
            return ""


for bus in (system, session):
    Fake(bus, "/fake")
    bus.request_name("test.Fake")
if __name__ == "__main__":
    print("listo", flush=True)
    GLib.MainLoop().run()
sys.exit(0)
