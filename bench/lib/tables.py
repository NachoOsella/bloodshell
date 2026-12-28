"""Numbers and Markdown tables, the same for size.py, micro.py, mem.py and compare.py.

A result becomes flat rows, `{name: (value, unit)}`, and two of them become a comparison.
"""
import hashlib, json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BINARY = os.path.join(ROOT, "build/bloodshell")


def binaries(parser, paths):
    """One or two binaries, as (label, path). Without any, the one that tools/build.sh leaves."""
    paths = paths or [BINARY]
    if len(paths) > 2:
        parser.error("one binary, or BEFORE and AFTER")
    for path in paths:
        if not (os.path.isfile(path) and os.access(path, os.X_OK)):
            parser.error(f"{path} is not a program: build it with tools/build.sh, or say where it is")
    return list(zip(("before", "after"), map(os.path.abspath, paths))) if len(paths) == 2 else [("now", os.path.abspath(paths[0]))]


def digest(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def number(value, unit, sign=False):
    if value is None:
        return "-"
    plus = "+" if sign else ""
    if unit in ("ms", "Mi"):
        return f"{value:{plus},.2f} {unit}"
    return f"{value:{plus},.0f} {unit}".rstrip()


def change(before, after):
    """The percentage, or None if there is nothing to divide by."""
    return None if before is None or after is None or not before else 100 * (after - before) / before


def compare(before, after):
    """{name: {before, after, delta, pct, unit}}, in the order of the first, and then what only the second has."""
    out = {}
    for name in [*before, *(n for n in after if n not in before)]:
        a, b = before.get(name, (None, ""))[0], after.get(name, (None, ""))[0]
        unit = (before.get(name) or after.get(name))[1]
        out[name] = {"before": a, "after": b, "delta": None if a is None or b is None else b - a, "pct": change(a, b), "unit": unit}
    return out


def table(head, rows):
    """Markdown whose columns are also aligned in a terminal: the first to the left, and numbers to the right."""
    rows = [[str(c) for c in r] for r in rows]
    wide = [max(len(r[i]) for r in [head, *rows]) for i in range(len(head))]

    def line(cells):
        return "| " + " | ".join(c.ljust(w) if i == 0 else c.rjust(w) for i, (c, w) in enumerate(zip(cells, wide))) + " |"
    rule = "|" + "|".join("-" * (w + 2) if i == 0 else "-" * (w + 1) + ":" for i, w in enumerate(wide)) + "|"
    return "\n".join([line(head), rule, *map(line, rows)])


def comparison(rows, first="metric"):
    """The table of `compare`. A row with `noise` moved less than what it moves by itself: it is marked with ~."""
    out = []
    for name, r in rows.items():
        pct = "-" if r["pct"] is None else f"{r['pct']:+.1f}%" + ("~" if r.get("noise") else "")
        if r["delta"] is None:
            pct = "gone" if r["after"] is None else "new"
        out.append([name, number(r["before"], r["unit"]), number(r["after"], r["unit"]), number(r["delta"], r["unit"], True), pct])
    return table([first, "before", "after", "delta", "change"], out)


def write_json(value):
    json.dump(value, sys.stdout, indent=2, ensure_ascii=False)
    print()
