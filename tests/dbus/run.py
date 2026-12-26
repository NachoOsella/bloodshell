#!/usr/bin/python3
"""Prueba los servicios de D-Bus de punta a punta, en buses privados y con programas falsos del otro
lado. Se corre con tests/dbus/run.sh."""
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


NOTIFY = ["--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications."]


def notes(method, *args, ok=True):
    return sh("gdbus", "call", "--session", *NOTIFY[:-1], NOTIFY[-1] + method, "--", *args, ok=ok)


def test_notifications():
    field("tiene el nombre", "notifications", "available", True)
    check("se presenta", lambda: sh("busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "GetServerInformation"), 'ssss "bloodshell" "bloodshell" "0.1" "1.2"')
    check("se describe", lambda: "ActionInvoked" in sh("gdbus", "introspect", "--session", *NOTIFY[:4]), True)
    log = open(f"{tmp}/señales", "w+")
    monitor = subprocess.Popen(["gdbus", "monitor", "--session", "--dest", "org.freedesktop.Notifications"], stdout=log)
    started.append(monitor)
    time.sleep(0.3)
    ipc("events")
    pixels = "<(int32 2, int32 1, int32 8, true, int32 8, int32 4, [byte 1, 2, 3, 4, 5, 6, 7, 8])>"
    check("primer aviso", lambda: notes("Notify", "app", "0", "mail", "Título", "<b>cuerpo</b>", "['default', 'Abrir', 'no', 'No']", "{'urgency': <byte 2>, 'image-data': " + pixels + ", 'desktop-entry': <'org.x'>}", "5000"), "(uint32 1,)")
    note = get("notifications", "list")[0]
    want = dict(id=1, app="app", icon="mail", desktop_entry="org.x", summary="Título", body="<b>cuerpo</b>", urgency=2, timeout=5000, actions=[{"id": "default", "label": "Abrir"}, {"id": "no", "label": "No"}], resident=False)
    check("datos del aviso", lambda: {k: note[k] for k in want}, want)
    check("imagen propia", lambda: note["image"], "mem:note-1-1")
    check("reemplaza", lambda: notes("Notify", "app", "1", "", "Otro", "", "[]", "{'resident': <true>}", "-1"), "(uint32 1,)")
    field("sigue siendo uno", "notifications", "list", lambda v: len(v) == 1 and v[0]["summary"] == "Otro" and v[0]["image"] == "")
    check("eventos", lambda: ipc("events"), '[["notifications","added",1],["notifications","updated",1]]')
    notes("Notify", "app", "0", "", "Dos", "", "['default', 'Abrir']", "{}", "0")
    ipc("call", "notifications", "invoke", "#2", "default")
    ipc("call", "notifications", "expire", "#1")
    notes("Notify", "app", "0", "", "Tres", "", "[]", "{}", "0")
    notes("CloseNotification", "3")
    signals = lambda: [l.split("Notifications.", 1)[1] for l in open(log.name) if "Notifications.N" in l or "Notifications.A" in l]
    check("avisa al programa", signals, ["ActionInvoked (uint32 2, 'default')\n", "NotificationClosed (uint32 2, uint32 2)\n", "NotificationClosed (uint32 1, uint32 1)\n", "NotificationClosed (uint32 3, uint32 3)\n"])
    field("lista vacía", "notifications", "list", [])
    check("rechaza lo que no existe", lambda: "UnknownMethod" in subprocess.run(["gdbus", "call", "--session", *NOTIFY[:-1], NOTIFY[-1] + "Nada"], capture_output=True, text=True).stderr, True)
    r = subprocess.run(["busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "s", "x"], capture_output=True, text=True)
    check("rechaza argumentos de otro tipo", lambda: r.returncode != 0 and "susssasa{sv}i" in r.stderr, True)


def test_bluetooth():
    fake("start_bluez()")
    devices = lambda: {d["name"] or d["address"]: d for d in get("bluetooth", "devices")}
    field("adaptador prendido", "bluetooth", "enabled", True)
    check("aparatos", lambda: sorted(devices()), ["11:22", "Auris"])
    ear, dull = devices()["Auris"]["id"], devices()["11:22"]["id"]
    ipc("call", "bluetooth", "pair", ear)
    check("vinculando", lambda: devices()["Auris"]["pairing"], True)
    check("vinculado", lambda: (devices()["Auris"]["pairing"], devices()["Auris"]["paired"]), (False, True))
    ipc("call", "bluetooth", "connect", ear)
    check("conectado, con batería", lambda: (devices()["Auris"]["connected"], devices()["Auris"].get("battery")), (True, 70))
    ipc("events")
    ipc("call", "bluetooth", "connect", dull)
    check("error al conectar", lambda: ipc("events"), '[["bluetooth","error","br-connection-page-timeout","' + dull + '"]]')
    ipc("call", "bluetooth", "scan", "?true")
    field("buscando", "bluetooth", "discovering", True)
    ipc("call", "bluetooth", "forget", dull)
    check("olvidado", lambda: sorted(devices()), ["Auris"])
    ipc("call", "bluetooth", "set_enabled", "?false")
    field("apagado", "bluetooth", "enabled", False)


def test_network():
    fake("start_iwd()")
    nets = field("redes por señal", "network", "networks", lambda v: [n["name"] for n in v] == ["casa", "cafe"])
    check("señal", lambda: [round(n["strength"], 2) for n in nets], [0.9, 0.2])
    home = nets[0]["path"]
    ipc("call", "network", "connect", home, "clave secreta")
    field("conectado", "network", "ssid", "casa")
    field("termina el pedido", "network", "busy", False)
    check("el agente vive lo justo", lambda: fake("calls[-3:]"), "['agente anotado', ('contraseña', 'clave secreta'), 'agente borrado']")
    field("quedó conocida", "network", "networks", lambda v: v[0]["known"] and v[0]["connected"])
    ipc("call", "network", "disconnect")
    field("desconectado", "network", "wifi_connected", False)
    field("sin pedidos", "network", "busy", False)
    ipc("events")
    fake("asked = dbus.ObjectPath('/otra')")
    ipc("call", "network", "connect", home, "clave secreta")
    ipc("call", "network", "scan")
    errors = []
    check("errores", lambda: errors.extend(e[2] for e in json.loads(ipc("events"))) or sorted(errors), ["A Wi-Fi operation is already in progress", "Operation aborted"])
    check("no entrega la clave de otra red", lambda: fake("calls[-2]"), "('agente', 'net.connman.iwd.Agent.Error.Canceled')")
    ipc("call", "network", "scan")
    field("buscando", "network", "scanning", True)
    field("terminó de buscar", "network", "busy", False)
    ipc("call", "network", "forget", home)
    check("olvida", lambda: "Forget" in fake("calls"), True)
    field("sin pedidos", "network", "busy", False)
    ipc("call", "network", "set_enabled", "?false")
    field("apagado", "network", "enabled", False)
    if get("network", "gateway"):
        field("mide el tráfico", "network", "down_history", lambda v: len(v) > 0, seconds=6)


def test_tray():
    fake("start_tray('ruta')", "session")
    items = field("ícono por ruta", "tray", "items", lambda v: len(v) == 1)
    one = items[0]
    check("datos del ícono", lambda: (one["title"], one["tooltip"], one["menu"], one["icon"][:9]), ("Programa", "Ayuda", True, "mem:tray-"))
    check("el watcher lo publica", lambda: one["id"] in sh("busctl", "--address", os.environ["DBUS_SESSION_BUS_ADDRESS"], "get-property", "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems"), True)
    ipc("call", "tray", "activate", one["id"], "#10", "#20")
    ipc("call", "tray", "scroll", one["id"], "#1")
    check("clic y rueda", lambda: fake("calls[-2:]", "session"), "[('Activate', 10, 20), ('Scroll', -120, 'vertical')]")
    fake("icon.faces[SNI].update(Status='NeedsAttention', AttentionIconName='alerta'); icon.NewStatus('NeedsAttention')", "session")
    field("pide atención", "tray", "items", lambda v: v[0]["status"] == "NeedsAttention" and v[0]["icon"] == "alerta")
    ipc("call", "tray", "open_menu", one["id"])
    menus = field("abre el menú", "tray", "menus", lambda v: v)
    tree = menus[one["id"]]["children"]
    check("árbol del menú", lambda: ([c["label"] for c in tree], tree[1]["separator"], tree[2]["children"][0]["checked"], tree[3]["enabled"]), (["Abrir", "", "Más", "Salir"], True, True, False))
    fake("menu.label = 'Cerrar'; menu.LayoutUpdated(2, 0)", "session")
    field("cambia abierto", "tray", "menus", lambda v: v[one["id"]]["children"][0]["label"] == "Cerrar")
    ipc("call", "tray", "menu_click", one["id"], "#1")
    ipc("call", "tray", "close_menu", one["id"])
    check("eventos del menú", lambda: fake("calls[-3:]", "session"), "[('opened', 0), ('clicked', 1), ('closed', 0)]")
    field("menú cerrado", "tray", "menus", [])
    fake("icon_bus.close()", "session")
    field("el programa terminó", "tray", "items", [])
    fake("start_tray('nombre')", "session")
    field("ícono por nombre", "tray", "items", lambda v: [i["id"] for i in v] == ["org.kde.StatusNotifierItem-1-1/StatusNotifierItem"])
    fake("icon_bus.close()", "session")
    field("se vacía", "tray", "items", [])


def test_queue():
    """Al arrancar ya había otro escritorio: no se le saca nada, y cuando se va se ocupa su lugar."""
    items = lambda v: [i["id"] for i in v] == ["org.kde.StatusNotifierItem-1-1/StatusNotifierItem"]
    field("usa la lista del otro watcher", "tray", "items", items)
    check("se anota como anfitrión", lambda: fake("calls", "session"), "['anfitrión']")
    field("no le saca las notificaciones", "notifications", "available", False)
    fake("rival.close()", "session")
    field("se fue: atiende las notificaciones", "notifications", "available", True)
    field("se fue: conserva los íconos", "tray", "items", items)
    fake("icon_bus.close()", "session")
    field("se vacía", "tray", "items", [])


def test_weird():
    fake("start_weird()", "session")
    field("reproductor raro", "media", "players", lambda v: len(v) == 1 and v[0]["title"] == "")
    field("ícono raro", "tray", "items", lambda v: len(v) == 1 and not v[0]["menu"])
    field("aviso raro", "notifications", "list", lambda v: len(v) == 1 and v[0]["image"] == "" and len(v[0]["summary"].encode()) < 8300)
    for args in (["media", "seek", "raro", "#1e300"], ["tray", "scroll", get("tray", "items")[0]["id"], "#1e300"], ["tray", "open_menu", "x"], ["notifications", "invoke", "#-1", "x"], ["network", "connect"], ["bluetooth", "pair"]):
        ipc("call", *args)
    fake("weird.bus.close()", "session")
    field("se va", "media", "players", [])
    ipc("call", "notifications", "dismiss", "#4294967295")
    field("se descarta", "notifications", "list", [])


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


HELPER = """#!/usr/bin/env bash
# Habla como polkit-agent-helper-1. Anota cómo lo llamaron para buscar ahí la contraseña.
read -r cookie
{ tr '\\0' ' ' < /proc/$$/cmdline; tr '\\0' ' ' < /proc/$PPID/cmdline; echo "$cookie"; } >> "$BS_LOG"
[[ $cookie == rota ]] && exit 1
if [[ $cookie == doble ]]; then echo 'PAM_PROMPT_ECHO_ON C\\303\\263digo: '; read -r _; fi
echo 'PAM_TEXT_INFO Una l\\303\\255nea\\ny otra'
echo 'PAM_PROMPT_ECHO_OFF Contrase\\303\\261a: '
read -r word || exit 1
if [[ $word == 'cl\\ave ñ' ]]; then echo SUCCESS; else echo 'PAM_ERROR_MSG No es esa'; echo FAILURE; fi
"""


def test_polkit():
    if "BS_OWN_MOUNTS" not in os.environ:
        global failures
        failures += 1
        return print("  MAL   hace falta unshare para poner un ayudante falso")
    request = lambda: get("polkit", "request")
    part = lambda *names: lambda: tuple((request() or {}).get(n) for n in names)
    ended = lambda cookie: lambda: eval(fake(f"answers.get('{cookie}')"))
    ipc("events")
    # /run es de la prueba: este proceso está en su propio espacio de montaje.
    sh("mount", "-t", "tmpfs", "prueba", "/run")
    for real in "/usr/lib/polkit-1", "/usr/libexec", "/usr/lib/policykit-1", "/usr/libexec/polkit-1":
        if os.path.exists(real + "/polkit-agent-helper-1"):
            sh("mount", "--bind", "/dev/null", real + "/polkit-agent-helper-1")
    fake("start_polkit()")
    field("se registra cuando aparece polkit", "polkit", "available", True)
    check("para la sesión gráfica", lambda: eval(fake("agents[-1][1:3]")), ("unix-session", "c7"))
    field("sin pedidos", "polkit", "request", None)
    fake("begin('nadie')")
    check("sin ayudante contesta el error", ended("nadie"), "org.freedesktop.PolicyKit1.Error.Failed")
    check("y avisa", lambda: "polkit-agent-helper-1" in ipc("events"), True)
    os.makedirs("/run/wrappers/bin")
    with open("/run/wrappers/bin/polkit-agent-helper-1", "w") as f:
        f.write(HELPER)
    os.chmod(f.name, 0o755)

    fake("begin('una')")
    check("pregunta", part("message", "action", "icon", "prompt", "echo", "info", "error"), ("Hace falta permiso", "org.x.montar", "drive", "Contraseña:", False, "Una línea\ny otra", ""))
    check("por el usuario propio", part("user"), (sh("id", "-un"),))
    fake("begin('dos')")
    ipc("call", "polkit", "respond", "mala")
    check("contraseña mala: vuelve a preguntar", part("error", "prompt"), ("No es esa", "Contraseña:"))
    check("polkit sigue esperando", ended("una"), None)
    for where in "stats", "inspect":
        check(f"la contraseña no sale en {where}", lambda: "mala" in sh(BIN, where), False)
    first = request()["id"]
    ipc("call", "polkit", "respond", "cl\\ave ñ")
    check("contraseña buena", ended("una"), "listo")
    check("sigue el que esperaba, limpio", lambda: (request()["id"] > first, request()["error"], request()["prompt"]), (True, "", "Contraseña:"))
    ipc("call", "polkit", "cancel")
    check("cancelar", ended("dos"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    field("no queda nada", "polkit", "request", None)

    for c in "tres", "cuatro", "cinco":
        fake(f"begin('{c}')")
    fake("cancel('cuatro')")
    check("polkit cancela uno que esperaba", ended("cuatro"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    fake("cancel('tres')")
    check("y el que se ve", ended("tres"), "org.freedesktop.PolicyKit1.Error.Cancelled")
    ipc("call", "polkit", "respond", "x\ncl\\ave ñ")
    check("un salto de línea no es otra respuesta", part("error"), ("No es esa",))
    ipc("call", "polkit", "cancel")
    fake("begin('doble')")
    check("un segundo dato, a la vista", part("prompt", "echo"), ("Código:", True))
    ipc("call", "polkit", "respond", "123")
    check("después la contraseña", part("prompt", "echo"), ("Contraseña:", False))
    ipc("call", "polkit", "respond", "cl\\ave ñ")
    check("entra", ended("doble"), "listo")
    fake("begin('rota')")
    check("un ayudante roto no deja el pedido colgado", ended("rota"), "org.freedesktop.PolicyKit1.Error.Failed")
    fake("begin('grupo', uids=())")
    check("sin usuarios se rechaza", ended("grupo"), "org.freedesktop.PolicyKit1.Error.Failed")
    fake("begin('ajeno', bus=system)")
    check("solo le contesta a polkit", ended("ajeno"), "org.freedesktop.DBus.Error.AccessDenied")
    check("la contraseña no va en ningún argumento", lambda: [w for w in ("mala", "ave") if w in open(f"{tmp}/ayudante").read()], [])
    check("no quedan procesos", lambda: sh("pgrep", "-P", str(shell.pid), ok=False), "")

    os.mkdir("/run/polkit")
    server = socket.socket(socket.AF_UNIX)
    server.bind("/run/polkit/agent-helper.socket")
    server.listen()
    server.settimeout(5)
    fake("begin('enchufe')")
    lines = server.accept()[0].makefile("rw")
    check("por socket manda usuario y galleta", lambda: (lines.readline(), lines.readline()), (sh("id", "-un") + "\n", "enchufe\n"))
    print("PAM_PROMPT_ECHO_OFF Clave: ", file=lines, flush=True)
    check("pregunta igual", part("prompt"), ("Clave:",))
    ipc("call", "polkit", "respond", "abc")
    check("le llega", lines.readline, "abc\n")
    print("SUCCESS", file=lines, flush=True)
    check("entra", ended("enchufe"), "listo")
    server.close()

    fake("begin('corte')")
    check("otro pedido", part("prompt"), ("Contraseña:",))
    fake("polkit_bus.release_name(PK)")
    field("si polkit se va, el pedido también", "polkit", "request", None)
    field("y no está disponible", "polkit", "available", False)
    fake("polkit_bus.request_name(PK)")
    field("vuelve solo", "polkit", "available", True)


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


TESTS = [test_queue, test_battery, test_power, test_media, test_notifications, test_bluetooth, test_network, test_tray, test_weird, test_polkit, test_restart]

try:
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"], system_daemon = bus("system")
    os.environ["DBUS_SESSION_BUS_ADDRESS"], session_daemon = bus("session")
    start_fakes()
    fake("start_rival()", "session")
    os.environ.pop("XDG_SESSION_ID", None)
    os.environ["BS_LOG"] = f"{tmp}/ayudante"
    shell = subprocess.Popen([BIN, "run", os.path.join(HERE, "config")])
    started.append(shell)
    wait(lambda: subprocess.run([BIN, "ipc", "call", "t", "events"], capture_output=True).returncode == 0, "arranque de bloodshell")
    only = sys.argv[1:]
    if only and "queue" not in only:
        fake("rival.close(); icon_bus.close()", "session")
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
