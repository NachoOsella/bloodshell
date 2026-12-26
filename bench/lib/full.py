#!/usr/bin/env python3
"""Mide la config completa dentro de bench/world. Lo llama bench/run; una línea JSON por escenario.

  full.py startup DOTFILES RONDAS PROGRAMA...     arranques alternados en el mismo escritorio
  full.py life DOTFILES PROGRAMA IDLE BUSY        una vida: reposo, cambios, música, avisos y menús
  full.py pixels DOTFILES PROGRAMA SEGUNDOS       qué manda cada uno al compositor
  full.py long DOTFILES PROGRAMA MINUTOS          uso mezclado, con la memoria una vez por minuto
"""
import io, json, os, re, subprocess as sp, sys, threading, time
import measure as m

BS = os.path.join(m.ROOT, "build/bloodshell")
RUN = os.environ["XDG_RUNTIME_DIR"]
SCALE = float(os.environ["BENCH_SCALE"])
MODE_W, MODE_H = map(int, os.environ.get("BENCH_MODE", "1920x1200").split("x"))
W, H = round(MODE_W / SCALE), round(MODE_H / SCALE)
WALL = "504945"
SHORTCUTS = ["control", "notifications", "power", "calculator", "clipboard", "network", "sound", "bluetooth", "energy", "system", "media", "calendar"]


class Shell:
    def __init__(self, name, dots):
        self.name, self.ours = name, name == "bloodshell"
        self.qs = [os.path.join(m.ROOT, "bench/lib/quickshell.sh")]
        self.conf = f"{dots}/bloodshell/.config/bloodshell" if self.ours else f"{dots}/quickshell/.config/quickshell"
        self.cmd = [BS, "run", self.conf] if self.ours else [*self.qs, "-p", self.conf]
        if not self.ours:
            os.environ["QSG_RHI_BACKEND"] = {"quickshell-gl": "opengl", "quickshell-vk": "vulkan"}[name]

    def call(self, *args):
        """El mismo comando que corre un atajo de teclado."""
        return [BS, "ipc", "call", *args] if self.ours else [*self.qs, "ipc", "-p", self.conf, "call", *args]

    def ipc(self, *args):
        return sp.run(self.call(*args), stdout=sp.DEVNULL, stderr=sp.DEVNULL).returncode == 0

    def start(self):
        self.proc = m.start(self.cmd, 0)
        for _ in range(200):
            if self.ipc("shell", "closePopups"):
                break
            time.sleep(0.05)
        else:
            sys.exit(f"{self.name} no contesta")
        time.sleep(4)  # que terminen de llegar los datos de todos los servicios

    def alive(self):
        if self.proc.poll() is not None:
            sys.exit(f"{self.name} se cerró solo")

    def close(self):
        self.ipc("shell", "closePopups")
        time.sleep(0.35)


def fake(code):
    sp.run(["gdbus", "call", "--session", "-d", "test.Fake", "-o", "/fake", "-m", "test.Fake.Run", code], stdout=sp.DEVNULL, check=True)


def hypr(line):
    with open(f"{RUN}/hypr.ctl", "w") as f:
        f.write(line + "\n")


def grab(area):
    return sp.run(["grim", "-g", area, "-t", "ppm", "-"], capture_output=True, check=True).stdout


def bar():
    return grab(f"0,0 {W}x30")


class Changes:
    """Cambia de escritorio `hz` veces por segundo: un dato que las dos barras muestran."""

    def __init__(self, hz):
        self.hz, self.on, self.n = hz, True, 0
        self.thread = threading.Thread(target=self.loop)

    def loop(self):
        nxt = time.monotonic()
        with open(f"{RUN}/hypr.ctl", "w", buffering=1) as f:
            while self.on:
                self.n += 1
                f.write(f"workspace {self.n % 5 + 1}\n")
                nxt += 1 / self.hz
                time.sleep(max(0, nxt - time.monotonic()))

    def __enter__(self):
        self.thread.start()
        time.sleep(0.5)
        return self

    def __exit__(self, *_):
        self.on = False
        self.thread.join()


def window(shell, seconds, do=lambda: None):
    """Lo que gastó el programa con sus hijos mientras pasaban `seconds`."""
    pids, comp = m.tree(shell.proc.pid), [int(os.environ["BENCH_COMP_PID"])]
    c0, s0, w0, t0 = m.cpu_ns(pids), m.cpu_ns(comp), m.wakeups(pids), time.monotonic_ns()
    done0 = m.reaped_ns(pids)
    do()
    left = seconds - (time.monotonic_ns() - t0) / 1e9
    time.sleep(max(0, left))
    dt = time.monotonic_ns() - t0
    now = m.tree(shell.proc.pid)
    # Los hijos que nacieron y murieron en el medio los acumula el padre.
    cpu = m.cpu_ns(now) - c0 + m.reaped_ns(now) - done0
    out = {"cpu_pct": 100 * cpu / dt, "cpu_ms": cpu / 1e6, "compositor_pct": 100 * (m.cpu_ns(comp) - s0) / dt, "wakeups_s": (m.wakeups(now) - w0) * 1e9 / dt, "children": len(now) - 1}
    out.update(m.memory(now))
    shell.alive()
    return out


def emit(scenario, **row):
    print(json.dumps({"scenario": scenario, **row}), flush=True)


def startup(dots, rounds, names):
    shells = [Shell(n, dots) for n in names]
    for i in range(-1, rounds):  # la primera ronda llena las cachés de los dos y no se cuenta
        k = i % len(shells)
        for s in shells[k:] + shells[:k]:
            if not s.ours:
                Shell(s.name, dots)
            r = m.startup(s.cmd, ["600", "3"], WALL, other=True)
            if i >= 0:
                emit("startup", name=s.name, run=i, **r)
            time.sleep(0.5)


def bounds(a, b):
    """El rectángulo donde difieren dos capturas."""
    from PIL import Image, ImageChops
    x, y = (Image.open(io.BytesIO(v)).convert("RGB") for v in (a, b))
    return ImageChops.difference(x, y).getbbox()


class Pointer:
    def __init__(self):
        self.p = sp.Popen([os.path.join(m.ROOT, "build/bench/input")], stdin=sp.PIPE, stdout=sp.PIPE, text=True)
        self.do(f"size {W} {H}")

    def do(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()
        self.p.stdout.readline()


def chips(dots):
    """Dónde está cada botón, según el árbol de bloodshell. En Quickshell caen en el mismo lugar."""
    path = os.environ["BENCH_CHIPS"]
    if os.path.exists(path):
        return json.load(open(path))
    s = Shell("bloodshell", dots)
    s.start()
    text = sp.run([BS, "inspect"], capture_output=True, text=True).stdout
    m.stop(s.proc)
    out = {}
    for l in text[text.index("bar@"):].splitlines():
        g = re.match(r"\s+Kind\.\w+ (-?\d+),(-?\d+) (\d+)x(\d+) key=(\w+)", l)
        if g and g[5] in SHORTCUTS and g[5] not in out:
            out[g[5]] = [int(g[1]) + int(g[3]) // 2, 15]
    json.dump(out, open(path, "w"))
    return out


def opening(shell, mouse, menu, chip, point):
    """Del clic (o del atajo) al primer píxel distinto en pantalla."""
    if chip:
        mouse.do(f"move {chip[0]} {chip[1]}")
        time.sleep(0.15)
    w = sp.Popen([m.PIXELWAIT, str(point[0]), str(point[1]), WALL, "3000", "distinto"], stdout=sp.PIPE, text=True)
    if w.stdout.readline().strip() != "listo":
        w.wait()
        return None
    t0 = time.monotonic_ns()
    if chip:
        mouse.do("click")
    else:
        sp.Popen(shell.call("shell", "togglePopup", menu), stdout=sp.DEVNULL, stderr=sp.DEVNULL)
    seen = w.stdout.readline().strip()
    w.wait()
    return (int(seen) - t0) / 1e6 if seen.isdigit() else None


def menus(shell, mouse, where, times=2):
    out, away = [], f"move {W // 2} {H - 20}"
    for menu in SHORTCUTS:
        mouse.do(away)
        shell.close()
        clean = grab(f"0,30 {W}x{H - 30}")
        first = time.monotonic_ns()
        shell.ipc("shell", "togglePopup", menu)
        time.sleep(0.8)
        box = bounds(clean, grab(f"0,30 {W}x{H - 30}"))
        shell.close()
        if not box:
            out.append({"menu": menu, "how": "shortcut", "ms": None})
            continue
        point = (int((box[0] + box[2]) / 2 / SCALE), int(box[1] / SCALE) + 30 + 40)
        for how in ("click", "shortcut"):
            chip = where.get(menu) if how == "click" else None
            if how == "click" and not chip:
                continue
            for _ in range(times):
                ms = opening(shell, mouse, menu, chip, point)
                out.append({"menu": menu, "how": how, "ms": ms})
                time.sleep(0.45)
                mouse.do(away)
                shell.close()
    return out


def notify(i):
    sp.run(["notify-send", "-a", "Correo", f"Mensaje {i}", f"Resumen número {i} con los pendientes de la semana y las fechas de entrega."], check=True)


def life(dots, name, idle, busy):
    where = chips(dots)
    s = Shell(name, dots)
    s.start()
    a = bar()
    row = window(s, idle)
    emit("idle", **row)
    for hz in (10, 60):
        with Changes(hz) as c:
            n = c.n
            row = window(s, busy)
            row["changes_s"] = (c.n - n) / busy
        hypr("workspace 3"); time.sleep(0.4); x = bar()
        hypr("workspace 4"); time.sleep(0.4); y = bar()
        row["changed"] = x != y
        emit(f"hz{hz}", **row)
    hypr("workspace 2")
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Playing')")
    time.sleep(1.5)
    row = window(s, busy)
    row["changed"] = a != bar()
    emit("music", **row)
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Paused')")
    time.sleep(1)
    # Antes de los avisos: después el contador de la campana corre las pastillas de lugar.
    mouse = Pointer()
    emit("menus", opens=menus(s, mouse, where), **m.memory(m.tree(s.proc.pid)))
    corner = f"{W - 420},30 420x400"
    before, seen = grab(corner), []

    def twenty():
        for i in range(20):
            notify(i + 1)
            time.sleep(0.1)
        time.sleep(0.4)
        seen.append(grab(corner))

    row = window(s, 10, twenty)
    row["changed"] = seen[0] != before
    emit("notifications", **row)
    s.alive()
    m.stop(s.proc)


def damage(text):
    """Commits con dibujo y píxeles declarados, leyendo lo que imprime WAYLAND_DEBUG."""
    size, held, dirty, commits, pixels = {}, {}, {}, 0, 0
    for l in text.splitlines():
        if g := re.search(r"new id wl_buffer[@#](\d+), (.*)\)", l):
            n = [int(v) for v in re.findall(r"-?\d+", g[2])]
            # wl_shm_pool lleva el desplazamiento primero; linux-dmabuf empieza por la medida.
            size[g[1]] = (n[1], n[2]) if "create_buffer" in l else (n[0], n[1])
        elif g := re.search(r"wl_surface[@#](\d+)\.(attach|damage_buffer|damage|commit)\((.*)\)", l):
            s, what, args = g[1], g[2], g[3]
            if what == "attach":
                b = re.search(r"wl_buffer[@#](\d+)", args)
                held[s] = size.get(b[1]) if b else None
            elif what == "commit":
                if s in dirty and held.get(s):
                    commits += 1
                    pixels += min(dirty[s], held[s][0] * held[s][1])
                dirty.pop(s, None)
            elif held.get(s):
                x, y, w, h = map(int, re.findall(r"-?\d+", args))
                bw, bh = held[s]
                k = SCALE if what == "damage" else 1
                if w < bw * 2:
                    x, y, w, h = int(x * k), int(y * k), int(w * k), int(h * k)
                w, h = min(x + w, bw) - max(x, 0), min(y + h, bh) - max(y, 0)
                dirty[s] = dirty.get(s, 0) + max(w, 0) * max(h, 0)
    return commits, pixels


def pixels(dots, name, seconds):
    log = os.environ["BENCH_LOG"] = f"{RUN}/wayland.log"
    os.environ["WAYLAND_DEBUG"] = "client"
    s = Shell(name, dots)
    s.proc = m.start(s.cmd, 0)
    del os.environ["WAYLAND_DEBUG"]
    time.sleep(6)

    def part(scenario):
        start = os.path.getsize(log)
        time.sleep(seconds)
        all_ = open(log, errors="replace").read()
        c0, p0 = damage(all_[:start])
        c, p = damage(all_)
        emit("pixels-" + scenario, commits_s=(c - c0) / seconds, pixels_s=(p - p0) / seconds)

    part("idle")
    with Changes(10):
        part("hz10")
    hypr("workspace 2")
    fake("player.put(MP + '.Player', 'PlaybackStatus', 'Playing')")
    time.sleep(1)
    part("music")
    s.alive()
    m.stop(s.proc)


def fds(pid):
    return len(os.listdir(f"/proc/{pid}/fd"))


def long(dots, name, minutes):
    s = Shell(name, dots)
    s.start()
    pid = m.tree(s.proc.pid)[0]
    end, n = time.monotonic() + minutes * 60, 0
    emit("long", minute=0, fds=fds(pid), **m.memory(m.tree(pid)))
    minute = 1
    t0 = time.monotonic()
    while time.monotonic() < end:
        n += 1
        with Changes(10):
            time.sleep(3)
        fake(f"player.put(MP + '.Player', 'PlaybackStatus', '{'Playing' if n % 2 else 'Paused'}')")
        for i in range(3):
            notify(n * 3 + i)
        for menu in SHORTCUTS:
            s.ipc("shell", "togglePopup", menu)
            time.sleep(0.4)
            s.ipc("shell", "closePopups")
            time.sleep(0.2)
        s.alive()
        if time.monotonic() - t0 >= minute * 60:
            emit("long", minute=minute, rounds=n, fds=fds(pid), **m.memory(m.tree(pid)))
            minute += 1
    m.stop(s.proc)


if __name__ == "__main__":
    kind, dots, *rest = sys.argv[1:]
    if kind == "startup":
        startup(dots, int(rest[0]), rest[1:])
    elif kind == "life":
        life(dots, rest[0], float(rest[1]), float(rest[2]))
    elif kind == "pixels":
        pixels(dots, rest[0], float(rest[1]))
    else:
        long(dots, rest[0], float(rest[1]))
