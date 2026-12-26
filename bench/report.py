#!/usr/bin/env python3
"""Arma las tablas y los gráficos con los datos crudos de bench/run.

  bench/report.py ARCHIVO...            imprime las tablas
  bench/report.py --docs ARCHIVO...     las pone en docs/benchmarks.md, con los gráficos al lado
"""
import argparse, json, os, re, statistics

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("files", nargs="+")
p.add_argument("--docs", action="store_true")
o = p.parse_args()

metas, rows, errors = [], [], []
for path in o.files:
    for r in map(json.loads, open(path)):
        if "meta" in r:
            metas.append(r["meta"])
        elif "error" in r:
            errors.append(r)
        elif "key" not in r:
            rows.append(r)

NAMES = {"bloodshell": "bloodshell", "piso-c": "Piso en C", "quickshell-gl": "Quickshell OpenGL", "quickshell-vk": "Quickshell Vulkan"}
RIVALS = ["quickshell-gl", "quickshell-vk"]
MENUS = {"control": "centro de control", "notifications": "avisos", "power": "apagar", "calculator": "calculadora", "clipboard": "portapapeles", "network": "red", "sound": "sonido", "energy": "energía", "system": "sistema", "media": "música", "calendar": "calendario"}
SCENARIOS = {"idle": "Reposo", "hz10": "10 cambios por segundo", "hz60": "60 cambios por segundo", "music": "Música", "notifications": "20 avisos seguidos"}
CONTENT = {"minima": "Barra mínima", "completa": "Config completa"}
scales = [s for s in ("1.25", "1") if any(r["scale"] == s for r in rows)]


def pick(content, scale, scenario, name, field):
    return [r[field] for r in rows if (r["content"], r["scale"], r["scenario"], r["name"]) == (content, scale, scenario, name) and r.get(field) is not None]


def p95(v):
    return sorted(v)[max(0, -(-95 * len(v) // 100) - 1)]


def num(v, digits=None):
    if digits is None:
        digits = 0 if abs(v) >= 100 else 1 if abs(v) >= 10 else 2
    return f"{v:,.{digits}f}".replace(",", " ").replace(".", ",")


def cell(v, div=1):
    return f"{num(statistics.median(v) / div)} ({num(p95(v) / div)})" if v else "—"


def opens(scale, name, how=None, menu=None):
    out = []
    for r in rows:
        if (r["scenario"], r["scale"], r["name"]) == ("menus", scale, name):
            out += [x["ms"] for x in r["opens"] if (how is None or x["how"] == how) and (menu is None or x["menu"] == menu)]
    return out


def table(head, body):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + " --- |" * len(head), *("| " + " | ".join(r) + " |" for r in body)]) + "\n"


def goals():
    body = []

    def ratio(content, scale, what, scenario, field, want, unit, div=1):
        ours = pick(content, scale, scenario, "bloodshell", field)
        best = [(statistics.median(v), n) for n in RIVALS if (v := pick(content, scale, scenario, n, field))]
        if not ours or not best:
            return
        mine, (theirs, who) = statistics.median(ours), min(best)
        got = theirs / mine
        body.append([CONTENT[content], scale, what, f"{want} veces menos", f"{num(mine / div)} {unit}", f"{num(theirs / div)} {unit} ({'OpenGL' if who.endswith('gl') else 'Vulkan'})",
                     f"{num(got, 1)} veces menos", "sí" if got >= want else "**no**"])

    def limit(content, scale, most):
        v = pick(content, scale, "idle", "bloodshell", "cpu_pct")
        best = [statistics.median(x) for n in RIVALS if (x := pick(content, scale, "idle", n, "cpu_pct"))]
        if v:
            body.append([CONTENT[content], scale, "CPU en reposo", f"menos de {num(most, 1)} %", f"{num(statistics.median(v))} %", f"{num(min(best))} %" if best else "—", "", "sí" if statistics.median(v) < most else "**no**"])

    for scale in scales:
        for content, k in (("minima", (8, 4, 4, 0.1)), ("completa", (4, 3, 3, 0.3))):
            ratio(content, scale, "Memoria (PSS)", "idle", "pss_kb", k[0], "MB", 1024)
            ratio(content, scale, "Arranque", "startup", "ms", k[1], "ms")
            ratio(content, scale, "CPU, 10 cambios/s", "hz10", "cpu_pct", k[2], "%")
            limit(content, scale, k[3])
        for how in ("clic", "atajo"):
            ours = [v for v in opens(scale, "bloodshell", how) if v]
            best = [p95(v) for n in RIVALS if (v := [x for x in opens(scale, n, how) if x])]
            if ours and best:
                ok = p95(ours) <= 30 and p95(ours) < min(best)
                body.append(["Config completa", scale, f"Abrir un menú con {how}, p95", "30 ms o menos", f"{num(p95(ours))} ms", f"{num(min(best))} ms", f"{num(min(best) / p95(ours), 1)} veces menos", "sí" if ok else "**no**"])
    return table(["Contenido", "Escala", "Medida", "Meta", "bloodshell", "Mejor Quickshell", "Diferencia", "Cumple"], body)


def startups():
    body = []
    for content in CONTENT:
        for scale in scales:
            for n in NAMES:
                if v := pick(content, scale, "startup", n, "ms"):
                    body.append([CONTENT[content], scale, NAMES[n], cell(v), num(min(v)), num(max(v)), str(len(v))])
    return table(["Contenido", "Escala", "Programa", "ms", "Mínimo", "Máximo", "Corridas"], body)


def steady(content):
    body, gpu = [], any("gpu_kb" in r for r in rows)
    for scale in scales:
        for s in SCENARIOS:
            for n in NAMES:
                g = lambda f: pick(content, scale, s, n, f)
                if g("cpu_pct"):
                    body.append([scale, SCENARIOS[s], NAMES[n], cell(g("cpu_pct")), cell(g("compositor_pct")), cell(g("wakeups_s")), cell(g("pss_kb"), 1024), cell(g("private_kb"), 1024)] + ([cell(g("gpu_kb"), 1024)] if gpu else []))
    return table(["Escala", "Escenario", "Programa", "CPU %", "CPU del compositor %", "Despertares/s", "PSS MB", "Privada MB"] + (["GPU MB"] if gpu else []), body)


def menus():
    body = []
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    for scale in scales:
        for m in order + [None]:
            for how in ("clic", "atajo"):
                line = [scale, MENUS.get(m, m) or "**todos**", how]
                for n in ["bloodshell", *RIVALS]:
                    v = opens(scale, n, how, m)
                    lost = sum(x is None for x in v)
                    v = [x for x in v if x]
                    line.append(cell(v) + (f", {lost} sin abrir" if lost else ""))
                if line[3:] != ["—"] * 3:
                    body.append(line)
    return table(["Escala", "Menú", "Con", "bloodshell ms", "Quickshell OpenGL ms", "Quickshell Vulkan ms"], body)


def painted():
    body = []
    for scale in scales:
        for s, label in (("pixels-idle", "Reposo"), ("pixels-hz10", "10 cambios por segundo"), ("pixels-music", "Música")):
            for n in ["bloodshell", *RIVALS]:
                if c := pick("completa", scale, s, n, "commits_s"):
                    v = pick("completa", scale, s, n, "pixels_s")
                    body.append([scale, label, NAMES[n], num(c[0]), num(v[0], 0), num(v[0] / c[0], 0) if c[0] else "—"])
    return table(["Escala", "Escenario", "Programa", "Cuadros/s", "Píxeles/s", "Píxeles por cuadro"], body)


def long():
    body = []
    for n in ["bloodshell", *RIVALS]:
        v = [r for r in rows if r["scenario"] == "long" and r["name"] == n]
        if v:
            half = v[len(v) // 2]
            body.append([NAMES[n], str(v[-1]["minute"]), *(f"{num(x['pss_kb'] / 1024)} / {num(x['private_kb'] / 1024)}" for x in (v[0], v[1], half, v[-1])), f"{v[1]['fds']} → {v[-1]['fds']}", str(v[-1].get("rounds", 0))])
    return table(["Programa", "Minutos", "Al empezar", "Minuto 1", "A la mitad", "Al final", "Descriptores", "Vueltas"], body)


# ---------------------------------------------------------------- gráficos

INKS = {"bloodshell": "#dc1f3a", "quickshell-gl": "#d8d8d8", "quickshell-vk": "#8a8a8a"}
# Lo que compara cada renglón: qué, escenario, campo, divisor y unidad.
MEASURES = [("memoria", "idle", "pss_kb", 1024, "MB"), ("arranque", "startup", "ms", 1, "ms"), ("CPU, 10 cambios/s", "hz10", "cpu_pct", 1, "%"),
            ("CPU, 60 cambios/s", "hz60", "cpu_pct", 1, "%"), ("CPU, música", "music", "cpu_pct", 1, "%"), ("CPU, 20 avisos", "notifications", "cpu_pct", 1, "%")]


def compared(content, scale):
    """Mediana de bloodshell contra la del Quickshell que mejor salió en cada medida."""
    out = []
    for label, scenario, field, div, unit in MEASURES:
        ours = pick(content, scale, scenario, "bloodshell", field)
        best = [statistics.median(v) for n in RIVALS if (v := pick(content, scale, scenario, n, field))]
        if ours and best:
            out.append((label, statistics.median(ours) / div, min(best) / div, unit))
    ours = [v for v in opens(scale, "bloodshell", "clic") if v] if content == "completa" else []
    best = [p95(v) for n in RIVALS if (v := [x for x in opens(scale, n, "clic") if x])]
    if ours and best:
        out.append(("abrir un menú, p95", p95(ours), min(best), "ms"))
    return out


def times(a, b):
    return f"{num(b / a, 0 if b / a >= 10 else 1)}× menos"


def rows_at(s, y, data, x=32):
    s.text(x, y, "medida", 12.5, ink.DIM)
    s.text(x + 196, y, "bloodshell", 12.5, ink.RED)
    s.text(x + 520, y, "Quickshell (100 %)", 12.5, ink.DIM, end=True)
    s.text(x + 750, y, "bloodshell", 12.5, ink.DIM, end=True)
    s.text(x + 856, y, "Quickshell", 12.5, ink.DIM, end=True)
    for i, (label, a, b, unit) in enumerate(data):
        t = y + 32 + i * 34
        s.text(x, t, label)
        s.bar(x + 196, t - 11, 324, a / b)
        s.text(x + 650, t, times(a, b), 14, ink.RED, end=True)
        s.text(x + 750, t, f"{num(a)} {unit}", end=True)
        s.text(x + 856, t, f"{num(b)} {unit}", 14, ink.SOFT, end=True)
    return y + 32 + len(data) * 34


def summary(content, scale):
    data = compared(content, scale)
    if not data:
        return None
    s = ink.Sheet(920, 100 + len(data) * 34, f"{CONTENT[content]} a escala {scale}: bloodshell contra Quickshell")
    s.tab(32, 36, f"{CONTENT[content]}, escala {num(float(scale), 2 if '.' in scale else 0)}")
    rows_at(s, 74, data)
    return s.svg()


def cover(scale):
    """El gráfico del README: la config completa y la barra mínima juntas."""
    full, small = compared("completa", scale), compared("minima", scale)
    if not full:
        return None
    s = ink.Sheet(920, 176 + len(full) * 34 + (92 + len(small) * 34 if small else 0), "Rendimiento de bloodshell contra Quickshell")
    s.heading(32, 46, "Rendimiento")
    memory, start = full[0], full[1]
    s.line(32, 80, [[times(memory[1], memory[2]).split()[0]], (" menos memoria y arranque ", ink.SOFT), [times(start[1], start[2]).split()[0]], (" más corto que Quickshell, con la misma configuración.", ink.SOFT)])
    s.tab(32, 122, "Configuración completa")
    y = rows_at(s, 160, full)
    if small:
        s.tab(32, y + 28, "Barra mínima")
        rows_at(s, y + 66, small)
    return s.svg()


def menu_chart(scale):
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    data = {(m, n): v for m in order for n in ["bloodshell", *RIVALS] if (v := [x for x in opens(scale, n, "atajo", m) if x])}
    if not data:
        return None
    top = max(statistics.median(v) for v in data.values())
    step = 20 if top <= 120 else 50
    top = -(-top // step) * step
    X, W, y0 = 196, 676, 112
    pos = lambda v: X + W * v / top
    s = ink.Sheet(920, int(y0 + len(order) * 27 + 44), f"Tiempo para abrir cada menú a escala {scale}")
    s.tab(32, 36, "Del atajo al menú en pantalla, mediana")
    x = 32
    for n in ["bloodshell", *RIVALS]:
        s.add(f'<circle cx="{x + 5}" cy="66" r="5" fill="{INKS[n]}"/>')
        x += 28 + s.text(x + 16, 70.5, NAMES[n], 12.5, ink.SOFT) + 16
    end = y0 + len(order) * 27
    for v in range(0, int(top) + 1, step):
        s.add(f'<path d="M{pos(v):.1f} {y0 - 8}V{end}" stroke="#1d1d1d"/>')
        tick = str(v) + (" ms" if v == 0 else "")
        s.text(pos(v) - (0 if v == 0 else ink.width(tick, 12.5) / 2), end + 22, tick, 12.5, ink.DIM)
    s.add(f'<path d="M{pos(30):.1f} {y0 - 8}V{end}" stroke="{ink.SOFT}" stroke-width="1.5" stroke-dasharray="6 4"/>')
    s.text(pos(30) + 8, y0 - 12, "meta: 30 ms", 12.5, ink.SOFT)
    for i, m in enumerate(order):
        y = y0 + 14 + i * 27
        s.text(32, y + 4.5, MENUS.get(m, m))
        for n in [*reversed(RIVALS), "bloodshell"]:
            if v := data.get((m, n)):
                s.add(f'<circle cx="{pos(statistics.median(v)):.1f}" cy="{y}" r="6" fill="{INKS[n]}" stroke="{ink.GROUND}" stroke-width="2"/>')
    return s.svg()


def long_chart():
    series = {n: [(r["minute"], r["pss_kb"] / 1024) for r in rows if r["scenario"] == "long" and r["name"] == n] for n in ["bloodshell", "quickshell-gl"]}
    series = {n: v for n, v in series.items() if len(v) > 1}
    if not series:
        return None
    top = max(v for s in series.values() for _, v in s)
    step = 50 if top <= 300 else 100
    top, end = -(-top // step) * step, max(s[-1][0] for s in series.values())
    X, Y, W, H = 72, 70, 580, 210
    px, py = lambda m: X + W * m / end, lambda v: Y + H - H * v / top
    s = ink.Sheet(920, Y + H + 44, "Memoria durante el uso largo")
    s.tab(32, 36, "Memoria durante el uso largo, PSS en MB")
    for v in range(0, int(top) + 1, step):
        s.add(f'<path d="M{X} {py(v):.1f}h{W}" stroke="#1d1d1d"/>')
        s.text(X - 10, py(v) + 4.5, str(v), 12.5, ink.DIM, end=True)
    for m in range(0, end + 1, 5 if end > 5 else 1):
        s.text(px(m) - (0 if m == 0 else ink.width(str(m), 12.5) / 2), Y + H + 24, f"{m}" + (" min" if m == 0 else ""), 12.5, ink.DIM)
    for n, v in series.items():
        s.add(f'<polyline fill="none" stroke="{INKS[n]}" stroke-width="2" stroke-linejoin="round" points="{" ".join(f"{px(a):.1f},{py(b):.1f}" for a, b in v)}"/>')
        s.add(f'<circle cx="{px(v[-1][0]):.1f}" cy="{py(v[-1][1]):.1f}" r="5" fill="{INKS[n]}" stroke="{ink.GROUND}" stroke-width="2"/>')
        s.text(px(v[-1][0]) + 14, py(v[-1][1]) + 4.5, f"{NAMES[n]}, {num(v[-1][1], 0)} MB")
    return s.svg()


def machine():
    m = metas[-1]
    items = [("Procesador", f"{m['cpu']}, {m['cores']} núcleos"), ("Placa de video", "; ".join(m["gpu"]) or "ninguna"), ("Dibujo de Quickshell y del compositor", m["render"]), ("Sistema", f"{m['distro']}, Linux {m['kernel']}"),
             ("Compositor", m["compositor"]), ("Quickshell", m["quickshell"]), ("bloodshell", m["bloodshell"] + (" con cambios sin guardar" if m["changes"] else "")), ("Dotfiles", m["dots"] or "—"),
             ("Reposo y cambios por corrida", f"{m['idle_s']} s y {m['busy_s']} s"), ("Fecha", m["date"])]
    return table(["Qué", "Con qué se midió"], [list(i) for i in items])


charts = {}
if o.docs:
    import ink
    charts = {f"{c}-{s}.svg": summary(c, s) for c in CONTENT for s in scales}
    charts |= {f"menus-{s}.svg": menu_chart(s) for s in scales}
    charts |= {"largo.svg": long_chart(), "portada.svg": cover(scales[0])}
charts = {k: v for k, v in charts.items() if v}


def image(name, alt):
    return f"![{alt}](benchmarks/{name})\n" if o.docs and name in charts else ""


out = [f"## Metas\n\n{goals()}"]
out += [image(f"{c}-{scales[0]}.svg", f"{CONTENT[c]} a escala {scales[0]}") for c in CONTENT]
out += [f"## Equipo\n\n{machine()}", f"## Arranque\n\nDesde que se lanza el programa hasta el primer píxel de la barra en pantalla. Mediana y, entre paréntesis, p95.\n\n{startups()}"]
for c in CONTENT:
    if any(r["content"] == c and r["scenario"] in SCENARIOS for r in rows):
        out.append(f"## {CONTENT[c]}\n\nMediana y, entre paréntesis, p95 de las corridas.\n\n{steady(c)}")
if any(r["scenario"] == "menus" for r in rows):
    out.append(f"## Abrir un menú\n\nDesde el clic, o desde que se lanza el comando del atajo, hasta que cambia la pantalla. Mediana y p95.\n\n{image(f'menus-{scales[0]}.svg', 'Tiempo para abrir cada menú')}\n{menus()}")
if any(r["scenario"].startswith("pixels") for r in rows):
    out.append(f"## Píxeles repintados\n\nLo que cada uno le declara al compositor, con la config completa.\n\n{painted()}")
if any(r["scenario"] == "long" for r in rows):
    out.append(f"## Uso largo\n\nCambios de escritorio, avisos, música y los 12 menús en vueltas seguidas. PSS / privada, en MB.\n\n{image('largo.svg', 'Memoria durante el uso largo')}\n{long()}")
# Una corrida que falló y después salió bien al repetirla también se cuenta.
if errors:
    out.append("## Corridas que fallaron\n\n" + table(["Contenido", "Escala", "Programa", "Error"], [[e.get("content", ""), e.get("scale", ""), str(e.get("name", "")), e["error"]] for e in errors]))
bad = [r for r in rows if r.get("changed") is False and r["scenario"] in ("hz10", "hz60", "music", "notifications")]
if bad:
    out.append("## Sin cambio en pantalla\n\nLa captura de control no vio el cambio en: " + ", ".join(sorted({f"{r['name']} {r['scenario']} a {r['scale']}" for r in bad})) + ".\n")
text = re.sub(r"\n{3,}", "\n\n", "\n".join(out))
if o.docs:
    os.makedirs(f"{ROOT}/docs/benchmarks", exist_ok=True)
    for name, body in charts.items():
        open(f"{ROOT}/docs/benchmarks/{name}", "w").write(body)
    path = f"{ROOT}/docs/benchmarks.md"
    page = open(path).read()
    a, b = page.index("<!-- datos -->") + 14, page.index("<!-- /datos -->")
    open(path, "w").write(page[:a] + "\n\n" + text + "\n" + page[b:])
else:
    print(text)
