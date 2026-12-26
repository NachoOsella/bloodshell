"""Print the daily bar comparison as Markdown. Usage: python3 bench/bar_report.py RESULTS.jsonl"""
import json, statistics, sys
from collections import defaultdict

SCENARIOS = {"idle": "Idle", "hover": "Pointer", "music": "Music", "hz10": "10 changes/s", "hz60": "60 changes/s"}


def report(path):
    with open(path) as src:
        meta, *rows = map(json.loads, src)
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
