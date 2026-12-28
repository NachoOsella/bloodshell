#!/usr/bin/env python3
"""Builds the tables and charts from the raw data of bench/run.

There are two comparisons and they are never mixed: the programs that draw with the CPU and the ones that draw with the
graphics card. Each one has its goals, its tables and its charts.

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

NAMES = {"bloodshell": "bloodshell --cpu", "bloodshell-gpu": "bloodshell", "quickshell-sw": "Quickshell software", "quickshell-gl": "Quickshell OpenGL", "quickshell-vk": "Quickshell Vulkan"}
# Each comparison: the title, ours, and the Quickshells it is compared with, one by one.
GROUPS = {"cpu": ("Drawing with the CPU", "bloodshell", ["quickshell-sw"]), "gpu": ("Drawing with the graphics card", "bloodshell-gpu", ["quickshell-gl", "quickshell-vk"])}
AS_IT_COMES = ("Without touching anything", "bloodshell-gpu", ["quickshell-gl"])
MENUS = {"control": "control center"}
SCENARIOS = {"idle": "Idle", "hz10": "10 changes per second", "hz60": "60 changes per second", "music": "Music", "hover": "Pointer along the bar", "volume": "Changing the volume",
             "calculator": "Clicking in the calculator", "scroll": "Scrolling the clipboard", "region": "Marking a region of the screen", "notifications": "20 notifications in a row",
             "two-idle": "Two monitors, idle", "two-hz10": "Two monitors, 10 changes per second"}
# What is seen of each scenario: the field, the column, the divisor and the unit.
LOAD = [("cpu_pct", "CPU of the bar, %", 1, "%"), ("compositor_pct", "CPU of COMP, %", 1, "%"), ("cpu_sum", "CPU of both, %", 1, "%"), ("card_pct", "Card, bar, %", 1, "%"), ("compositor_card_pct", "Card, COMP, %", 1, "%"),
        ("pss_kb", "PSS, MB", 1024, "MB"), ("gpu_kb", "Memory of the card, MB", 1024, "MB")]
COMP = "Hyprland" if metadata and "hyprland" in metadata[-1]["compositor"].lower() else "Sway"
LOAD = [(f, label.replace("COMP", COMP), div, unit) for f, label, div, unit in LOAD]
for r in rows:
    if "compositor_pct" in r:
        r["cpu_sum"] = r["cpu_pct"] + r["compositor_pct"]
    for field in ("card", "compositor_card"):
        if r.get(field):  # the engines of the card are added up, like the cores of the processor
            r[field + "_pct"] = sum(v for k, v in r[field].items() if k != "closed")
# A run that was cut short can leave a scenario with one program: there is nothing to compare it with.
alone = {(r["scale"], r["scenario"]) for r in rows} - {(r["scale"], r["scenario"]) for r in rows for q in rows if (r["scale"], r["scenario"]) == (q["scale"], q["scenario"]) and r["name"] != q["name"]}
rows = [r for r in rows if (r["scale"], r["scenario"]) not in alone]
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
    if not body:
        return "Not measured.\n"
    return "\n".join(["| " + " | ".join(head) + " |", "|" + " --- |" * len(head), *("| " + " | ".join(r) + " |" for r in body)]) + "\n"


def clicks(scale, name, how, menu=None):
    return [x for x in opens(scale, name, how, menu) if x]


# What is measured in milliseconds.
TIMES = [("Startup", lambda s, n: pick(s, "startup", n, "ms")), ("Startup with an empty disk cache", lambda s, n: pick(s, "cold", n, "ms")),
         ("From a workspace change to the bar", lambda s, n: [x for x in reactions(s, n) if x]), ("From saving the config to the bar", lambda s, n: pick(s, "reload", n, "ms")),
         ("Open a menu with click", lambda s, n: clicks(s, n, "click")), ("Open a menu with shortcut", lambda s, n: clicks(s, n, "shortcut"))]


def factor(ours, theirs):
    """How many times less ours is, or more."""
    if not ours or not theirs:
        return ""
    if 1 / 1.05 < theirs / ours < 1.05:
        return "about equal"
    return f"{num(theirs / ours, 1)}× less" if theirs >= ours else f"{num(ours / theirs, 1)}× more"


def against(a, b, div, unit):
    """The value of a rival and how far it is from ours."""
    if b is None:
        return "—"
    apart = factor(a, b)
    return f"{num(b / div)}{suffix(unit)}" + (f", {apart}" if apart else "")


def losses():
    """Everything where bloodshell uses or takes more than a Quickshell of its group. One row for each, without choosing."""
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    body, compared = [], 0
    for title, ours, rivals in GROUPS.values():
        for scale in scales:
            measures = [(SCENARIOS[s], label.rsplit(",", 1)[0], lambda n, s=s, f=f: pick(scale, s, n, f), div, unit) for s in SCENARIOS for f, label, div, unit in LOAD]
            measures += [(label, "Time", lambda n, get=get: get(scale, n), 1, "ms") for label, get in TIMES]
            measures += [(f"Open {MENUS.get(m, m)}, {how}", "Time", lambda n, m=m, how=how: clicks(scale, n, how, m), 1, "ms") for m in order for how in ("click", "shortcut")]
            if scale == scales[0]:
                measures += [("Long use, at the end", what, lambda n, f=f: [r[f] for r in rows if r["scenario"] == "long" and r["name"] == n and r.get(f) is not None][-1:], 1024, "MB") for f, what in (("pss_kb", "PSS"), ("gpu_kb", "Memory of the card"))]
            for where, what, get, div, unit in measures:
                for rival in rivals:
                    if not (a := get(ours)) or not (b := get(rival)):
                        continue
                    compared += 1
                    x, y = statistics.median(a), statistics.median(b)
                    if x > y and num(x / div) != num(y / div):
                        sure = "one run only" if min(len(a), len(b)) < 2 else "yes" if min(a) > max(b) else "the runs overlap"
                        body.append([title, scale, where, what, f"{num(x / div)}{suffix(unit)}", f"{num(y / div)}{suffix(unit)} ({NAMES[rival]})", factor(x, y), sure])
    return table(["Comparison", "Scale", "Where", "What", "bloodshell", "Quickshell", "Difference", "In every run"], body) if body else "In none of the measures.\n", len(body), compared


def goals(ours, rivals, scale):
    body = []

    def row(what, want, get, unit, div, met):
        v = {n: get(n) for n in [ours, *rivals]}
        if v[ours] is None:
            return
        verdict = ["—" if v[n] is None else "yes" if met(v[ours], v[n]) else "**no**" for n in rivals]
        body.append([what, want, f"{num(v[ours] / div)}{suffix(unit)}", *(x for n, k in zip(rivals, verdict) for x in (against(v[ours], v[n], div, unit), k))])

    for what, scenario, field, want, unit, div in (("Memory (PSS)", "idle", "pss_kb", 4, "MB", 1024), ("Startup", "startup", "ms", 3, "ms", 1), ("CPU of the bar, 10 changes/s", "hz10", "cpu_pct", 3, "%", 1)):
        row(what, f"{want}× less", lambda n: middle(scale, scenario, n, field), unit, div, lambda a, b: b >= a * want)
    row("Idle CPU of the bar", "under 0.3%", lambda n: middle(scale, "idle", n, "cpu_pct"), "%", 1, lambda a, b: a < 0.3)
    for how in ("click", "shortcut"):
        row(f"Open a menu with {how}, p95", "30 ms or less, and less than Quickshell", lambda n: p95(x) if (x := clicks(scale, n, how)) else None, "ms", 1, lambda a, b: a <= 30 and a < b)
    return table(["Measure", "Goal", NAMES[ours], *(x for n in rivals for x in (NAMES[n], "Met"))], body)


def times_table(names, scale):
    body = []
    for label, get in TIMES:
        line = [cell(get(scale, n)) for n in names]
        if set(line) != {"—"}:
            body.append([label, *line])
    return table(["ms", *(NAMES[n] for n in names)], body)


def load_table(names, scale):
    """Each scenario, one row per program. What was not measured is a dash: it is not a zero."""
    body = []
    for s, label in SCENARIOS.items():
        for n in names:
            if pick(scale, s, n, "cpu_pct"):
                body.append([label, NAMES[n], *(cell(pick(scale, s, n, f), div) for f, _, div, _ in LOAD)])
    return table(["Scenario", "Program", *(label for _, label, _, _ in LOAD)], body)


def inside(names, scale):
    body = []
    for label, scenario, field, div in (("Private memory, MB", "idle", "private_kb", 1024), ("Threads", "idle", "threads", 1), ("Libraries loaded", "idle", "libraries", 1), ("Processes started", "idle", "children", 1),
                                        ("Wakeups/s", "idle", "wakeups_s", 1), ("Wakeups/s, 10 changes per second", "hz10", "wakeups_s", 1), ("Wakeups/s, marking a region", "region", "wakeups_s", 1),
                                        *((f"{when}, {what}", s, f, 1) for when, s in (("Idle", "pixels-idle"), ("10 changes per second", "pixels-hz10"), ("Music", "pixels-music")) for what, f in (("frames/s", "commits_s"), ("pixels/s", "pixels_s")))):
        line = [num(v / div, 0 if field == "pixels_s" else None) if (v := middle(scale, scenario, n, field)) is not None else "—" for n in names]
        if set(line) != {"—"}:
            body.append([label, *line])
    return table(["Inside", *(NAMES[n] for n in names)], body)


def menus(names, scale):
    body = []
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    for m in order:
        for how in ("click", "shortcut"):
            line = [MENUS.get(m, m), how]
            for n in names:
                v = opens(scale, n, how, m)
                lost = sum(x is None for x in v)
                line.append(cell([x for x in v if x]) + (f", {lost} not opened" if lost else ""))
            if set(line[2:]) != {"—"}:
                body.append(line)
    return table(["Menu", "With", *(NAMES[n] for n in names)], body)


def long(names):
    body = []
    for n in names:
        v = [r for r in rows if r["scenario"] == "long" and r["name"] == n]
        if len(v) > 1:
            card = lambda r: num(r["gpu_kb"] / 1024) if "gpu_kb" in r else "—"
            body.append([NAMES[n], str(v[-1]["minute"]), *(num(x["pss_kb"] / 1024) for x in (v[0], v[1], v[len(v) // 2], v[-1])), f"{card(v[0])} → {card(v[-1])}", f"{v[1]['fds']} → {v[-1]['fds']}", str(v[-1].get("rounds", 0))])
    return table(["Program", "Minutes", "PSS at start, MB", "Minute 1", "Halfway", "At end", "Memory of the card", "Descriptors", "Rounds"], body) if body else ""


def usual(scale):
    """What someone who installs each one and touches nothing gets."""
    _, ours, (rival,) = AS_IT_COMES
    body = []
    for s in ("idle", "hz10", "region"):
        for f, label, div, unit in LOAD:
            a, b = middle(scale, s, ours, f), middle(scale, s, rival, f)
            if a is not None and b is not None and (s != "region" or f != "pss_kb"):
                body.append([scale, f"{SCENARIOS[s]}: {label.rsplit(',', 1)[0]}", f"{num(a / div)}{suffix(unit)}", f"{num(b / div)}{suffix(unit)}", factor(a, b) if num(a / div) != num(b / div) else ""])
    for label, get in TIMES:
        if (a := get(scale, ours)) and (b := get(scale, rival)):
            a, b = statistics.median(a), statistics.median(b)
            body.append([scale, label, f"{num(a)} ms", f"{num(b)} ms", factor(a, b)])
    return body


# ---------------------------------------------------------------- charts

INKS = {"bloodshell": "#dc1f3a", "bloodshell-gpu": "#dc1f3a", "quickshell-gl": "#d8d8d8", "quickshell-vk": "#8a8a8a", "quickshell-sw": "#d8d8d8"}


def stacked(names, scale, title, bar, comp):
    """Per scenario and program: the part of the bar, solid, and the part of the compositor, outlined."""
    data = []
    for s, label in SCENARIOS.items():
        v = [(n, middle(scale, s, n, bar), middle(scale, s, n, comp)) for n in names]
        if all(x is not None for _, *p in v for x in p):
            data.append((label, v))
    if not data:
        return None
    top = max(a + b for _, v in data for _, a, b in v) or 1
    step = 15 * len(names) + 15
    s = ink.Sheet(920, 104 + len(data) * step, f"{title}, scale {scale}")
    s.tab(32, 36, f"{title}, scale {scale}")
    x = 32
    for n in names:
        s.add(f'<rect x="{x}" y="60" width="12" height="12" fill="{INKS[n]}"/>')
        x += 18 + s.text(x + 18, 70.5, NAMES[n], 12.5, ink.SOFT) + 20
    s.add(f'<rect x="{x + .75}" y="60.75" width="10.5" height="10.5" fill="none" stroke="{ink.SOFT}" stroke-width="1.5"/>')
    s.text(x + 18, 70.5, f"outlined: {COMP}", 12.5, ink.SOFT)
    for i, (label, v) in enumerate(data):
        y = 92 + i * step
        s.text(32, y + 7.5 * len(names) + 4, label, 12.5)
        for k, (n, a, b) in enumerate(v):
            t, w, u = y + k * 15, 470 * a / top, 470 * b / top
            s.add(f'<rect x="300" y="{t}" width="{w:.1f}" height="11" fill="{INKS[n]}"/>')
            if u > 1.5:
                s.add(f'<rect x="{300 + w + .75:.1f}" y="{t + .75}" width="{u - 1.5:.1f}" height="9.5" fill="none" stroke="{INKS[n]}" stroke-width="1.5"/>')
            s.text(300 + w + u + 8, t + 10, f"{num(a)} + {num(b)}", 12)
    return s.svg()


def compared(scale, ours, rival, both=False):
    """Median of ours against that of one Quickshell."""
    cpu = ("cpu_sum", f" with {COMP}") if both else ("cpu_pct", "")
    out = []
    for label, get, div, unit in (
        ("memory (PSS)", lambda n: middle(scale, "idle", n, "pss_kb"), 1024, "MB"),
        ("private memory", lambda n: middle(scale, "idle", n, "private_kb"), 1024, "MB"),
        ("startup", lambda n: middle(scale, "startup", n, "ms"), 1, "ms"),
        ("open a menu, p95", lambda n: p95(x) if (x := clicks(scale, n, "shortcut")) else None, 1, "ms"),
        ("workspace reaction", lambda n: statistics.median(x) if (x := [i for i in reactions(scale, n) if i]) else None, 1, "ms"),
        ("config reload", lambda n: middle(scale, "reload", n, "ms"), 1, "ms"),
        ("CPU, 10 changes/s", lambda n: middle(scale, "hz10", n, cpu[0]), 1, "%"),
        ("CPU, pointer hover", lambda n: middle(scale, "hover", n, cpu[0]), 1, "%"),
        ("CPU, scrolling", lambda n: middle(scale, "scroll", n, cpu[0]), 1, "%"),
        ("CPU, region", lambda n: middle(scale, "region", n, cpu[0]), 1, "%"),
        ("GPU, bar region", lambda n: middle(scale, "region", n, "card_pct"), 1, "%"),
    ):
        a, b = get(ours), get(rival)
        if a and b:
            out.append((label, a / div, b / div, unit))
    return out


def rows_at(s, y, data, ours, rival, x=32):
    s.text(x, y, "measure", 12.5, ink.DIM)
    s.text(x + 520, y, f"{NAMES[rival]} = 100%", 12.5, ink.DIM, end=True)
    s.text(x + 750, y, NAMES[ours], 12.5, ink.DIM, end=True)
    s.text(x + 870, y, NAMES[rival].replace("Quickshell", "QS"), 12.5, ink.DIM, end=True)
    for i, (label, a, b, unit) in enumerate(data):
        t = y + 32 + i * 34
        s.text(x, t, label)
        s.bar(x + 196, t - 11, 324, a / b)
        s.text(x + 632, t, factor(a, b), 14, ink.RED, end=True)
        s.text(x + 750, t, f"{num(a)}{suffix(unit)}", end=True)
        s.text(x + 870, t, f"{num(b)}{suffix(unit)}", 14, ink.SOFT, end=True)


def cover(scale):
    """The README chart: what each one gives without touching anything."""
    _, ours, (rival,) = AS_IT_COMES
    data = compared(scale, ours, rival, both=True)
    if len(data) < 2:
        return None
    s = ink.Sheet(920, 110 + len(data) * 34, "bloodshell and Quickshell as they come")
    s.tab(32, 42, f"As they come: bloodshell with Vulkan, Quickshell with OpenGL. CPU with {COMP}")
    rows_at(s, 88, data, ours, rival)
    return s.svg()


def dot(s, x, y, n):
    s.add(f'<circle cx="{x:.1f}" cy="{y}" fill="{INKS[n]}" stroke="{ink.GROUND}" stroke-width="2" r="6"/>')


def menu_chart(names, scale):
    order = list(dict.fromkeys(x["menu"] for r in rows if r["scenario"] == "menus" for x in r["opens"]))
    data = {(m, n): v for m in order for n in names if (v := [x for x in opens(scale, n, "shortcut", m) if x])}
    if not data:
        return None
    top = max(statistics.median(v) for v in data.values())
    step = 20 if top <= 120 else 50
    top = -(-top // step) * step
    X, W, y0 = 196, 676, 112
    pos = lambda v: X + W * v / top
    s = ink.Sheet(920, int(y0 + len(order) * 27 + 44), f"Time to open each menu at scale {scale}")
    s.tab(32, 36, f"From shortcut to menu on screen, median, scale {scale}")
    x = 32
    for n in names:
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
        for n in reversed(names):
            if v := data.get((m, n)):
                dot(s, pos(statistics.median(v)), y, n)
    return s.svg()


def long_chart(names):
    series = {n: [(r["minute"], r["pss_kb"] / 1024) for r in rows if r["scenario"] == "long" and r["name"] == n] for n in names}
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
        s.add(f'<polyline fill="none" stroke="{INKS[n]}" stroke-width="2" stroke-linejoin="round" points="{" ".join(f"{px(a):.1f},{py(b):.1f}" for a, b in v)}"/>')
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
    items = [("Processor", f"{m['cpu']}, {m['cores']} cores"), ("Graphics card", "; ".join(m["gpu"]) or "none"), ("The compositor draws with", m["render"]), ("System", f"{m['distro']}, Linux {m['kernel']}"),
             ("Compositor", m["compositor"]), ("Quickshell", m["quickshell"]), ("bloodshell", m["bloodshell"] + (" with unsaved changes" if m["changes"] else "")), ("Dotfiles", m["dots"]),
             ("Idle and changes per run", f"{m['idle_s']} s and {m['busy_s']} s"), ("Date", m["date"])]
    return table(["What", "Measured with"], [list(i) for i in items])


charts = {}
if o.docs:
    import ink
    for key, (_, ours, rivals) in GROUPS.items():
        names = [ours, *rivals]
        for scale in scales:
            charts |= {f"{key}-use-{scale}.svg": stacked(names, scale, "CPU, % of one core", "cpu_pct", "compositor_pct"), f"{key}-card-{scale}.svg": stacked(names, scale, "Graphics card, % of the time", "card_pct", "compositor_card_pct"),
                       f"{key}-menus-{scale}.svg": menu_chart(names, scale)}
        charts[f"{key}-long.svg"] = long_chart(names)
    charts["overview.svg"] = cover(scales[0])
charts = {k: v for k, v in charts.items() if v}


def image(name, alt):
    return f"![{alt}](benchmarks/{name})\n" if o.docs and name in charts else ""


def comparison(key):
    title, ours, rivals = GROUPS[key]
    names = [ours, *rivals]
    if not any(r["name"] == ours for r in rows):
        return ""
    part = [f"## {title}\n\n{NAMES[ours]} against {' and, separately, '.join(NAMES[n] for n in rivals)}.\n"]
    for scale in scales:
        part += [f"### {title}: scale {scale}\n\n{goals(ours, rivals, scale)}", f"In milliseconds: median and, in parentheses, p95.\n\n{times_table(names, scale)}",
                 image(f"{key}-use-{scale}.svg", f"CPU of the bar and of {COMP} in each scenario"), image(f"{key}-card-{scale}.svg", f"Use of the graphics card by the bar and by {COMP}"),
                 f"Median of the runs and, in parentheses, p95. CPU is a percentage of one core; card, of the time.\n\n{load_table(names, scale)}",
                 image(f"{key}-menus-{scale}.svg", "Time to open each menu"), f"<details><summary>Each menu, in ms, and what is inside</summary>\n\n{menus(names, scale)}\n{inside(names, scale)}\n</details>\n"]
    if t := long(names):
        part.append(f"### {title}: long use\n\nWorkspace changes, notifications, music and the 12 menus in a row, in rounds.\n\n{image(f'{key}-long.svg', 'Memory during long use')}\n{t}")
    return "\n".join(part)


lost, many, compared_ = losses()
out = [f"## Where bloodshell loses\n\nIn {many} of the {compared_} comparisons of medians, each program with the ones of its group. \"In every run\" says whether its best run was worse than the worst one of Quickshell.\n\n{lost}",
       f"## Machine\n\n{machine()}", comparison("cpu"), comparison("gpu")]
if body := [x for s in scales for x in usual(s)]:
    out.append(f"## Without touching anything\n\nWhat each one does when installed: both draw with the graphics card.\n\n{table(['Scale', 'Measure', 'bloodshell', 'Quickshell OpenGL', 'bloodshell uses'], body)}")
# A run that failed and then succeeded when repeated also counts.
if errors:
    out.append("## Runs that failed\n\n" + table(["Scale", "Program", "Error"], [[e.get("scale", ""), str(e.get("name", "")), e["error"]] for e in errors]))
if vanished := sorted({f"{NAMES[r['name']]}, {SCENARIOS[r['scenario']].lower()}" for r in rows for f in ("card", "compositor_card") if (r.get(f) or {}).get("closed")}):
    out.append("## Clients of the card that closed\n\nIn these scenarios some client of the card closed while measuring. It is looked at four times per second, so up to the last quarter of a second of each one is not counted: " + "; ".join(vanished) + ".\n")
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
