"""Print the daily bar comparison as Markdown. Usage: python3 bench/bar_report.py RESULTS.jsonl"""
import json, statistics, sys
from collections import defaultdict

SCENARIOS = {"idle": "Idle", "hover": "Pointer", "music": "Music", "hz10": "10 changes/s", "hz60": "60 changes/s"}


def startup_memory(meta, rows):
    builds = list(meta["binaries"])
    print("\n| Measure | " + " | ".join(b.capitalize() for b in builds) + " |")
    print("| --- |" + " ---: |" * len(builds))
    starts = [[r["ms"] for r in rows if r["scenario"] == "startup" and r["build"] == b and r["run"] >= 0] for b in builds]
    if any(len(s) != 10 for s in starts):
        sys.exit("incomplete startup samples")
    print("| Startup, ms | " + " | ".join(f"{statistics.median(s):.1f}" for s in starts) + " |")
    for field, label in (("pss_kb", "Idle PSS, MB"), ("gpu_kb", "Idle GPU memory, MB")):
        cells = [statistics.median(r[field] for r in rows if r["scenario"] == "idle" and r["build"] == b) / 1024 for b in builds]
        print(f"| {label} | " + " | ".join(f"{c:.1f}" for c in cells) + " |")


def gpu_bar(meta, rows):
    builds = list(meta["binaries"])
    print("Each cell shows " + " → ".join(builds) + ". All loads are percentages.\n")
    print("| Activity | Bar GPU | Compositor GPU | Combined GPU | Bar CPU | Combined CPU | Frames |")
    print("| --- |" + " ---: |" * 6)
    for key, label in SCENARIOS.items():
        cells = [[] for _ in range(6)]
        for build in builds:
            sample = [r for r in rows if r["build"] == build and r["scenario"] == key]
            if sorted(r["run"] for r in sample) != list(range(meta["rounds"])):
                sys.exit(f"incomplete results for {build} {key}")
            readings = []
            for r in sample:
                cards = [r["card"], r["compositor_card"]]
                if ("drawing: CPU" in r["driver"] or "not loaded" in r["driver"]) and cards[0] == {"closed": 0}:
                    cards[0] = {"none": 0.0}  # it never opened the card
                if any(not card or not card.keys() - {"closed"} or card.get("closed") for card in cards):
                    sys.exit(f"missing or incomplete DRM counters for {build} {key}")
                bar, compositor = [sum(v for k, v in card.items() if k != "closed") for card in cards]
                readings.append((bar, compositor, bar + compositor, r["cpu_pct"],
                                 r["cpu_pct"] + r["compositor_pct"], r["frames"]))
            for i, values in enumerate(zip(*readings)):
                value = statistics.median(values)
                cells[i].append(f"{value:g}" if i == 5 else f"{value:.3f}")
        print("| " + label + " | " + " | ".join(" → ".join(c) for c in cells) + " |")


def workspaces(meta, rows):
    print("| GPU drawing | Before | After |")
    print("| --- | ---: | ---: |")
    for key, label in (("hz10", "10 changes/s"), ("hz60", "60 changes/s"), ("reaction", "Visible change")):
        cells = []
        for build in ("before", "after"):
            sample = [r for r in rows if r["build"] == build and r["scenario"] == key]
            if key == "reaction":
                if len(sample) != 1 or len(sample[0]["ms"]) != 20 or None in sample[0]["ms"]:
                    sys.exit(f"incomplete reaction samples for {build}")
                cells.append(f'{statistics.median(sample[0]["ms"]):.2f} ms')
            else:
                if sorted(r["run"] for r in sample) != list(range(meta["rounds"])):
                    sys.exit(f"incomplete results for {build} {key}")
                cost = statistics.median(r["instructions"] / r["frames"] for r in sample)
                cells.append(f"{cost:,.0f} instructions/frame")
        print("| " + " | ".join([label, *cells]) + " |")


def report(path):
    with open(path) as src:
        meta, *rows = map(json.loads, src)
    if meta["scenario"] == "workspaces":
        return workspaces(meta, rows)
    if meta["scenario"] == "gpu-bar":
        return gpu_bar(meta, rows)
    if meta["scenario"] == "defaults":
        gpu_bar(meta, rows)
        return startup_memory(meta, rows)
    if meta["scenario"] != "bar":
        sys.exit("expected the output of bench/bar.py")
    runs = list(range(meta["rounds"]))
    grouped = defaultdict(list)
    for row in rows:
        grouped[row["name"], row["scenario"], row["build"]].append(row)
        if row["card"]:
            row["gpu_pct"] = sum(v for k, v in row["card"].items() if k != "closed")

    for name in ("bloodshell-gpu", "bloodshell"):
        gpu = name.endswith("-gpu")
        print("**GPU drawing**\n" if gpu else "**CPU drawing**\n")
        print("| Activity | CPU, % of one core |" + (" GPU busy, % |" if gpu else "") + " Layouts | Frames | Pixels repainted |")
        print("| --- |" + " ---: |" * (5 if gpu else 4))
        for key, label in SCENARIOS.items():
            samples = [grouped[name, key, build] for build in ("before", "after")]
            if any(sorted(r["run"] for r in sample) != runs for sample in samples):
                sys.exit(f"incomplete results for {name} {key}")

            def pair(field, spec=","):
                if any(field not in r for sample in samples for r in sample):
                    return "unavailable"
                return " → ".join(format(statistics.median(r[field] for r in sample), spec) for sample in samples)

            cells = [label, pair("cpu_pct", ".3f")]
            if gpu:
                cells.append(pair("gpu_pct", ".3f"))
            cells.extend(pair(k) for k in ("layouts", "frames", "pixels"))
            print("| " + " | ".join(cells) + " |")
        print()


if __name__ == "__main__":
    report(sys.argv[1])
