#!/usr/bin/env python3
"""Builds the tables and charts from the raw data of bench/run.

  bench/report.py FILE...               prints the tables
  bench/report.py --docs FILE...        puts them in docs/benchmarks.md, with the charts next to them
"""
import argparse, json, os, re, statistics

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("files", nargs="+")
p.add_argument("--docs", action="store_true")
o = p.parse_args()

metadata, rows, errors = [], [], []
for path in o.files:
    for r in map(json.loads, open(path)):
        if "meta" in r:
            metadata.append(r["meta"])
        elif "error" in r:
            errors.append(r)
        elif "key" not in r:
            rows.append(r)

NAMES = {"bloodshell": "bloodshell", "bloodshell-gpu": "bloodshell --gpu", "quickshell-gl": "Quickshell OpenGL", "quickshell-vk": "Quickshell Vulkan", "quickshell-sw": "Quickshell software"}
RIVALS = ["quickshell-gl", "quickshell-vk", "quickshell-sw"]
MENUS = {"control": "control center"}
SCENARIOS = {"idle": "Idle", "hz10": "10 changes per second", "hz60": "60 changes per second", "music": "Music", "hover": "Pointer along the bar", "volume": "Changing the volume",
             "calculator": "Clicking in the calculator", "scroll": "Scrolling the clipboard", "region": "Marking a region of the screen", "notifications": "20 notifications in a row",
             "two-idle": "Two monitors, idle", "two-hz10": "Two monitors, 10 changes per second"}
scales = [s for s in ("1.25", "1") if any(r["scale"] == s for r in rows)]


def pick(scale, scenario, name, field):
    return [r[field] for r in rows if (r["scale"], r["scenario"], r["name"]) == (scale, scenario, name) and r.get(field) is not None]


def middle(scale, scenario, name, field):
    v = pick(scale, scenario, name, field)
    return statistics.median(v) if v else None


def p95(v):
    return sorted(v)[max(0, -(-95 * len(v) // 100) - 1)]


def num(v, digits=None):
    if digits is None:
        digits = 0 if abs(v) >= 100 else 1 if abs(v) >= 10 else 2
    return f"{v:,.{digits}f}"


def suffix(unit):
    return unit if unit == "%" else f" {unit}"


def cell(v, div=1):
    return f"{num(statistics.median(v) / div)} ({num(p95(v) / div)})" if v else "—"


def opens(scale, name, how=None, menu=None):
    return [x["ms"] for r in rows if (r["scenario"], r["scale"], r["name"]) == ("menus", scale, name) for x in r["opens"] if (how is None or x["how"] == how) and (menu is None or x["menu"] == menu)]


def reactions(scale, name):
    return [x for r in rows if (r["scenario"], r["scale"], r["name"]) == ("reaction", scale, name) for x in r["times"]]


def table(head, body):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + " --- |" * len(head), *("| " + " | ".join(r) + " |" for r in body)]) + "\n"


def best(values):
    """The best Quickshell: the smallest value, and whose it is."""
    found = [(v, n) for n, v in values.items() if n in RIVALS and v is not None]
    return min(found) if found else None


def mode(name):
    return NAMES[name].split(" ", 1)[1]


def goals():
    body = []

    def row(scale, what, want, v, unit, div, met):
        """`v` has the value of each program; `met` says whether the goal is reached against another value."""
        if v["bloodshell"] is None or not (b := best(v)):
            return
        ours, usual = v["bloodshell"], v["quickshell-gl"]
        say = lambda x: f"{num(x / div)}{suffix(unit)}"
        apart = lambda x: f", {num(x / ours, 1)}× less" if ours and unit and what != "Idle CPU" else ""
        body.append([scale, what, want, say(ours), say(usual) + apart(usual) if usual is not None else "—", f"{say(b[0])}{apart(b[0])} ({mode(b[1])})", "yes" if met(ours, b[0]) else "**no**" + (", yes against the default" if usual is not None and met(ours, usual) else "")])

    for scale in scales:
        for what, scenario, field, want, unit, div in (("Memory (PSS)", "idle", "pss_kb", 4, "MB", 1024), ("Startup", "startup", "ms", 3, "ms", 1), ("CPU, 10 changes/s", "hz10", "cpu_pct", 3, "%", 1)):
            row(scale, what, f"{want}× less", {n: middle(scale, scenario, n, field) for n in NAMES}, unit, div, lambda a, b: b >= a * want)
        row(scale, "Idle CPU", "under 0.3%", {n: middle(scale, "idle", n, "cpu_pct") for n in NAMES}, "%", 1, lambda a, b: a < 0.3)
        for how in ("click", "shortcut"):
            v = {n: p95(x) if (x := [i for i in opens(scale, n, how) if i]) else None for n in NAMES}
            row(scale, f"Open a menu with {how}, p95", "30 ms or less, and less than Quickshell", v, "ms", 1, lambda a, b: a <= 30 and a < b)
    return table(["Scale", "Measure", "Goal", "bloodshell", "Quickshell as it comes", "Best Quickshell", "Met"], body)


def times_table():
    """What is measured in milliseconds. Median and p95."""
    body = []
    for scale in scales:
        for label, get in (("Startup", lambda n: pick(scale, "startup", n, "ms")), ("Startup with an empty disk cache", lambda n: pick(scale, "cold", n, "ms")),
                           ("From a workspace change to the bar", lambda n: [x for x in reactions(scale, n) if x]), ("From saving the config to the bar", lambda n: pick(scale, "reload", n, "ms")),
                           ("Open a menu with click", lambda n: [x for x in opens(scale, n, "click") if x]), ("Open a menu with shortcut", lambda n: [x for x in opens(scale, n, "shortcut") if x])):
            line = [cell(get(n)) for n in NAMES]
            if set(line) != {"—"}:
                body.append([scale, label, *line])
    return table(["Scale", "ms", *NAMES.values()], body)


def by_scenario(field, div=1):
    body = []
    for scale in scales:
        for s, label in SCENARIOS.items():
            line = [cell(pick(scale, s, n, field), div) for n in NAMES]
            if set(line) != {"—"}:
                body.append([scale, label, *line])
    return table(["Scale", "Scenario", *NAMES.values()], body)


def inside():
    body = []
    for scale in scales:
        for label, field, div in (("Private memory, MB", "private_kb", 1024), ("Threads", "threads", 1), ("Libraries loaded", "libraries", 1), ("Processes started", "children", 1), ("Memory of the card, MB", "gpu_kb", 1024)):
            line = [num(v / div) if (v := middle(scale, "idle", n, field)) is not None else "—" for n in NAMES]
            if set(line) != {"—"}:
                body.append([scale, label, *line])
    return table(["Scale", "Idle", *NAMES.values()], body)


def menus():
    body = []
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    for scale in scales:
        for m in order:
            for how in ("click", "shortcut"):
                line = [scale, MENUS.get(m, m), how]
                for n in NAMES:
                    v = opens(scale, n, how, m)
                    lost = sum(x is None for x in v)
                    v = [x for x in v if x]
                    line.append(cell(v) + (f", {lost} not opened" if lost else ""))
                if set(line[3:]) != {"—"}:
                    body.append(line)
    return table(["Scale", "Menu", "With", *NAMES.values()], body)


def painted():
    body = []
    for scale in scales:
        for s, label in (("pixels-idle", "Idle"), ("pixels-hz10", "10 changes per second"), ("pixels-music", "Music")):
            for what, field in (("frames/s", "commits_s"), ("pixels/s", "pixels_s")):
                line = [num(v, 0 if field == "pixels_s" else None) if (v := middle(scale, s, n, field)) is not None else "—" for n in NAMES]
                if set(line) != {"—"}:
                    body.append([scale, f"{label}, {what}", *line])
    return table(["Scale", "Scenario", *NAMES.values()], body)


def long():
    body = []
    for n in NAMES:
        v = [r for r in rows if r["scenario"] == "long" and r["name"] == n]
        if len(v) > 1:
            half = v[len(v) // 2]
            body.append([NAMES[n], str(v[-1]["minute"]), *(f"{num(x['pss_kb'] / 1024)} / {num(x['private_kb'] / 1024)}" for x in (v[0], v[1], half, v[-1])), f"{v[1]['fds']} → {v[-1]['fds']}", str(v[-1].get("rounds", 0))])
    return table(["Program", "Minutes", "At start", "Minute 1", "Halfway", "At end", "Descriptors", "Rounds"], body)


# ---------------------------------------------------------------- charts

INKS = {"bloodshell": "#dc1f3a", "bloodshell-gpu": "#dc1f3a", "quickshell-gl": "#d8d8d8", "quickshell-vk": "#8a8a8a", "quickshell-sw": "#d8d8d8"}
HOLLOW = {"bloodshell-gpu", "quickshell-sw"}
# What each row compares: the measure, scenario, field, divisor and unit.
MEASURES = [("memory", "idle", "pss_kb", 1024, "MB"), ("startup", "startup", "ms", 1, "ms"), ("CPU, 10 changes/s", "hz10", "cpu_pct", 1, "%"),
            ("CPU, 60 changes/s", "hz60", "cpu_pct", 1, "%"), ("CPU, music", "music", "cpu_pct", 1, "%"), ("CPU, 20 notifications", "notifications", "cpu_pct", 1, "%")]
MORE = [("CPU, pointer", "hover", "cpu_pct", 1, "%"), ("CPU, volume", "volume", "cpu_pct", 1, "%"), ("CPU, calculator", "calculator", "cpu_pct", 1, "%"), ("CPU, scrolling", "scroll", "cpu_pct", 1, "%"),
        ("CPU, marking a region", "region", "cpu_pct", 1, "%"), ("CPU, two monitors", "two-hz10", "cpu_pct", 1, "%")]


def compared(scale, measures):
    """Median of bloodshell against the best Quickshell median for each measure."""
    out = []
    for label, scenario, field, div, unit in measures:
        v = {n: middle(scale, scenario, n, field) for n in NAMES}
        if v["bloodshell"] and (b := best(v)):
            out.append((label, v["bloodshell"] / div, b[0] / div, unit))
    v = {n: p95(x) if (x := [i for i in opens(scale, n, "click") if i]) else None for n in NAMES}
    if v["bloodshell"] and (b := best(v)):
        out.append(("open a menu, p95", v["bloodshell"], b[0], "ms"))
    return out


def times(a, b):
    k = b / a
    return f"{num(k, 0 if k >= 10 else 1)}× less" if k >= 1 else f"{num(a / b, 1)}× more"


def rows_at(s, y, data, x=32):
    s.text(x, y, "measure", 12.5, ink.DIM)
    s.text(x + 196, y, "bloodshell", 12.5, ink.RED)
    s.text(x + 520, y, "best Quickshell (100%)", 12.5, ink.DIM, end=True)
    s.text(x + 750, y, "bloodshell", 12.5, ink.DIM, end=True)
    s.text(x + 856, y, "Quickshell", 12.5, ink.DIM, end=True)
    for i, (label, a, b, unit) in enumerate(data):
        t = y + 32 + i * 34
        s.text(x, t, label)
        s.bar(x + 196, t - 11, 324, a / b)
        s.text(x + 650, t, times(a, b), 14, ink.RED, end=True)
        s.text(x + 750, t, f"{num(a)}{suffix(unit)}", end=True)
        s.text(x + 856, t, f"{num(b)}{suffix(unit)}", 14, ink.SOFT, end=True)
    return y + 32 + len(data) * 34


def summary(scale):
    data = compared(scale, MEASURES + MORE)
    if not data:
        return None
    s = ink.Sheet(920, 100 + len(data) * 34, f"Full config at scale {scale}: bloodshell vs the best Quickshell")
    s.tab(32, 36, f"Full config, scale {scale}")
    rows_at(s, 74, data)
    return s.svg()


def cover(scale):
    """The README chart."""
    data = compared(scale, MEASURES)
    if len(data) < 2:
        return None
    s = ink.Sheet(920, 110 + len(data) * 34, "bloodshell performance vs Quickshell")
    memory, start = data[0], data[1]
    s.line(32, 46, [[times(memory[1], memory[2]).split()[0]], (" less memory and ", ink.SOFT), [times(start[1], start[2]).split()[0]], (" shorter startup than Quickshell, with the same configuration.", ink.SOFT)])
    rows_at(s, 88, data)
    return s.svg()


def programs(scale):
    """The five programs, side by side, in three measures."""
    parts = [("memory, MB", "idle", "pss_kb", 1024), ("startup, ms", "startup", "ms", 1), ("CPU, 10 changes/s, %", "hz10", "cpu_pct", 1)]
    data = [(label, {n: v / div for n in NAMES if (v := middle(scale, scenario, n, field)) is not None}) for label, scenario, field, div in parts]
    if not all(v for _, v in data):
        return None
    s = ink.Sheet(920, 84 + len(NAMES) * 34 + 16, f"The five programs at scale {scale}")
    s.tab(32, 36, f"Each way of drawing, scale {scale}")
    for i, n in enumerate(NAMES):
        s.text(32, 106 + i * 34, NAMES[n], 14, ink.RED if n.startswith("blood") else ink.WHITE)
    for k, (label, values) in enumerate(data):
        x, top = 240 + k * 224, max(values.values())
        s.text(x, 74, label, 12.5, ink.DIM)
        for i, n in enumerate(NAMES):
            if n in values:
                y, w = 95 + i * 34, max(3, 130 * values[n] / top)
                s.add(f'<rect x="{x}" y="{y}" width="{w:.1f}" height="14" fill="{ink.RED if n.startswith("blood") else ink.SOFT}"/>')
                s.text(x + w + 8, y + 11.5, num(values[n]), 13)
    return s.svg()


def dot(s, x, y, n):
    inner = f'fill="{ink.GROUND}" stroke="{INKS[n]}" stroke-width="2.4" r="4.8"' if n in HOLLOW else f'fill="{INKS[n]}" stroke="{ink.GROUND}" stroke-width="2" r="6"'
    s.add(f'<circle cx="{x:.1f}" cy="{y}" {inner}/>')


def menu_chart(scale):
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    data = {(m, n): v for m in order for n in NAMES if (v := [x for x in opens(scale, n, "shortcut", m) if x])}
    if not data:
        return None
    top = max(statistics.median(v) for v in data.values())
    step = 20 if top <= 120 else 50
    top = -(-top // step) * step
    X, W, y0 = 196, 676, 112
    pos = lambda v: X + W * v / top
    s = ink.Sheet(920, int(y0 + len(order) * 27 + 44), f"Time to open each menu at scale {scale}")
    s.tab(32, 36, "From shortcut to menu on screen, median")
    x = 32
    for n in NAMES:
        dot(s, x + 5, 66, n)
        x += 22 + s.text(x + 16, 70.5, NAMES[n], 12.5, ink.SOFT) + 12
    end = y0 + len(order) * 27
    for v in range(0, int(top) + 1, step):
        s.add(f'<path d="M{pos(v):.1f} {y0 - 8}V{end}" stroke="#1d1d1d"/>')
        tick = str(v) + (" ms" if v == 0 else "")
        s.text(pos(v) - (0 if v == 0 else ink.width(tick, 12.5) / 2), end + 22, tick, 12.5, ink.DIM)
    s.add(f'<path d="M{pos(30):.1f} {y0 - 8}V{end}" stroke="{ink.SOFT}" stroke-width="1.5" stroke-dasharray="6 4"/>')
    s.text(pos(30) + 8, y0 - 12, "goal: 30 ms", 12.5, ink.SOFT)
    for i, m in enumerate(order):
        y = y0 + 14 + i * 27
        s.text(32, y + 4.5, MENUS.get(m, m))
        for n in reversed(NAMES):
            if v := data.get((m, n)):
                dot(s, pos(statistics.median(v)), y, n)
    return s.svg()


def long_chart():
    series = {n: [(r["minute"], r["pss_kb"] / 1024) for r in rows if r["scenario"] == "long" and r["name"] == n] for n in NAMES}
    series = {n: v for n, v in series.items() if len(v) > 1}
    if not series:
        return None
    top = max(v for s in series.values() for _, v in s)
    step = 50 if top <= 300 else 100
    top, end = -(-top // step) * step, max(s[-1][0] for s in series.values())
    X, Y, W, H = 72, 70, 580, 210
    px, py = lambda m: X + W * m / end, lambda v: Y + H - H * v / top
    s = ink.Sheet(920, Y + H + 44, "Memory during long use")
    s.tab(32, 36, "Memory during long use, PSS in MB")
    for v in range(0, int(top) + 1, step):
        s.add(f'<path d="M{X} {py(v):.1f}h{W}" stroke="#1d1d1d"/>')
        s.text(X - 10, py(v) + 4.5, str(v), 12.5, ink.DIM, end=True)
    for m in range(0, end + 1, 5 if end > 5 else 1):
        s.text(px(m) - (0 if m == 0 else ink.width(str(m), 12.5) / 2), Y + H + 24, f"{m}" + (" min" if m == 0 else ""), 12.5, ink.DIM)
    labels = []
    for n, v in series.items():
        s.add(f'<polyline fill="none" stroke="{INKS[n]}" stroke-width="2" stroke-linejoin="round"{' stroke-dasharray="5 4"' if n in HOLLOW else ""} points="{" ".join(f"{px(a):.1f},{py(b):.1f}" for a, b in v)}"/>')
        dot(s, px(v[-1][0]), round(py(v[-1][1]), 1), n)
        labels.append([py(v[-1][1]) + 4.5, f"{NAMES[n]}, {num(v[-1][1], 0)} MB"])
    # Two lines that end together do not write on top of each other.
    labels.sort()
    for i, (y, label) in enumerate(labels):
        if i and y < labels[i - 1][0] + 18:
            labels[i][0] = labels[i - 1][0] + 18
        s.text(X + W + 14, labels[i][0], label)
    return s.svg()


def machine():
    m = metadata[-1]
    items = [("Processor", f"{m['cpu']}, {m['cores']} cores"), ("Graphics card", "; ".join(m["gpu"]) or "none"), ("Rendering of Quickshell and the compositor", m["render"]), ("System", f"{m['distro']}, Linux {m['kernel']}"),
             ("Compositor", m["compositor"]), ("Quickshell", m["quickshell"]), ("bloodshell", m["bloodshell"] + (" with unsaved changes" if m["changes"] else "")), ("Dotfiles", m["dots"]),
             ("Idle and changes per run", f"{m['idle_s']} s and {m['busy_s']} s"), ("Date", m["date"])]
    return table(["What", "Measured with"], [list(i) for i in items])


charts = {}
if o.docs:
    import ink
    charts = {f"full-{s}.svg": summary(s) for s in scales}
    charts |= {f"programs-{s}.svg": programs(s) for s in scales}
    charts |= {f"menus-{s}.svg": menu_chart(s) for s in scales}
    charts |= {"long.svg": long_chart(), "overview.svg": cover(scales[0])}
charts = {k: v for k, v in charts.items() if v}


def image(name, alt):
    return f"![{alt}](benchmarks/{name})\n" if o.docs and name in charts else ""


def has(*scenarios):
    return any(r["scenario"] in scenarios for r in rows)


first = scales[0]
out = [f"## Goals\n\n{goals()}", image(f"full-{first}.svg", f"bloodshell and the best Quickshell at scale {first}"), image(f"programs-{first}.svg", f"The five programs at scale {first}"), f"## Machine\n\n{machine()}"]
out.append(f"## Times\n\nIn milliseconds: median and, in parentheses, p95.\n\n{times_table()}")
if has(*SCENARIOS):
    out.append(f"## CPU\n\nPercentage of one core, with the children. Median of the runs and, in parentheses, p95.\n\n{by_scenario('cpu_pct')}")
    out.append(f"## Memory\n\nPSS with the children, in MB, at the end of each scenario of the same life.\n\n{by_scenario('pss_kb', 1024)}\n{inside()}")
    out.append(f"## What it costs the compositor\n\nCPU of Sway, as a percentage of one core.\n\n{by_scenario('compositor_pct')}")
    out.append(f"## Wakeups\n\nTimes per second that it wakes up the processor.\n\n{by_scenario('wakeups_s')}")
if has("menus"):
    out.append(f"## Opening each menu\n\nFrom the click, or from launching the shortcut's command, until the screen changes. Median and p95, in ms.\n\n{image(f'menus-{first}.svg', 'Time to open each menu')}\n{menus()}")
if has("pixels-idle"):
    out.append(f"## Repainted pixels\n\nWhat each one declares to the compositor.\n\n{painted()}")
if has("long"):
    out.append(f"## Long use\n\nWorkspace changes, notifications, music and the 12 menus in a row, in rounds. PSS / private, in MB.\n\n{image('long.svg', 'Memory during long use')}\n{long()}")
# A run that failed and then succeeded when repeated also counts.
if errors:
    out.append("## Runs that failed\n\n" + table(["Scale", "Program", "Error"], [[e.get("scale", ""), str(e.get("name", "")), e["error"]] for e in errors]))
bad = [r for r in rows if r.get("changed") is False]
if bad:
    out.append("## No change on screen\n\nThe control screenshot did not see the change in: " + ", ".join(sorted({f"{NAMES[r['name']]}, {SCENARIOS[r['scenario']].lower()} at {r['scale']}" for r in bad})) + ".\n")
text = re.sub(r"\n{3,}", "\n\n", "\n".join(out))
if o.docs:
    os.makedirs(f"{ROOT}/docs/benchmarks", exist_ok=True)
    for old in os.listdir(f"{ROOT}/docs/benchmarks"):
        os.remove(f"{ROOT}/docs/benchmarks/{old}")
    for name, body in charts.items():
        open(f"{ROOT}/docs/benchmarks/{name}", "w").write(body)
    path = f"{ROOT}/docs/benchmarks.md"
    page = open(path).read()
    a, b = page.index("<!-- data -->") + 13, page.index("<!-- /data -->")
    open(path, "w").write(page[:a] + "\n\n" + text + "\n" + page[b:])
else:
    print(text)
