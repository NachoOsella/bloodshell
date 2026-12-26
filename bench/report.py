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
                line = [scale, m or "**todos**", how]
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

STYLE = """<style>
text { font: 13px system-ui, sans-serif; fill: #191919 } .t { font-size: 15px; font-weight: 600 } .s { fill: #666666; font-size: 12px }
.bg { fill: #ffffff } .grid { stroke: #e6e6e6 } .ref { stroke: #666666; stroke-width: 1.5; stroke-dasharray: 6 4 }
.bloodshell { fill: #257de0; stroke: #257de0 } .quickshell-gl { fill: #f47230; stroke: #f47230 } .quickshell-vk { fill: #00b894; stroke: #00b894 } .piso-c { fill: #9c9c9c; stroke: #9c9c9c }
.dot { stroke: #ffffff; stroke-width: 2 } .line { fill: none; stroke-width: 2; stroke-linejoin: round } rect { stroke: none }
@media (prefers-color-scheme: dark) { text { fill: #efefef } .s { fill: #9c9c9c } .bg { fill: #191919 } .grid { stroke: #383838 } .ref { stroke: #9c9c9c }
.bloodshell { fill: #338ced; stroke: #338ced } .quickshell-gl { fill: #e76624; stroke: #e76624 } .quickshell-vk { fill: #00a888; stroke: #00a888 } .dot { stroke: #191919 } .line { fill: none } }
</style>"""


def svg(w, h, body, title):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" aria-label="{title}">{STYLE}<rect class="bg" width="{w}" height="{h}"/>{body}</svg>\n'


def bar(x, y, w, h, cls):
    r = min(4, w / 2)
    return f'<path class="{cls}" stroke="none" style="stroke:none" d="M{x} {y}h{w - r:.1f}q{r} 0 {r} {r}v{h - 2 * r}q0 {r} -{r} {r}h-{w - r:.1f}z"/>'


def summary(content, scale):
    """Tres medidas, cada una con su escala: menos es mejor."""
    out, x, names = [], 16, ["bloodshell", *RIVALS]
    for label, scenario, field, div, unit in (("Memoria en reposo (PSS)", "idle", "pss_kb", 1024, "MB"), ("Arranque", "startup", "ms", 1, "ms"), ("CPU con 10 cambios por segundo", "hz10", "cpu_pct", 1, "%")):
        vals = [(n, statistics.median(v) / div) for n in names if (v := pick(content, scale, scenario, n, field))]
        if not vals:
            return None
        top = max(v for _, v in vals)
        out.append(f'<text class="t" x="{x}" y="28">{label}</text>')
        for i, (n, v) in enumerate(vals):
            y = 48 + i * 46
            w = max(3, 165 * v / top)
            out.append(f'<text class="s" x="{x}" y="{y + 8}">{NAMES[n]}</text>{bar(x, y + 14, w, 18, n)}<text x="{x + w + 7:.1f}" y="{y + 28}">{num(v)} {unit}</text>')
        x += 266
    return svg(800, 192, "".join(out), f"{CONTENT[content]} a escala {scale}: memoria, arranque y CPU")


def menu_chart(scale):
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    data = {(m, n): v for m in order for n in ["bloodshell", *RIVALS] if (v := [x for x in opens(scale, n, "atajo", m) if x])}
    if not data:
        return None
    top = max(p95(v) for v in data.values())
    step = 20 if top <= 120 else 50
    top = -(-top // step) * step
    X, W, y0 = 130, 630, 90
    pos = lambda v: X + W * v / top
    h = y0 + len(order) * 26 + 34
    out = ['<text class="t" x="16" y="26">Del atajo al menú en pantalla, mediana</text>']
    x = 16
    for n in ["bloodshell", *RIVALS]:
        out.append(f'<circle class="{n}" cx="{x + 5}" cy="48" r="5"/><text class="s" x="{x + 16}" y="52">{NAMES[n]}</text>')
        x += 40 + 7 * len(NAMES[n])
    for v in range(0, int(top) + 1, step):
        out.append(f'<line class="grid" x1="{pos(v):.1f}" x2="{pos(v):.1f}" y1="{y0 - 8}" y2="{h - 34}"/><text class="s" text-anchor="middle" x="{pos(v):.1f}" y="{h - 14}">{v}{" ms" if v == 0 else ""}</text>')
    out.append(f'<line class="ref" x1="{pos(30):.1f}" x2="{pos(30):.1f}" y1="{y0 - 8}" y2="{h - 34}"/><text class="s" x="{pos(30) + 6:.1f}" y="{y0 - 10}">Meta: 30 ms</text>')
    for i, m in enumerate(order):
        y = y0 + 13 + i * 26
        out.append(f'<text x="16" y="{y + 4}">{m}</text>')
        for n in [*reversed(RIVALS), "bloodshell"]:
            if v := data.get((m, n)):
                out.append(f'<circle class="{n} dot" style="stroke-width:2" cx="{pos(statistics.median(v)):.1f}" cy="{y}" r="6"/>')
    return svg(800, h, "".join(out), f"Tiempo para abrir cada menú a escala {scale}")


def long_chart():
    series = {n: [(r["minute"], r["pss_kb"] / 1024) for r in rows if r["scenario"] == "long" and r["name"] == n] for n in ["bloodshell", "quickshell-gl"]}
    series = {n: v for n, v in series.items() if len(v) > 1}
    if not series:
        return None
    top = max(v for s in series.values() for _, v in s)
    step = 50 if top <= 300 else 100
    top, end = -(-top // step) * step, max(s[-1][0] for s in series.values())
    X, Y, W, H = 48, 44, 560, 200
    px, py = lambda m: X + W * m / end, lambda v: Y + H - H * v / top
    out = ['<text class="t" x="16" y="26">Memoria durante el uso largo (PSS, MB)</text>']
    for v in range(0, int(top) + 1, step):
        out.append(f'<line class="grid" x1="{X}" x2="{X + W}" y1="{py(v):.1f}" y2="{py(v):.1f}"/><text class="s" text-anchor="end" x="{X - 8}" y="{py(v) + 4:.1f}">{v}</text>')
    for m in range(0, end + 1, 5 if end > 5 else 1):
        out.append(f'<text class="s" text-anchor="middle" x="{px(m):.1f}" y="{Y + H + 20}">{m}{" min" if m == 0 else ""}</text>')
    for n, s in series.items():
        out.append(f'<polyline class="{n} line" style="fill:none" points="{" ".join(f"{px(a):.1f},{py(b):.1f}" for a, b in s)}"/>')
        out.append(f'<circle class="{n} dot" cx="{px(s[-1][0]):.1f}" cy="{py(s[-1][1]):.1f}" r="5"/><text x="{px(s[-1][0]) + 12:.1f}" y="{py(s[-1][1]) + 4:.1f}">{NAMES[n]}: {num(s[-1][1], 0)} MB</text>')
    return svg(800, Y + H + 34, "".join(out), "Memoria minuto a minuto")


def machine():
    m = metas[-1]
    items = [("Procesador", f"{m['cpu']}, {m['cores']} núcleos"), ("Placa de video", "; ".join(m["gpu"]) or "ninguna"), ("Dibujo de Quickshell y del compositor", m["render"]), ("Sistema", f"{m['distro']}, Linux {m['kernel']}"),
             ("Compositor", m["compositor"]), ("Quickshell", m["quickshell"]), ("bloodshell", m["bloodshell"] + (" con cambios sin guardar" if m["changes"] else "")), ("Dotfiles", m["dots"] or "—"),
             ("Reposo y cambios por corrida", f"{m['idle_s']} s y {m['busy_s']} s"), ("Fecha", m["date"])]
    return table(["Qué", "Con qué se midió"], [list(i) for i in items])


charts = {f"{c}-{s}.svg": summary(c, s) for c in CONTENT for s in scales}
charts |= {f"menus-{s}.svg": menu_chart(s) for s in scales}
charts["largo.svg"] = long_chart()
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
