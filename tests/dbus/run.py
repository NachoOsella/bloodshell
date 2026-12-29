#!/usr/bin/python3
"""Tests the D-Bus services end to end, on private buses and with fake programs on the other side.
Run it with tests/dbus/run.sh."""
import json
import os
import random
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
BIN = os.path.join(HERE, "../../build/bloodshell")
tmp = tempfile.mkdtemp(prefix="bs-dbus.")
started = []
failures = 0


def bus(kind):
    """Its own dbus-daemon, without touching the session or the system one."""
    path = f"{tmp}/{kind}"
    conf = f"{tmp}/{kind}.conf"
    with open(conf, "w") as f:
        f.write(f"""<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>{'system' if kind == 'system' else 'session'}</type><listen>unix:path={path}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
    p = subprocess.Popen(["dbus-daemon", "--nofork", "--config-file", conf])
    started.append(p)
    wait(lambda: os.path.exists(path), "bus startup")
    return "unix:path=" + path, p


def wait(cond, what, seconds=5):
    end = time.time() + seconds
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.02)
    raise SystemExit(f"timed out: {what}")


def sh(*args, ok=True):
    r = subprocess.run(args, capture_output=True, text=True, timeout=20)
    if ok and r.returncode:
        raise SystemExit(f"failed {args}: {r.stdout}{r.stderr}")
    return r.stdout.strip()


def ipc(*args):
    return sh(BIN, "ipc", "call", "t", *args)


def get(service, field):
    return json.loads(ipc("get", service, field).replace("nil", "null"))


def fake(code, which="system"):
    out = sh("gdbus", "call", "--address", os.environ[f"DBUS_{which.upper()}_BUS_ADDRESS"], "--dest", "test.Fake", "--object-path", "/fake", "--method", "test.Fake.Run", "--", code)
    return eval(out)[0]


def check(what, get_value, want, seconds=4):
    """Waits until the value is the wanted one: `want` is the value, or a function that checks it."""
    global failures
    end = time.time() + seconds
    value = None
    while time.time() < end:
        value = get_value()
        if want(value) if callable(want) else value == want:
            print(f"  ok    {what}")
            return value
        time.sleep(0.03)
    failures += 1
    print(f"  FAIL  {what}: {value!r}" + ("" if callable(want) else f", expected {want!r}"))
    return value


def field(what, service, name, want, **kw):
    return check(what, lambda: get(service, name), want, **kw)


def test_battery():
    fake("start_upower()")
    field("battery present", "battery", "available", True)
    field("rounded percentage", "battery", "percent", 57)
    field("internal battery health", "battery", "health", 92)
    field("peripherals without the charger or the battery", "battery", "devices", [{"name": "MX Master", "percent": 80, "kind": "mouse", "state": "unknown"}])
    want = dict(name="BAT0", model="BAT", percent=57, state="discharging", health=92, rate=8.5, energy=30, capacity=52, to_full=0, to_empty=7200)
    field("each battery", "battery", "batteries", [want])
    fake("display.put(UP + '.Device', 'State', dbus.UInt32(1)); upower.put(UP, 'OnBattery', False)")
    field("charging", "battery", "charging", True)
    field("plugged in", "battery", "plugged", True)
    fake("system.release_name(UP)")
    field("UPower goes away", "battery", "available", False)
    fake("system.request_name(UP)")
    field("UPower comes back", "battery", "percent", 57)


def test_power():
    fake("start_ppd('net.hadess.PowerProfiles')")
    field("profiles under the old name", "power", "profiles", ["power-saver", "balanced", "performance"])
    field("why it does not give its best", "power", "degraded", "lap-detected")
    field("who asked for a profile", "power", "holds", [{"app": "game", "profile": "performance", "reason": "Playing"}])
    ipc("call", "power", "set_profile", "performance")
    field("changes the profile", "power", "profile", "performance")
    fake("ppd.put('net.hadess.PowerProfiles', 'ActiveProfile', 'power-saver')")
    field("another program changes it", "power", "profile", "power-saver")


def test_media():
    fake("p = Player('one'); q = Player('two.instance7', PlaybackStatus='Playing')", "session")
    list_ = field("two players", "media", "players", lambda v: len(v) == 2)
    one = next(p for p in list_ if p["id"] == "one")
    want = dict(name="org.mpris.MediaPlayer2.one", identity="One", title="Naïve ß", artist="Ann, Bob", album="Album", length=200, status="Paused", position=42, loop="None", can_next=True, can_previous=False)
    check("track data", lambda: {k: one[k] for k in want}, want)
    one = lambda k: next(p for p in get("media", "players") if p["id"] == "one")[k]
    ipc("call", "media", "play_pause", "one")
    check("starts playing", lambda: one("status"), "Playing")
    ipc("call", "media", "seek", "one", "#90.5")
    check("seeks", lambda: fake("calls[-1]", "session"), "('SetPosition', '/track/1', 90500000)")
    fake("p.Seeked(dbus.Int64(7000000))", "session")
    check("notifies the seek", lambda: one("position"), 7)
    ipc("call", "media", "set_loop", "one", "Track")
    check("repeats", lambda: one("loop"), "Track")
    ipc("call", "media", "set_volume", "one", "#0.75")
    check("its volume", lambda: (one("volume"), one("can_volume")), (0.75, True))
    ipc("call", "media", "set_rate", "one", "#1.5")
    check("its speed", lambda: (one("rate"), one("min_rate"), one("max_rate")), (1.5, 0.5, 2))
    ipc("call", "media", "set_fullscreen", "one", "?true")
    check("full screen", lambda: (one("fullscreen"), one("can_fullscreen"), one("can_quit")), (True, True, False))
    ipc("call", "media", "open", "one", "file:///song.ogg")
    ipc("call", "media", "raise", "one")
    check("opens an address and shows its window", lambda: fake("calls[-2:]", "session"), "[('OpenUri', 'file:///song.ogg'), 'Raise']")
    ipc("metadata", "one")
    check("everything it says", lambda: (lambda m: (m["xesam:artist"], m["mpris:length"]))(json.loads(ipc("answer"))), (["Ann", "Bob"], 200_000_000))
    fake("p.bus.close(); q.bus.close()", "session")
    field("they close", "media", "players", [])


NOTIFY = ["--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications."]


def notes(method, *args, ok=True):
    return sh("gdbus", "call", "--session", *NOTIFY[:-1], NOTIFY[-1] + method, "--", *args, ok=ok)


def test_notifications():
    field("owns the name", "notifications", "available", True)
    check("introduces itself", lambda: sh("busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "GetServerInformation"), 'ssss "bloodshell" "bloodshell" "0.1" "1.2"')
    check("describes itself", lambda: "ActionInvoked" in sh("gdbus", "introspect", "--session", *NOTIFY[:4]), True)
    log = open(f"{tmp}/signals", "w+")
    monitor = subprocess.Popen(["gdbus", "monitor", "--session", "--dest", "org.freedesktop.Notifications"], stdout=log)
    started.append(monitor)
    time.sleep(0.3)
    ipc("events")
    pixels = "<(int32 2, int32 1, int32 8, true, int32 8, int32 4, [byte 1, 2, 3, 4, 5, 6, 7, 8])>"
    check("first notification", lambda: notes("Notify", "app", "0", "mail", "Title", "<b>body</b>", "['default', 'Open', 'no', 'No']", "{'urgency': <byte 2>, 'image-data': " + pixels + ", 'desktop-entry': <'org.x'>}", "5000"), "(uint32 1,)")
    note = get("notifications", "list")[0]
    want = dict(id=1, app="app", icon="mail", desktop_entry="org.x", summary="Title", body="<b>body</b>", urgency=2, timeout=5000, actions=[{"id": "default", "label": "Open"}, {"id": "no", "label": "No"}], resident=False)
    check("notification data", lambda: {k: note[k] for k in want}, want)
    check("own image", lambda: note["image"], "mem:note-1-1")
    check("replaces", lambda: notes("Notify", "app", "1", "", "Another", "", "[]", "{'resident': <true>}", "-1"), "(uint32 1,)")
    field("still one", "notifications", "list", lambda v: len(v) == 1 and v[0]["summary"] == "Another" and v[0]["image"] == "")
    check("events", lambda: ipc("events"), '[["notifications","added",1],["notifications","updated",1]]')
    notes("Notify", "app", "0", "", "Two", "", "['default', 'Open']", "{}", "0")
    ipc("call", "notifications", "invoke", "#2", "default")
    ipc("call", "notifications", "expire", "#1")
    notes("Notify", "app", "0", "", "Three", "", "[]", "{}", "0")
    notes("CloseNotification", "3")
    signals = lambda: [l.split("Notifications.", 1)[1] for l in open(log.name) if "Notifications.N" in l or "Notifications.A" in l]
    check("notifies the program", signals, ["ActionInvoked (uint32 2, 'default')\n", "NotificationClosed (uint32 2, uint32 2)\n", "NotificationClosed (uint32 1, uint32 1)\n", "NotificationClosed (uint32 3, uint32 3)\n"])
    field("empty list", "notifications", "list", [])
    heard = ipc("events")
    check("and the config, with the reason", lambda: [heard.count(f"\"{why}\"") for why in ("dismissed", "expired", "closed")], [1, 1, 4])
    check("announces what the config supports", lambda: "inline-reply" in notes("GetCapabilities"), True)
    notes("Notify", "chat", "0", "", "Ann", "Hi", "['inline-reply', 'Reply', 'ok', 'OK']", "{'x-kde-reply-placeholder-text': <'Write...'>, 'action-icons': <true>, 'sound-name': <'message'>}", "0")
    note = get("notifications", "list")[0]
    want = dict(can_reply=True, placeholder="Write...", action_icons=True, hints={"sound-name": "message"}, actions=[{"id": "ok", "label": "OK"}])
    check("one that accepts an answer", lambda: {k: note[k] for k in want}, want)
    ipc("events")
    ipc("call", "notifications", "reply", f"#{note['id']}", "Hello ß")
    check("the answer arrives", lambda: signals()[-2:], ["NotificationReplied (uint32 4, 'Hello ß')\n", "NotificationClosed (uint32 4, uint32 2)\n"])
    check("and it closes", lambda: ipc("events"), '[["notifications","closed",4,"dismissed"]]')
    check("rejects what does not exist", lambda: "UnknownMethod" in subprocess.run(["gdbus", "call", "--session", *NOTIFY[:-1], NOTIFY[-1] + "Nothing"], capture_output=True, text=True).stderr, True)
    r = subprocess.run(["busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "s", "x"], capture_output=True, text=True)
    check("rejects arguments of another type", lambda: r.returncode != 0 and "susssasa{sv}i" in r.stderr, True)


def test_bluetooth():
    fake("start_bluez()")
    devices = lambda: {d["name"] or d["address"]: d for d in get("bluetooth", "devices")}
    field("adapter on", "bluetooth", "enabled", True)
    check("devices", lambda: sorted(devices()), ["11:22", "Auris"])
    ear, dull = devices()["Auris"]["id"], devices()["11:22"]["id"]
    ipc("call", "bluetooth", "pair", ear)
    check("pairing", lambda: devices()["Auris"]["pairing"], True)
    check("paired", lambda: (devices()["Auris"]["pairing"], devices()["Auris"]["paired"]), (False, True))
    ipc("call", "bluetooth", "pair", dull)
    ipc("call", "bluetooth", "cancel_pair", dull)
    check("canceled", lambda: (devices()["11:22"]["pairing"], devices()["11:22"]["paired"]), (False, False))
    ipc("call", "bluetooth", "set_trusted", ear, "?true")
    ipc("call", "bluetooth", "set_blocked", ear, "?true")
    check("trusted and blocked", lambda: (devices()["Auris"]["trusted"], devices()["Auris"]["blocked"]), (True, True))
    ipc("call", "bluetooth", "rename", ear, "Ears")
    check("renamed", lambda: "Ears" in devices(), True)
    ipc("call", "bluetooth", "rename", ear, "Auris")
    ipc("call", "bluetooth", "set_discoverable", "?true")
    ipc("call", "bluetooth", "set_pairable", "?false")
    check("the adapter", lambda: [get("bluetooth", k) for k in ("name", "discoverable", "pairable")], ["laptop", True, False])
    ipc("call", "bluetooth", "connect", ear)
    check("connected, with battery", lambda: (devices()["Auris"]["connected"], devices()["Auris"].get("battery")), (True, 70))
    ipc("events")
    ipc("call", "bluetooth", "connect", dull)
    check("connect error", lambda: ipc("events"), '[["bluetooth","error","br-connection-page-timeout","' + dull + '"]]')
    ipc("call", "bluetooth", "scan", "?true")
    field("scanning", "bluetooth", "discovering", True)
    ipc("call", "bluetooth", "forget", dull)
    check("forgotten", lambda: sorted(devices()), ["Auris"])
    fake("plug('hci1', 'dongle')")
    field("another adapter", "bluetooth", "adapters", lambda v: [(a["name"], a["used"], a["address"]) for a in v] == [("laptop", True, "00:1A"), ("dongle", False, "00:1B")])
    dongle = get("bluetooth", "adapters")[1]["id"]
    ipc("call", "bluetooth", "use", dongle)
    check("the chosen one is the one that counts", lambda: (get("bluetooth", "name"), sorted(devices())), ("dongle", ["Mouse"]))
    ipc("call", "bluetooth", "set_enabled", "?false")
    check("and the one that is changed", lambda: [a["enabled"] for a in get("bluetooth", "adapters")], [True, False])
    fake("bluez.children['/org/bluez/hci1'].gone()")
    field("unplugged, it goes back to the first one", "bluetooth", "name", "laptop")
    ipc("call", "bluetooth", "set_enabled", "?false")
    field("off", "bluetooth", "enabled", False)


def test_pairing():
    fake("'bluez' in globals() or start_bluez()")
    field("the device is there", "bluetooth", "devices", lambda v: "Auris" in [d["name"] for d in v])
    check("nobody asked to be the agent", lambda: fake("pairer.agent"), "None")
    ipc("agent")
    check("registered", lambda: eval(fake("calls[-2:]")), [("RegisterAgent", "KeyboardDisplay"), "RequestDefaultAgent"])
    ear, dull = "/org/bluez/hci0/dev_AA_BB", "/org/bluez/hci0/dev_11_22"
    request = lambda: get("bluetooth", "request")
    seen = lambda *keys: lambda: request() and [request()[k] for k in keys]
    last = lambda: eval(fake("pairer.answers[-1:]"))
    check("nothing to answer", request, None)

    fake(f"pairer.ask('RequestConfirmation', dbus.ObjectPath('{ear}'), dbus.UInt32(42))")
    check("compares a number, with its six digits", seen("kind", "name", "code", "device"), ["confirm", "Auris", "000042", ear])
    ipc("call", "bluetooth", "answer")
    check("confirmed", last, [["RequestConfirmation"]])
    check("and gone", request, None)

    fake(f"pairer.ask('RequestPinCode', dbus.ObjectPath('{ear}'))")
    check("asks for a PIN", seen("kind"), ["pin"])
    ipc("events")
    ipc("call", "bluetooth", "answer", "x" * 17)
    check("one that is too long is not sent", lambda: (ipc("events"), seen("kind")()), (f'[["bluetooth","error","a PIN has from 1 to 16 characters","{ear}"]]', ["pin"]))
    ipc("call", "bluetooth", "answer", "0000")
    check("the PIN", last, [["RequestPinCode", "0000"]])

    fake(f"pairer.ask('RequestPasskey', dbus.ObjectPath('{ear}'))")
    check("asks for a number", seen("kind"), ["passkey"])
    ipc("call", "bluetooth", "answer", "12a")
    check("letters are not a number", lambda: "up to 6 digits" in ipc("events") and seen("kind")(), ["passkey"])
    ipc("call", "bluetooth", "answer", "001234")
    check("the number", last, [["RequestPasskey", "1234"]])

    fake(f"pairer.ask('RequestAuthorization', dbus.ObjectPath('{dull}'))")
    check("one wants to pair", seen("kind"), ["pair"])
    ipc("call", "bluetooth", "refuse")
    check("refused", last, [["RequestAuthorization", "org.bluez.Error.Rejected"]])
    fake(f"pairer.ask('AuthorizeService', dbus.ObjectPath('{ear}'), '0000110d')")
    check("a service", seen("kind", "service"), ["service", "0000110d"])
    fake("pairer.ask('Cancel')")
    check("BlueZ stops waiting", request, None)
    check("and both calls have an answer", lambda: eval(fake("sorted(pairer.answers[-2:])")), [["AuthorizeService", "org.bluez.Error.Canceled"], ["Cancel"]])

    show = lambda n: fake(f"pairer.ask('DisplayPasskey', dbus.ObjectPath('{ear}'), dbus.UInt32(7), dbus.UInt16({n}))")
    show(0)
    check("shows a code", seen("kind", "code", "entered"), ["show", "000007", 0])
    number = request()["id"]
    show(3)
    check("the same one, as it is typed", seen("id", "entered"), [number, 3])
    check("showing it does not keep BlueZ waiting", last, [["DisplayPasskey"]])
    fake(f"bluez.children['{ear}'].put(BZ + '.Device1', 'Paired', True)")
    check("paired, it goes away", request, None)

    r = subprocess.run(["gdbus", "call", "--address", os.environ["DBUS_SYSTEM_BUS_ADDRESS"], "--dest", eval(fake("str(pairer.agent[0])")), "--object-path", "/bloodshell/bluetooth_agent", "--method", "org.bluez.Agent1.RequestPinCode", ear], capture_output=True, text=True)
    check("only BlueZ can ask", lambda: ("AccessDenied" in r.stderr, request()), (True, None))
    ipc("agent", "stop")
    check("nobody reads it: no longer the agent", lambda: fake("pairer.agent"), "None")


def test_network():
    fake("start_iwd()")
    nets = field("networks by signal", "network", "networks", lambda v: [n["name"] for n in v] == ["home", "cafe"])
    check("signal", lambda: [round(n["strength"], 2) for n in nets], [0.9, 0.2])
    home = nets[0]["path"]
    ipc("call", "network", "connect", home, "secret passphrase")
    field("connected", "network", "ssid", "home")
    field("finishes the request", "network", "busy", False)
    check("the agent lives just long enough", lambda: fake("calls[-3:]"), "['agent registered', ('password', 'secret passphrase'), 'agent removed']")
    field("becomes known", "network", "networks", lambda v: v[0]["known"] and v[0]["connected"])
    ipc("call", "network", "disconnect")
    field("disconnected", "network", "wifi_connected", False)
    field("no requests", "network", "busy", False)
    ipc("events")
    fake("asked = dbus.ObjectPath('/other')")
    ipc("call", "network", "connect", home, "secret passphrase")
    ipc("call", "network", "scan")
    errors = []
    check("errors", lambda: errors.extend(e[2] for e in json.loads(ipc("events"))) or sorted(errors), ["A Wi-Fi operation is already in progress", "Operation aborted"])
    check("does not hand over the password of another network", lambda: fake("calls[-2]"), "('agent', 'net.connman.iwd.Agent.Error.Canceled')")
    ipc("call", "network", "scan")
    field("scanning", "network", "scanning", True)
    field("finishes scanning", "network", "busy", False)
    ipc("call", "network", "forget", home)
    check("forgets", lambda: "Forget" in fake("calls"), True)
    field("no requests", "network", "busy", False)
    ipc("call", "network", "set_enabled", "?false")
    field("off", "network", "enabled", False)
    if get("network", "gateway"):
        field("measures traffic", "network", "down_history", lambda v: len(v) > 0, seconds=6)


def test_nm():
    """NetworkManager, with iwd running underneath, as when it uses it."""
    field("without it, nothing is known", "network", "connectivity", "unknown")
    fake("start_nm()")
    nets = lambda: {n["name"]: n for n in get("network", "networks")}
    field("it takes over: one per name, by signal", "network", "networks", lambda v: [(n["name"], n["type"], round(n["strength"], 2)) for n in v] == [("house", "psk", 0.9), ("Café ß", "open", 0.4), ("work", "8021x", 0.3)])
    field("what is on the other side", "network", "connectivity", "full")
    house = nets()["house"]["path"]
    ipc("events")
    ipc("call", "network", "connect", house, "bad password")
    field("connecting", "network", "state", "connecting")
    check("says that the password is wrong", lambda: [e[2] for e in json.loads(ipc("events"))], ["Wrong password"])
    check("and does not keep it", lambda: (fake("calls[-1]"), nets()["house"]["known"]), ("'Delete'", False))
    ipc("call", "network", "connect", house, "right password")
    field("connected", "network", "ssid", "house")
    field("finishes the request", "network", "busy", False)
    check("saved", lambda: (nets()["house"]["known"], nets()["house"]["connected"]), (True, True))
    ipc("call", "network", "disconnect")
    field("disconnected", "network", "wifi_connected", False)
    field("no requests", "network", "busy", False)
    ipc("call", "network", "connect", house)
    field("the saved one does not need a password", "network", "ssid", "house")
    field("no requests", "network", "busy", False)
    ipc("call", "network", "connect", house, "another one")
    check("a saved one with a new password", lambda: fake("calls[-1]"), "('psk', 'another one')")
    check("it fails, but what was saved stays", lambda: (get("network", "busy"), nets()["house"]["known"], [e[2] for e in json.loads(ipc("events"))]), lambda v: v[:2] == (False, True))
    ipc("call", "network", "connect", nets()["Café ß"]["path"])
    field("an open one", "network", "ssid", "Café ß")
    field("no requests", "network", "busy", False)
    ipc("call", "network", "scan")
    field("scanning", "network", "scanning", True)
    field("finishes scanning", "network", "scanning", False)
    ipc("call", "network", "forget", house)
    check("forgets", lambda: nets()["house"]["known"], False)
    field("no requests", "network", "busy", False)
    ipc("call", "network", "set_enabled", "?false")
    field("off", "network", "enabled", False)
    fake("nm_bus.release_name(NM)")
    field("if it leaves, iwd is back", "network", "networks", lambda v: [n["name"] for n in v] != ["house", "Café ß", "work"])
    field("and nothing is known again", "network", "connectivity", "unknown")


def test_tray():
    fake("start_tray('path')", "session")
    items = field("icon by path", "tray", "items", lambda v: len(v) == 1)
    one = items[0]
    check("icon data", lambda: (one["title"], one["tooltip"], one["menu"], one["icon"][:9]), ("Program", "Help", True, "mem:tray-"))
    check("the watcher publishes it", lambda: one["id"] in sh("busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "get-property", "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems"), True)
    ipc("call", "tray", "activate", one["id"], "#10", "#20")
    ipc("call", "tray", "scroll", one["id"], "#1")
    check("click and wheel", lambda: fake("calls[-2:]", "session"), "[('Activate', 10, 20), ('Scroll', -120, 'vertical')]")
    fake("icon.faces[SNI].update(Status='NeedsAttention', AttentionIconName='alert'); icon.NewStatus('NeedsAttention')", "session")
    field("asks for attention", "tray", "items", lambda v: v[0]["status"] == "NeedsAttention" and v[0]["icon"] == "alert")
    ipc("call", "tray", "open_menu", one["id"])
    menus = field("opens the menu", "tray", "menus", lambda v: v)
    tree = menus[one["id"]]["children"]
    check("menu tree", lambda: ([c["label"] for c in tree], tree[1]["separator"], tree[2]["children"][0]["checked"], tree[3]["enabled"]), (["Open", "", "More", "Quit"], True, True, False))
    fake("menu.label = 'Close'; menu.LayoutUpdated(2, 0)", "session")
    field("changes while open", "tray", "menus", lambda v: v[one["id"]]["children"][0]["label"] == "Close")
    ipc("call", "tray", "menu_click", one["id"], "#1")
    ipc("call", "tray", "close_menu", one["id"])
    check("menu events", lambda: fake("calls[-3:]", "session"), "[('opened', 0), ('clicked', 1), ('closed', 0)]")
    field("menu closed", "tray", "menus", [])
    fake("icon_bus.close()", "session")
    field("the program ended", "tray", "items", [])
    fake("start_tray('name')", "session")
    field("icon by name", "tray", "items", lambda v: [i["id"] for i in v] == ["org.kde.StatusNotifierItem-1-1/StatusNotifierItem"])
    fake("icon_bus.close()", "session")
    field("empties", "tray", "items", [])


def test_queue():
    """When starting, another desktop was already there: nothing is taken from it, and when it leaves its place is taken."""
    items = lambda v: [i["id"] for i in v] == ["org.kde.StatusNotifierItem-1-1/StatusNotifierItem"]
    field("uses the other watcher's list", "tray", "items", items)
    check("registers as host", lambda: fake("calls", "session"), "['host']")
    field("does not take the notifications", "notifications", "available", False)
    fake("rival.close()", "session")
    field("it left: it handles the notifications", "notifications", "available", True)
    field("it left: it keeps the icons", "tray", "items", items)
    fake("icon_bus.close()", "session")
    field("empties", "tray", "items", [])


def test_weird():
    fake("start_weird()", "session")
    field("weird player", "media", "players", lambda v: len(v) == 1 and v[0]["title"] == "")
    field("weird icon", "tray", "items", lambda v: len(v) == 1 and not v[0]["menu"])
    field("weird notification", "notifications", "list", lambda v: len(v) == 1 and v[0]["image"] == "" and len(v[0]["summary"].encode()) < 8300)
    for args in (["media", "seek", "weird", "#1e300"], ["tray", "scroll", get("tray", "items")[0]["id"], "#1e300"], ["tray", "open_menu", "x"], ["notifications", "invoke", "#-1", "x"], ["network", "connect"], ["bluetooth", "pair"]):
        ipc("call", *args)
    fake("weird.bus.close()", "session")
    field("goes away", "media", "players", [])
    ipc("call", "notifications", "dismiss", "#4294967295")
    field("is dismissed", "notifications", "list", [])


def test_session():
    fake("start_logind()")
    field("the session", "session", "id", "c2")
    field("what can be done", "session", "can", dict(suspend=True, hibernate=False, hybrid_sleep=False, suspend_then_hibernate=False, power_off=True, reboot=True))
    check("sleeping waits for us", lambda: eval(fake("inhibitors()")), [("sleep", "bloodshell", "Getting ready to sleep", "delay")])
    ipc("events")
    fake("login.PrepareForSleep(True)")
    check("it is told before sleeping", lambda: json.loads(ipc("events")), lambda e: ["session", "sleep", True] in e)
    check("and is let go", lambda: eval(fake("inhibitors()")), [])
    fake("login.PrepareForSleep(False)")
    check("when it wakes up, it waits again", lambda: len(eval(fake("inhibitors()"))), 1)
    ipc("events")
    fake("login_session.Lock()")
    check("somebody asks to lock", lambda: json.loads(ipc("events")), lambda e: ["session", "lock"] in e)
    fake("login_session.put('org.freedesktop.login1.Session', 'LockedHint', True)")
    field("it is locked", "session", "locked", True)
    fake("calls.clear()")
    ipc("call", "session", "suspend")
    ipc("call", "session", "lock")
    check("and it asks", lambda: eval(fake("calls")), ["Suspend True", "Lock"])
    ipc("inhibit", "sleep:idle")
    check("something that cannot be cut", lambda: eval(fake("inhibitors()"))[-1], ("sleep:idle", "bloodshell", "Copying", "block"))
    ipc("inhibit")
    check("until it ends", lambda: len(eval(fake("inhibitors()"))), 1)
    ipc("events")
    ipc("call", "session", "reboot")
    check("an error is told", lambda: json.loads(ipc("events")), lambda e: ["session", "error", "not now"] in e)
    fake("login_bus.close()")
    field("without logind", "session", "available", False)


def rubbish(path):
    """A fake bus that greets properly and then sends garbage, cut-off messages, or goes silent."""
    if os.path.exists(path):
        os.unlink(path)
    server = socket.socket(socket.AF_UNIX)
    server.bind(path)
    server.listen()
    server.settimeout(8)
    hello = bytes([ord("l"), 2, 1, 1, 9, 0, 0, 0, 1, 0, 0, 0, 15, 0, 0, 0, 5, 1, ord("u"), 0, 1, 0, 0, 0, 8, 1, ord("g"), 0, 1, ord("s"), 0, 0, 4, 0, 0, 0]) + b":1.1\0"
    noise = [
        random.Random(1).randbytes(4096),
        hello[:20],
        b"l\x04\x00\x01\xff\xff\xff\xff" + bytes(8),
        hello[:4] + bytes([200]) + hello[5:] + b"\xff" * 300,
    ]
    for i, bytes_ in enumerate(noise):
        c, _ = server.accept()
        c.recv(4096)
        c.sendall(b"OK 0123\r\n")
        c.recv(4096)
        c.sendall(b"AGREE_UNIX_FD\r\n")
        c.recv(4096)
        c.sendall(hello + bytes_)
        time.sleep(0.05)
        c.close()
        check(f"garbage {i + 1} does not bring it down", lambda: (shell.poll(), get("battery", "available")), (None, False))
    server.close()
    os.unlink(path)


HELPER = """#!/usr/bin/env bash
# Talks like polkit-agent-helper-1. Logs how it was called, to look for the password there.
read -r cookie
{ tr '\\0' ' ' < /proc/$$/cmdline; tr '\\0' ' ' < /proc/$PPID/cmdline; echo "$cookie"; } >> "$BS_LOG"
[[ $cookie == broken ]] && exit 1
if [[ $cookie == double ]]; then echo 'PAM_PROMPT_ECHO_ON C\\303\\266de: '; read -r _; fi
echo 'PAM_TEXT_INFO Na\\303\\257ve line\\nand another'
echo 'PAM_PROMPT_ECHO_OFF Pa\\303\\237word: '
read -r word || exit 1
if [[ $word == 'pass\\word ë' ]]; then echo SUCCESS; else echo 'PAM_ERROR_MSG Not that one'; echo FAILURE; fi
"""


def test_polkit():
    if "BS_OWN_MOUNTS" not in os.environ:
        global failures
        failures += 1
        return print("  FAIL  needs unshare to put a fake helper in place")
    request = lambda: get("polkit", "request")
    part = lambda *names: lambda: tuple((request() or {}).get(n) for n in names)
    ended = lambda cookie: lambda: eval(fake(f"answers.get('{cookie}')"))
    ipc("events")
    # /run belongs to the test: this process has its own mount namespace.
    sh("mount", "-t", "tmpfs", "test", "/run")
    for real in "/usr/lib/polkit-1", "/usr/libexec", "/usr/lib/policykit-1", "/usr/libexec/polkit-1":
        if os.path.exists(real + "/polkit-agent-helper-1"):
            sh("mount", "--bind", "/dev/null", real + "/polkit-agent-helper-1")
    fake("start_polkit()")
    field("registers when polkit appears", "polkit", "available", True)
    check("for the graphical session", lambda: eval(fake("agents[-1][1:3]")), ("unix-session", "c7"))
    field("no requests", "polkit", "request", None)
    fake("begin('nobody')")
    check("without a helper, it answers with the error", ended("nobody"), "org.freedesktop.PolicyKit1.Error.Failed")
    check("and reports it", lambda: "polkit-agent-helper-1" in ipc("events"), True)
    os.makedirs("/run/wrappers/bin")
    with open("/run/wrappers/bin/polkit-agent-helper-1", "w") as f:
        f.write(HELPER)
    os.chmod(f.name, 0o755)

    fake("begin('one')")
    check("asks", part("message", "action", "icon", "prompt", "echo", "info", "error"), ("Permission is needed", "org.x.mount", "drive", "Paßword:", False, "Naïve line\nand another", ""))
    check("as its own user", part("user"), (sh("id", "-un"),))
    fake("begin('two')")
    ipc("call", "polkit", "respond", "nope")
    check("bad password: asks again", part("error", "prompt"), ("Not that one", "Paßword:"))
    check("polkit keeps waiting", ended("one"), None)
    for where in "stats", "inspect":
        check(f"the password does not show up in {where}", lambda: "nope" in sh(BIN, where), False)
    first = request()["id"]
    ipc("call", "polkit", "respond", "pass\\word ë")
    check("good password", ended("one"), "done")
    check("the one that was waiting goes on, clean", lambda: (request()["id"] > first, request()["error"], request()["prompt"]), (True, "", "Paßword:"))
    ipc("call", "polkit", "cancel")
    check("cancel", ended("two"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    field("nothing is left", "polkit", "request", None)

    for c in "three", "four", "five":
        fake(f"begin('{c}')")
    fake("cancel('four')")
    check("polkit cancels one that was waiting", ended("four"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    third = request()["id"]
    fake("cancel('three')")
    check("and the one on screen", ended("three"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    check("the last one asks", lambda: (request()["id"] > third, request()["prompt"]), (True, "Paßword:"))
    ipc("call", "polkit", "respond", "x\npass\\word ë")
    check("a line break is not another answer", part("error"), ("Not that one",))
    ipc("call", "polkit", "cancel")
    fake("begin('double')")
    check("a second item, visible", part("prompt", "echo"), ("Cöde:", True))
    ipc("call", "polkit", "respond", "123")
    check("then the password", part("prompt", "echo"), ("Paßword:", False))
    ipc("call", "polkit", "respond", "pass\\word ë")
    check("goes through", ended("double"), "done")
    fake("begin('broken')")
    check("a broken helper does not leave the request hanging", ended("broken"), "org.freedesktop.PolicyKit1.Error.Failed")
    fake("begin('group', uids=())")
    check("without users it is rejected", ended("group"), "org.freedesktop.PolicyKit1.Error.Failed")
    fake("begin('foreign', bus=system)")
    check("only answers polkit", ended("foreign"), "org.freedesktop.DBus.Error.AccessDenied")
    check("the password is not in any argument", lambda: [w for w in ("nope", "word") if w in open(f"{tmp}/helper").read()], [])
    check("no processes are left", lambda: sh("pgrep", "-P", str(shell.pid), ok=False), "")

    os.mkdir("/run/polkit")
    server = socket.socket(socket.AF_UNIX)
    server.bind("/run/polkit/agent-helper.socket")
    server.listen()
    server.settimeout(5)
    fake("begin('socket')")
    lines = server.accept()[0].makefile("rw")
    check("over the socket sends user and cookie", lambda: (lines.readline(), lines.readline()), (sh("id", "-un") + "\n", "socket\n"))
    print("PAM_PROMPT_ECHO_OFF Password: ", file=lines, flush=True)
    check("asks the same", part("prompt"), ("Password:",))
    ipc("call", "polkit", "respond", "abc")
    check("it arrives", lines.readline, "abc\n")
    print("SUCCESS", file=lines, flush=True)
    check("goes through", ended("socket"), "done")
    server.close()

    fake("begin('cut')")
    check("another request", part("prompt"), ("Paßword:",))
    fake("polkit_bus.release_name(PK)")
    field("if polkit goes away, so does the request", "polkit", "request", None)
    field("and is not available", "polkit", "available", False)
    fake("polkit_bus.request_name(PK)")
    field("comes back by itself", "polkit", "available", True)


def test_restart():
    """The bus goes down and comes back: it has to reconnect without restarting the bar."""
    global system_daemon
    fakes.terminate()
    fakes.wait()
    system_daemon.terminate()
    system_daemon.wait()
    field("bus down", "battery", "available", False)
    rubbish(f"{tmp}/system")
    _, system_daemon = bus("system")
    start_fakes()
    fake("start_upower()")
    field("reconnects by itself", "battery", "percent", 57, seconds=10)


def start_fakes():
    global fakes
    fakes = subprocess.Popen([sys.executable, os.path.join(HERE, "fakes.py")], stdout=subprocess.PIPE, text=True)
    started.append(fakes)
    fakes.stdout.readline()


TESTS = [test_queue, test_battery, test_power, test_media, test_notifications, test_bluetooth, test_pairing, test_network, test_nm, test_tray, test_weird, test_session, test_polkit, test_restart]

try:
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"], system_daemon = bus("system")
    os.environ["DBUS_SESSION_BUS_ADDRESS"], session_daemon = bus("session")
    start_fakes()
    fake("start_rival()", "session")
    os.environ.pop("XDG_SESSION_ID", None)
    os.environ["BS_LOG"] = f"{tmp}/helper"
    shell = subprocess.Popen([BIN, "run", *os.environ.get("BLOODSHELL_ARGS", "").split(), os.path.join(HERE, "config")])
    started.append(shell)
    wait(lambda: subprocess.run([BIN, "ipc", "call", "t", "events"], capture_output=True).returncode == 0, "bloodshell startup")
    only = sys.argv[1:]
    if only and "queue" not in only:
        fake("rival.close(); icon_bus.close()", "session")
    for t in TESTS:
        if only and t.__name__[5:] not in only:
            continue
        print(t.__name__[5:])
        t()
    check("still alive", lambda: shell.poll(), None)
finally:
    for p in reversed(started):
        p.terminate()
        p.wait()
    subprocess.run(["rm", "-r", tmp])
print("all ok" if not failures else f"{failures} failures")
sys.exit(1 if failures else 0)
