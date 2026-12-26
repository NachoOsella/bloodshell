"""Bloqueo de pantalla de punta a punta. Se corre con tests/lock/run.sh."""
import os
import re
import shutil
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "../..")
BIN = os.path.join(ROOT, "build/bloodshell")
tmp = os.environ["XDG_RUNTIME_DIR"]
seen, typed = f"{tmp}/verificador", f"{tmp}/escrito"
failures = 0

VERIFIER = f"""#!/bin/bash
# Lo llama pam_exec con la contraseña por la entrada. Anota cómo se ve cada proceso desde afuera.
word=$(tr -d '\\0')
for p in /proc/[0-9]*; do tr '\\0' ' ' < "$p/cmdline"; tr '\\0' ' ' < "$p/environ"; done >> {seen} 2>/dev/null
printf 'x\\nSUCCESS\\n'
[[ $word == lenta* ]] && sleep 1
[[ $word == lentabuena ]]
"""


def sh(*args, ok=True):
    r = subprocess.run(args, capture_output=True, text=True, timeout=20)
    if ok and r.returncode:
        raise SystemExit(f"falló {args}: {r.stdout}{r.stderr}")
    return r.stdout.strip()


def check(what, get, want, seconds=4):
    global failures
    end = time.time() + seconds
    while (value := get()) != want and time.time() < end:
        time.sleep(0.03)
    failures += value != want
    print(f"  bien  {what}" if value == want else f"  MAL   {what}: {value!r}, se esperaba {want!r}")


def policy(*lines):
    with open("/etc/pam.d/login", "w") as f:
        f.write("\n".join(lines) + "\n")


def start(config=f"{tmp}/bs"):
    p = subprocess.Popen([BIN, "run", config], stderr=open(f"{tmp}/registro", "a"))
    end = time.time() + 5
    while subprocess.run([BIN, "ipc", "call", "t", "state"], capture_output=True).returncode:
        assert time.time() < end, "no arrancó"
        time.sleep(0.02)
    return p


def keys(*lines):
    for x in lines:
        hands.stdin.write(x + "\n")
        hands.stdin.flush()
        hands.stdout.readline()


def shut():
    """Si el teclado NO le llega a la terminal que está abajo: lo que de verdad importa."""
    before = os.path.getsize(typed)
    keys("type zz", "key Return")
    time.sleep(0.25)
    reached = os.path.getsize(typed) > before
    if not reached:
        keys("key Escape")
    return not reached


def memory(pid):
    """Todo lo que se puede leer de un proceso."""
    with open(f"/proc/{pid}/maps") as maps, open(f"/proc/{pid}/mem", "rb", 0) as mem:
        for line in maps:
            where, how = line.split()[:2]
            a, b = (int(x, 16) for x in where.split("-"))
            if how[0] == "r" and "[v" not in line:
                mem.seek(a)
                try:
                    yield mem.read(b - a)
                except OSError:
                    pass


def forge():
    fds = f"/proc/{shell.pid}/fd"
    for fd in os.listdir(fds):
        if int(fd) > 2 and os.readlink(f"{fds}/{fd}").startswith("pipe:"):
            with open(f"{fds}/{fd}", "w") as f:
                f.write("\nSUCCESS\n")
    time.sleep(0.2)


def write_config(text):
    with open(f"{tmp}/bs/init.lua", "w") as f:
        f.write(text)
    time.sleep(0.4)


state = lambda: sh(BIN, "ipc", "call", "t", "state")
error = lambda: state().split("|")[1]
locked = lambda: state().split("|")[0]
tree = lambda: sh(BIN, "inspect")
views = lambda: sorted(re.findall(r'"vista (.*?)"', tree()))
status = lambda: (re.findall(r'"estado (.*?)"', tree()) or [None])[0]
plain = lambda: tree().count("Sesión bloqueada")

sh("mount", "-t", "tmpfs", "prueba", "/etc/pam.d")
with open(f"{tmp}/verificar", "w") as f:
    f.write(VERIFIER)
os.chmod(f.name, 0o755)
# Como la política común de Debian, con el verificador en lugar de pam_unix.
REAL = f"auth [success=1 default=ignore] pam_exec.so expose_authtok stdout quiet {tmp}/verificar\nauth requisite pam_deny.so\nauth required pam_permit.so"
shutil.copytree(f"{HERE}/config", f"{tmp}/bs")
GOOD = open(f"{tmp}/bs/init.lua").read()
open(typed, "w").close()
hands = subprocess.Popen([f"{ROOT}/build/bench/input"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
term = subprocess.Popen(["foot", "sh", "-c", f"cat > {typed}"], stderr=subprocess.DEVNULL)
time.sleep(0.7)
shell = start()
try:
    check("abierta, el teclado llega a la terminal", shut, False)
    sh(BIN, "ipc", "call", "t", "lock")
    check("sin servicio login en PAM no bloquea", error, "PAM no tiene el servicio login")
    check("y sigue abierta", shut, False)

    policy(REAL)
    sh(BIN, "ipc", "call", "t", "lock")
    check("bloquea", locked, "true")
    check("con la vista de la config", views, ["HEADLESS-1"])
    check("la terminal no recibe nada", shut, True)
    check("con una mala, avisa", status, "Contraseña incorrecta", 6)
    sh(BIN, "ipc", "call", "t", "attack")
    time.sleep(0.3)
    check("la config no puede abrirla", lambda: (locked(), shut()), ("false", True))
    write_config(GOOD + "\n")
    forge()
    check("ni otro programa escribiendo el resultado en la tubería", lambda: (locked(), shut()), ("true", True))
    check("al recargar sigue bloqueada, con la vista nueva", lambda: (locked(), views()), ("true", ["HEADLESS-1"]))

    write_config("esto no es lua")
    check("una config rota no abre", lambda: (shut(), len(views())), (True, 1))
    write_config('ipc.on("t", "state", function() return lock.locked end)')
    check("una sin lock_screen muestra la vista del motor", lambda: (locked(), plain(), shut()), ("true", 1, True))
    write_config(GOOD.replace('local status', 'if lock.checking then local x; x.y = 1 end; local status'))
    keys("type lentamala", "key Return")
    time.sleep(0.4)
    check("un error de Lua mientras comprueba no abre", lambda: (locked(), len(views())), ("true", 1))
    write_config(GOOD)

    sh("swaymsg", "create_output")
    check("un monitor nuevo se tapa solo", views, ["HEADLESS-1", "HEADLESS-2"])
    sh("swaymsg", "output HEADLESS-2 scale 1.5")
    check("cambiar la escala no corta la conexión", lambda: "a 1.5" in tree(), True)
    sh("swaymsg", "output HEADLESS-1 resolution 1280x800")
    check("ni la resolución", lambda: "1280x800" in tree(), True)
    sh("swaymsg", "output HEADLESS-2 unplug")
    check("al sacarlo queda el otro", views, ["HEADLESS-1"])
    sh("swaymsg", "output HEADLESS-1 disable; output HEADLESS-1 enable")
    check("si se va y vuelve enseguida, también", lambda: (views(), "1280x800" in tree()), (["HEADLESS-1"], True))
    check("bloqueada", shut, True)

    policy("auth requisite pam_deny.so")
    keys("key Escape", "type otra", "key Return")
    check("sin que PAM pregunte, avisa y no da vueltas", lambda: (error() != "", shut()), (True, True), 8)
    policy(REAL)

    keys("key Escape", "type lentabuenax", "key BackSpace")
    check("no aparece en inspect ni stats", lambda: "lenta" in tree() + sh(BIN, "stats"), False)
    keys("key Return")
    check("mientras comprueba, avisa", status, "checking")
    check("y sigue bloqueada", locked, "true", 0)
    check("la buena abre", locked, "false")
    check("la terminal vuelve a recibir", shut, False)
    check("sin ventanas de más", lambda: tree().count("lock@"), 0)
    check("Lua no la vio", lambda: state().split("|")[2], "nil")
    check("ni quedó en la memoria", lambda: [w in b"".join(memory(shell.pid)) for w in (b"HEADLESS-1", b"lentabuena")], [True, False])

    sh(BIN, "ipc", "call", "t", "lock")
    check("bloquea otra vez", locked, "true")
    shell.send_signal(signal.SIGKILL)
    shell.wait()
    time.sleep(0.2)
    check("si bloodshell se muere, sigue bloqueada", shut, True)
    shell = start()
    check("y también con uno nuevo", shut, True)
    sh(BIN, "ipc", "call", "t", "lock")
    check("que puede tomar el bloqueo", locked, "true")
    keys("key Escape", "type lentabuena", "key Return")
    check("y abrirlo", locked, "false")
    check("abierta", shut, False)
    check("sin procesos sueltos", lambda: sh("pgrep", "-P", str(shell.pid), ok=False), "")
    with open(seen) as f:
        text = f.read()
    check("el verificador falso corrió", lambda: "verify-password" in text, True)
    check("nunca en argumentos ni en el entorno", lambda: [w for w in ("lentabuena", "lentamala") if w in text], [])
    log = open(f"{tmp}/registro").read()
    check("ni en el registro", lambda: [w for w in ("lentabuena", "lentamala", "zz") if w in log], [])
finally:
    if failures:
        print(open(f"{tmp}/registro").read())
    for p in shell, term, hands:
        p.kill()
print("todo bien" if not failures else f"{failures} MAL")
sys.exit(failures > 0)
