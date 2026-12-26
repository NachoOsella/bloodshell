#!/usr/bin/python3
"""Fake services on both buses. `test.Fake.Run(code)` drives them from the test."""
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
calls = []  # what bloodshell asked us


def sv(d):
    return dbus.Dictionary(d, signature="sv")


class Obj(dbus.service.Object):
    """An object with properties on several interfaces."""

    def __init__(self, bus, path, faces, manager=None):
        super().__init__(bus, path)
        self.path, self.faces, self.manager = path, faces, manager
        if manager:
            manager.children[path] = self
            manager.InterfacesAdded(path, {k: sv(v) for k, v in faces.items()})

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        if iface not in self.faces:
            raise dbus.DBusException("there is no such interface", name="org.freedesktop.DBus.Error.UnknownInterface")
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


# ------------------------------------------------------------------ UPower and power profiles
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
    laptop = upower.add("battery_BAT0", Capacity=D(91.6), Model="BAT", NativePath="BAT0", **base)
    upower.add("line_power_AC", Type=dbus.UInt32(1), Online=False)
    upower.add("mouse_x", Type=dbus.UInt32(5), IsPresent=True, Percentage=D(80.0), Model="MX Master", PowerSupply=False)
    system.request_name(UP)


def start_ppd(name="org.freedesktop.UPower.PowerProfiles"):
    global ppd
    path = "/" + name.replace(".", "/")
    ppd = Obj(system, path, {name: {"ActiveProfile": "balanced", "Profiles": dbus.Array([sv({"Profile": p, "Driver": "x"}) for p in ("power-saver", "balanced", "performance")], signature="a{sv}"),
        "PerformanceDegraded": "lap-detected", "ActiveProfileHolds": dbus.Array([sv({"ApplicationId": "game", "Profile": "performance", "Reason": "Playing"})], signature="a{sv}")}})
    system.request_name(name)


# ------------------------------------------------------------------ media players
MP = "org.mpris.MediaPlayer2"


class Player(Obj):
    def __init__(self, name, **props):
        self.bus = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
        meta = sv({"mpris:trackid": dbus.ObjectPath("/track/1"), "xesam:title": "Naïve ß", "xesam:artist": dbus.Array(["Ann", "Bob"], signature="s"), "xesam:album": "Album", "mpris:artUrl": "file:///x.png", "mpris:length": dbus.Int64(200_000_000)})
        face = dict(PlaybackStatus="Paused", Metadata=meta, Position=dbus.Int64(42_000_000), Rate=D(1), CanGoNext=True, CanGoPrevious=False, CanPlay=True, CanPause=True, CanSeek=True, CanControl=True, Shuffle=False, LoopStatus="None", Volume=D(0.5), MinimumRate=D(0.5), MaximumRate=D(2))
        super().__init__(self.bus, "/org/mpris/MediaPlayer2", {MP: {"Identity": name.title(), "DesktopEntry": name, "CanRaise": True, "CanQuit": False, "CanSetFullscreen": True, "Fullscreen": False}, MP + ".Player": {**face, **props}})
        self.bus.request_name(MP + "." + name)

    @dbus.service.method(MP + ".Player")
    def PlayPause(self):
        calls.append("PlayPause")
        self.put(MP + ".Player", "PlaybackStatus", "Playing" if self.faces[MP + ".Player"]["PlaybackStatus"] == "Paused" else "Paused")

    @dbus.service.method(MP)
    def Raise(self):
        calls.append("Raise")

    @dbus.service.method(MP + ".Player", in_signature="s")
    def OpenUri(self, uri):
        calls.append(("OpenUri", str(uri)))

    @dbus.service.method(MP + ".Player")
    def Previous(self):
        calls.append("Previous")

    @dbus.service.method(MP + ".Player")
    def Next(self):
        calls.append("Next")

    @dbus.service.method(MP + ".Player", in_signature="ox")
    def SetPosition(self, track, at):
        calls.append(("SetPosition", str(track), int(at)))

    @dbus.service.signal(MP + ".Player", signature="x")
    def Seeked(self, at):
        pass


# ------------------------------------------------------------------ BlueZ
BZ = "org.bluez"


class Adapter(Obj):
    @dbus.service.method(BZ + ".Adapter1")
    def StartDiscovery(self):
        self.put(BZ + ".Adapter1", "Discovering", True)

    @dbus.service.method(BZ + ".Adapter1")
    def StopDiscovery(self):
        raise dbus.DBusException("No discovery started", name="org.bluez.Error.Failed")

    @dbus.service.method(BZ + ".Adapter1", in_signature="o")
    def RemoveDevice(self, path):
        bluez.children[path].gone()


class Gadget(Obj):
    @dbus.service.method(BZ + ".Device1")
    def CancelPairing(self):
        self.canceled = True

    @dbus.service.method(BZ + ".Device1", async_callbacks=("ok", "bad"))
    def Pair(self, ok, bad):
        def later():
            if getattr(self, "canceled", False):
                return bad(dbus.DBusException("Authentication Canceled", name="org.bluez.Error.AuthenticationCanceled"))
            self.put(BZ + ".Device1", "Paired", True)
            ok()
        GLib.timeout_add(300, later)

    @dbus.service.method(BZ + ".Device1")
    def Connect(self):
        if "11" in self.path:
            raise dbus.DBusException("br-connection-page-timeout", name="org.bluez.Error.Failed")
        self.put(BZ + ".Device1", "Connected", True)
        self.faces[BZ + ".Battery1"] = {"Percentage": dbus.Byte(70)}
        bluez.InterfacesAdded(self.path, {BZ + ".Battery1": sv(self.faces[BZ + ".Battery1"])})

    @dbus.service.method(BZ + ".Device1")
    def Disconnect(self):
        self.put(BZ + ".Device1", "Connected", False)


def start_bluez():
    global bluez, adapter
    bluez = Manager(system)
    adapter = Adapter(system, "/org/bluez/hci0", {BZ + ".Adapter1": {"Powered": True, "Discovering": False, "Discoverable": False, "Pairable": True, "Alias": "laptop"}}, bluez)
    for mac, name in (("AA_BB", "Auris"), ("11_22", "")):
        address = mac.replace("_", ":")
        props = {"Address": address, "Alias": name or address.replace(":", "-"), "Paired": False, "Connected": False, "Trusted": False, "Blocked": False, "Icon": "audio-headset", "Adapter": dbus.ObjectPath("/org/bluez/hci0")}
        Gadget(system, "/org/bluez/hci0/dev_" + mac, {BZ + ".Device1": props}, bluez)
    system.request_name(BZ)


# ------------------------------------------------------------------ iwd
IW = "net.connman.iwd"


class Station(Obj):
    order = [("/net/connman/iwd/0/3/home", -5500), ("/net/connman/iwd/0/3/cafe", -9000)]

    @dbus.service.method(IW + ".Station", out_signature="a(on)")
    def GetOrderedNetworks(self):
        return dbus.Array([(dbus.ObjectPath(p), dbus.Int16(s)) for p, s in self.order], signature="(on)")

    @dbus.service.method(IW + ".Station", async_callbacks=("ok", "bad"))
    def Scan(self, ok, bad):
        self.put(IW + ".Station", "Scanning", True)

        def later():
            self.put(IW + ".Station", "Scanning", False)
            ok()
        GLib.timeout_add(200, later)

    @dbus.service.method(IW + ".Station")
    def Disconnect(self):
        del self.faces[IW + ".Station"]["ConnectedNetwork"]
        self.PropertiesChanged(IW + ".Station", sv({"State": "disconnected"}), ["ConnectedNetwork"])


class Net(Obj):
    @dbus.service.method(IW + ".Network", async_callbacks=("ok", "bad"))
    def Connect(self, ok, bad):
        def failed(e):
            calls.append(("agent", e.get_dbus_name()))
            GLib.timeout_add(300, lambda: bad(dbus.DBusException("Operation aborted", name=IW + ".Aborted")))

        def got(password):
            calls.append(("password", str(password)))
            self.put(IW + ".Network", "KnownNetwork", dbus.ObjectPath("/net/connman/iwd/known"))
            station.put(IW + ".Station", "ConnectedNetwork", dbus.ObjectPath(self.path))
            station.put(IW + ".Station", "State", "connected")
            ok()
        if not agent:
            return bad(dbus.DBusException("No Agent registered", name=IW + ".NoAgent"))
        system.call_async(agent[0], agent[1], IW + ".Agent", "RequestPassphrase", "o", (asked or self.path,), got, failed)


class Agents(dbus.service.Object):
    @dbus.service.method(IW + ".AgentManager", in_signature="o", sender_keyword="who")
    def RegisterAgent(self, path, who):
        global agent
        agent = (who, path)
        calls.append("agent registered")

    @dbus.service.method(IW + ".AgentManager", in_signature="o")
    def UnregisterAgent(self, path):
        global agent
        agent = None
        calls.append("agent removed")


class Known(Obj):
    @dbus.service.method(IW + ".KnownNetwork")
    def Forget(self):
        calls.append("Forget")


agent = asked = None


def start_iwd():
    global iwd, station
    # BlueZ and iwd publish their objects at "/": each one goes over its own connection.
    global system
    system = dbus.bus.BusConnection(os.environ["DBUS_SYSTEM_BUS_ADDRESS"])
    iwd = Manager(system)
    Agents(system, "/net/connman/iwd")
    station = Station(system, "/net/connman/iwd/0/3", {IW + ".Device": {"Name": "wlan9", "Powered": True, "Mode": "station"}, IW + ".Station": {"State": "disconnected", "Scanning": False}}, iwd)
    for name, kind in (("home", "psk"), ("cafe", "open")):
        Net(system, "/net/connman/iwd/0/3/" + name, {IW + ".Network": {"Name": name, "Type": kind, "Connected": False, "Device": dbus.ObjectPath(station.path)}}, iwd)
    Known(system, "/net/connman/iwd/known", {IW + ".KnownNetwork": {"Name": "home"}}, iwd)
    system.request_name(IW)


# ------------------------------------------------------------------ tray
SNI = "org.kde.StatusNotifierItem"
DM = "com.canonical.dbusmenu"


class Tray(Obj):
    @dbus.service.method(SNI, in_signature="ii")
    def Activate(self, x, y):
        calls.append(("Activate", int(x), int(y)))

    @dbus.service.method(SNI, in_signature="ii")
    def SecondaryActivate(self, x, y):
        calls.append(("SecondaryActivate", int(x), int(y)))

    @dbus.service.method(SNI, in_signature="is")
    def Scroll(self, delta, way):
        calls.append(("Scroll", int(delta), str(way)))

    @dbus.service.signal(SNI)
    def NewIcon(self):
        pass

    @dbus.service.signal(SNI, signature="s")
    def NewStatus(self, status):
        pass


class Menu(dbus.service.Object):
    label = "_Open"

    def item(self, id, props, *children):
        return dbus.Struct((dbus.Int32(id), sv(props), dbus.Array(children, signature="v")), signature="ia{sv}av")

    @dbus.service.method(DM, in_signature="iias", out_signature="u(ia{sv}av)")
    def GetLayout(self, parent, depth, names):
        sub = self.item(3, {"label": "More", "children-display": "submenu"}, self.item(4, {"label": "Mute", "toggle-type": "checkmark", "toggle-state": dbus.Int32(1)}))
        return dbus.UInt32(1), self.item(0, {}, self.item(1, {"label": self.label}), self.item(2, {"type": "separator"}), sub, self.item(5, {"label": "Quit", "enabled": False}))

    @dbus.service.method(DM, in_signature="i", out_signature="b")
    def AboutToShow(self, id):
        return False

    @dbus.service.method(DM, in_signature="isvu")
    def Event(self, id, name, data, time):
        calls.append((str(name), int(id)))

    @dbus.service.signal(DM, signature="ui")
    def LayoutUpdated(self, revision, parent):
        pass


def start_tray(how="path"):
    """An icon on its own connection, so it can be closed as if the program ended."""
    global icon, menu, icon_bus
    icon_bus = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
    icon_bus.set_exit_on_disconnect(False)
    pixels = dbus.Array([dbus.Struct((2, 1, dbus.ByteArray(bytes([255, 10, 20, 30, 128, 40, 50, 60]))), signature="iiay")], signature="(iiay)")
    tip = dbus.Struct(("", dbus.Array([], signature="(iiay)"), "Help", ""), signature="sa(iiay)ss")
    path = "/org/ayatana/x" if how == "path" else "/StatusNotifierItem"
    icon = Tray(icon_bus, path, {SNI: {"Id": "program", "Title": "Program", "Status": "Active", "IconName": "", "IconPixmap": pixels, "ToolTip": tip, "Menu": dbus.ObjectPath("/menu"), "ItemIsMenu": False}})
    menu = Menu(icon_bus, "/menu")
    if how == "name":
        icon_bus.request_name("org.kde.StatusNotifierItem-1-1")
    icon_bus.call_async("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem", "s", (path if how == "path" else "org.kde.StatusNotifierItem-1-1",), None, lambda e: calls.append(str(e)))


class OtherWatcher(Obj):
    """The watcher of another desktop."""

    @dbus.service.method("org.kde.StatusNotifierWatcher", in_signature="s")
    def RegisterStatusNotifierHost(self, name):
        calls.append("host")

    @dbus.service.method("org.kde.StatusNotifierWatcher", in_signature="s")
    def RegisterStatusNotifierItem(self, name):
        pass


def start_rival():
    """Another desktop that already handles the tray and the notifications."""
    global rival
    rival = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
    rival.set_exit_on_disconnect(False)
    w = "org.kde.StatusNotifierWatcher"
    OtherWatcher(rival, "/StatusNotifierWatcher", {w: {"RegisteredStatusNotifierItems": dbus.Array(["org.kde.StatusNotifierItem-1-1"], signature="s")}})
    rival.request_name(w)
    rival.request_name("org.freedesktop.Notifications")
    start_tray("name")


def start_weird():
    """Valid messages with types and values nobody expects."""
    global weird, icon
    weird = Player("weird", Metadata="not a dictionary", Rate="x", Position=dbus.Array([], signature="s"), PlaybackStatus=dbus.Double("nan"))
    icon = Tray(weird.bus, "/i", {SNI: {"IconPixmap": dbus.Array([dbus.Struct((dbus.Int32(-1), dbus.Int32(2**31 - 1), dbus.ByteArray(b"x")), signature="iiay")], signature="(iiay)"), "Menu": "not a path", "ToolTip": dbus.Int32(3), "IconThemePath": "/proc", "IconName": "../../x", "Title": dbus.Byte(7)}})
    call = lambda path, iface, m, sig, args: weird.bus.call_async(iface, path, iface, m, sig, args, None, lambda e: None)
    for args in ("s", ("/i",)), ("i", (3,)), ("", ()), ("s", ("",)), ("s", ("//",)):
        call("/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem", *args)
    huge = dbus.Struct((dbus.Int32(2**31 - 1), dbus.Int32(2**31 - 1), dbus.Int32(-1), True, dbus.Int32(8), dbus.Int32(4), dbus.ByteArray(b"")), signature="iiibiiay")
    call("/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", ("\u0001", dbus.UInt32(2**32 - 1), "", "ë" * 9000, "", ["odd"], {"image-data": huge, "urgency": "high", "resident": dbus.Int32(5)}, -9))
    call("/org/freedesktop/Notifications", "org.freedesktop.Notifications", "CloseNotification", "s", ("x",))


# ------------------------------------------------------------------ polkit and logind
PK = "org.freedesktop.PolicyKit1"
agents = []  # who registered, for which session, in which locale and where
answers = {}  # how each request ended, by cookie


class Authority(dbus.service.Object):
    @dbus.service.method(PK + ".Authority", in_signature="(sa{sv})ss", sender_keyword="who")
    def RegisterAuthenticationAgent(self, subject, locale, path, who):
        if refuse_agent:
            raise dbus.DBusException("An authentication agent already exists for the given subject", name=PK + ".Error.Failed")
        agents.append((str(who), str(subject[0]), str(subject[1]["session-id"]), str(path)))

    @dbus.service.method(PK + ".Authority", in_signature="(sa{sv})s", sender_keyword="who")
    def UnregisterAuthenticationAgent(self, subject, path, who):
        calls.append("polkit agent removed")


class Logind(Obj):
    @dbus.service.method("org.freedesktop.login1.Manager", in_signature="u", out_signature="o")
    def GetUser(self, uid):
        return "/user"


refuse_agent = False


def start_polkit():
    global polkit_bus, authority, logind
    polkit_bus = dbus.bus.BusConnection(os.environ["DBUS_SYSTEM_BUS_ADDRESS"])
    logind = (Logind(polkit_bus, "/org/freedesktop/login1", {}), Obj(polkit_bus, "/user", {"org.freedesktop.login1.User": {"Display": dbus.Struct(("c7", dbus.ObjectPath("/s")), signature="so")}}))
    authority = Authority(polkit_bus, "/org/freedesktop/PolicyKit1/Authority")
    polkit_bus.request_name("org.freedesktop.login1")
    polkit_bus.request_name(PK)


def begin(cookie, uids=(4242, os.getuid()), bus=None):
    who, _, _, path = agents[-1]
    ids = [("unix-group", sv({"gid": dbus.UInt32(0)}))] + [("unix-user", sv({"uid": dbus.UInt32(u)})) for u in uids]
    end = lambda how: lambda *a: answers.__setitem__(cookie, how or a[0].get_dbus_name())
    (bus or polkit_bus).call_async(who, path, PK + ".AuthenticationAgent", "BeginAuthentication", "sssa{ss}sa(sa{sv})", ("org.x.mount", "Permission is needed", "drive", {}, cookie, ids), end("done"), end(None), timeout=60)


def cancel(cookie):
    polkit_bus.call_blocking(agents[-1][0], agents[-1][3], PK + ".AuthenticationAgent", "CancelAuthentication", "s", (cookie,))


# ------------------------------------------------------------------ driven from the test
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
    print("ready", flush=True)
    GLib.MainLoop().run()
    sys.exit(0)
