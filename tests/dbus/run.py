#!/usr/bin/python3
"""Prueba los servicios de D-Bus de punta a punta, en buses privados y con programas falsos del otro
lado. Se corre con tests/dbus.sh."""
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
    """Un dbus-daemon propio, sin tocar el de la sesión ni el del sistema."""
    path = f"{tmp}/{kind}"
    conf = f"{tmp}/{kind}.conf"
    with open(conf, "w") as f:
        f.write(f"""<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>{'system' if kind == 'system' else 'session'}</type><listen>unix:path={path}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
    p = subprocess.Popen(["dbus-daemon", "--nofork", "--config-file", conf])
    started.append(p)
    wait(lambda: os.path.exists(path), "arranque del bus")
    return "unix:path=" + path, p


def wait(cond, what, seconds=5):
    end = time.time() + seconds
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.02)
    raise SystemExit(f"no pasó: {what}")


def sh(*args, ok=True):
    r = subprocess.run(args, capture_output=True, text=True, timeout=20)
    if ok and r.returncode:
        raise SystemExit(f"falló {args}: {r.stdout}{r.stderr}")
    return r.stdout.strip()


def ipc(*args):
    return sh(BIN, "ipc", "call", "t", *args)


def get(service, field):
    return json.loads(ipc("get", service, field).replace("nil", "null"))


def fake(code, which="system"):
    out = sh("gdbus", "call", "--address", os.environ[f"DBUS_{which.upper()}_BUS_ADDRESS"], "--dest", "test.Fake", "--object-path", "/fake", "--method", "test.Fake.Run", "--", code)
    return eval(out)[0]


def check(what, get_value, want, seconds=4):
    """Espera a que el valor sea el pedido: `want` es el valor o una función que lo revisa."""
    global failures
    end = time.time() + seconds
    value = None
    while time.time() < end:
        value = get_value()
        if want(value) if callable(want) else value == want:
            print(f"  bien  {what}")
            return value
        time.sleep(0.03)
    failures += 1
    print(f"  MAL   {what}: {value!r}" + ("" if callable(want) else f", se esperaba {want!r}"))
    return value


def field(what, service, name, want, **kw):
    return check(what, lambda: get(service, name), want, **kw)


def test_battery():
    fake("start_upower()")
    field("batería presente", "battery", "available", True)
    field("porcentaje redondeado", "battery", "percent", 57)
    field("salud de la batería interna", "battery", "health", 92)
    field("periféricos sin el cargador ni la batería", "battery", "devices", [{"name": "MX Master", "percent": 80, "kind": "mouse"}])
    fake("display.put(UP + '.Device', 'State', dbus.UInt32(1)); upower.put(UP, 'OnBattery', False)")
    field("cargando", "battery", "charging", True)
    field("enchufada", "battery", "plugged", True)
    fake("system.release_name(UP)")
    field("se va UPower", "battery", "available", False)
    fake("system.request_name(UP)")
    field("vuelve UPower", "battery", "percent", 57)


def test_power():
    fake("start_ppd('net.hadess.PowerProfiles')")
    field("perfiles por el nombre viejo", "power", "profiles", ["power-saver", "balanced", "performance"])
    ipc("call", "power", "set_profile", "performance")
    field("cambia el perfil", "power", "profile", "performance")
    fake("ppd.put('net.hadess.PowerProfiles', 'ActiveProfile', 'power-saver')")
    field("lo cambia otro programa", "power", "profile", "power-saver")


def test_media():
    fake("p = Player('uno'); q = Player('dos.instance7', PlaybackStatus='Playing')", "session")
    list_ = field("dos reproductores", "media", "players", lambda v: len(v) == 2)
    one = next(p for p in list_ if p["id"] == "uno")
    want = dict(name="org.mpris.MediaPlayer2.uno", identity="Uno", title="Canción ñ", artist="Ana, Beto", album="Disco", length=200, status="Paused", position=42, loop="None", can_next=True, can_previous=False)
    check("datos de la pista", lambda: {k: one[k] for k in want}, want)
    one = lambda k: next(p for p in get("media", "players") if p["id"] == "uno")[k]
    ipc("call", "media", "play_pause", "uno")
    check("empieza a sonar", lambda: one("status"), "Playing")
    ipc("call", "media", "seek", "uno", "#90.5")
    check("salta", lambda: fake("calls[-1]", "session"), "('SetPosition', '/pista/1', 90500000)")
    fake("p.Seeked(dbus.Int64(7000000))", "session")
    check("avisa que saltó", lambda: one("position"), 7)
    ipc("call", "media", "set_loop", "uno", "Track")
    check("repite", lambda: one("loop"), "Track")
    fake("p.bus.close(); q.bus.close()", "session")
    field("se cierran", "media", "players", [])


def rubbish(path):
    """Un bus falso que saluda bien y después manda basura, mensajes cortados o se calla."""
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
        c.sendall(hello + bytes_)
        time.sleep(0.05)
        c.close()
        check(f"basura {i + 1} no lo tira", lambda: (shell.poll(), get("battery", "available")), (None, False))
    server.close()
    os.unlink(path)


def test_restart():
    """El bus se cae y vuelve: hay que reconectar sin reiniciar la barra."""
    global system_daemon
    fakes.terminate()
    fakes.wait()
    system_daemon.terminate()
    system_daemon.wait()
    field("bus caído", "battery", "available", False)
    rubbish(f"{tmp}/system")
    _, system_daemon = bus("system")
    start_fakes()
    fake("start_upower()")
    field("se reconecta solo", "battery", "percent", 57, seconds=10)


def start_fakes():
    global fakes
    fakes = subprocess.Popen([sys.executable, os.path.join(HERE, "fakes.py")], stdout=subprocess.PIPE, text=True)
    started.append(fakes)
    fakes.stdout.readline()


TESTS = [test_battery, test_power, test_media, test_restart]

try:
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"], system_daemon = bus("system")
    os.environ["DBUS_SESSION_BUS_ADDRESS"], session_daemon = bus("session")
    start_fakes()
    shell = subprocess.Popen([BIN, "run", os.path.join(HERE, "config")])
    started.append(shell)
    wait(lambda: subprocess.run([BIN, "ipc", "call", "t", "events"], capture_output=True).returncode == 0, "arranque de bloodshell")
    only = sys.argv[1:]
    for t in TESTS:
        if only and t.__name__[5:] not in only:
            continue
        print(t.__name__[5:])
        t()
    check("sigue vivo", lambda: shell.poll(), None)
finally:
    for p in reversed(started):
        p.terminate()
        p.wait()
    subprocess.run(["rm", "-r", tmp])
print("todo bien" if not failures else f"{failures} fallas")
sys.exit(1 if failures else 0)
