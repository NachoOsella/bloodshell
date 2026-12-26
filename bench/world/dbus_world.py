#!/usr/bin/python3
"""The D-Bus programs of the fake world, on top of the ones in tests/dbus/fakes.py. `test.Fake.Run`
on the session bus runs code here: that way a scenario can change the battery or play music."""
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get("WORLD_FAKES", f"{here}/../../tests/dbus"))
import dbus.service  # noqa: E402
import fakes as f  # noqa: E402
from fakes import D, GLib, dbus, sv  # noqa: E402


class UPower(f.UPower):
    @dbus.service.method(f.UP, out_signature="o")
    def GetDisplayDevice(self):
        return f.display.path


f.UPower = UPower
f.start_upower()
# Quickshell does not take a battery as ready until it has all its properties.
blank = dict(Type=dbus.UInt32(0), PowerSupply=False, IsPresent=False, State=dbus.UInt32(0), Percentage=D(0), TimeToEmpty=dbus.Int64(0), TimeToFull=dbus.Int64(0),
             EnergyRate=D(0), Energy=D(0), EnergyFull=D(0), Capacity=D(0), IconName="", NativePath="", Model="")
for o in [f.display, *f.upower.devices.values()]:
    o.faces[f.UP + ".Device"] = {**blank, **o.faces[f.UP + ".Device"], "NativePath": o.path.rsplit("/", 1)[1]}
for o in (f.display, f.laptop):
    for k, v in dict(Percentage=D(78.0), TimeToEmpty=dbus.Int64(11520), EnergyRate=D(7.4), Energy=D(42.0), EnergyFull=D(54.0), Capacity=D(94.0)).items():
        o.faces[f.UP + ".Device"][k] = v
f.start_ppd()
f.ppd.faces["org.freedesktop.UPower.PowerProfiles"]["ActiveProfile"] = "power-saver"

f.start_bluez()
for path, name, icon, paired, connected, battery in (
    ("AA_BB", "WH-1000XM4", "audio-headset", True, True, 80),
    ("11_22", "Keychron K2", "input-keyboard", True, False, 0),
):
    o = f.bluez.children["/org/bluez/hci0/dev_" + path]
    o.faces[f.BZ + ".Device1"].update(Alias=name, Name=name, Icon=icon, Paired=paired, Bonded=paired, Connected=connected, Trusted=paired)
    if battery:
        o.faces[f.BZ + ".Battery1"] = {"Percentage": dbus.Byte(battery)}

f.Station.order = [("/net/connman/iwd/0/3/home", -5000), ("/net/connman/iwd/0/3/cafe", -7300)]
f.start_iwd()
for o in f.iwd.children.values():
    net = o.faces.get(f.IW + ".Network")
    if net:
        net["Name"] = {"home": "Home 5G", "cafe": "Open cafe"}[net["Name"]]
        if net["Name"] == "Home 5G":
            net.update(Connected=True, KnownNetwork=dbus.ObjectPath("/net/connman/iwd/known"))
f.station.faces[f.IW + ".Station"].update(State="connected", ConnectedNetwork=dbus.ObjectPath("/net/connman/iwd/0/3/home"))

length = 215_000_000
meta = sv({"mpris:trackid": dbus.ObjectPath("/track/1"), "xesam:title": "Stormy night", "xesam:artist": dbus.Array(["The Wanderers"], signature="s"),
           "xesam:album": "The road ahead", "mpris:length": dbus.Int64(length), "mpris:artUrl": os.environ.get("WORLD_COVER", "")})
player = f.Player("spotify", Metadata=meta, PlaybackStatus="Paused", Position=dbus.Int64(60_000_000), CanGoPrevious=True)

open(os.environ["XDG_RUNTIME_DIR"] + "/dbus.ready", "w").close()
# The fakes run in their own module, so this is kept there too.
f.__dict__["player"] = player
GLib.MainLoop().run()
