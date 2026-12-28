#!/usr/bin/env python3
"""Two builds of bloodshell, one against the other, in a single table: size, speed and memory.

  bench/compare.py BEFORE AFTER                          size and micro, in a few seconds
  bench/compare.py BEFORE AFTER --only size,micro,mem    also the memory, that needs Sway or Hyprland
  bench/compare.py BEFORE AFTER --only micro --rounds 50 --json

Each part is a program of its own, with more options: bench/size.py, bench/micro.py and bench/mem.py.
"""
import argparse, os, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import tables as t
import mem, micro, size

PARTS = ["size", "micro", "mem"]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("before")
    p.add_argument("after")
    p.add_argument("--only", default="size,micro", metavar="PARTS", help="size, micro and mem, with commas (size,micro)")
    p.add_argument("--rounds", type=int, default=20, help="of micro (20)")
    p.add_argument("--mem-rounds", type=int, default=1, help="of mem, of about 12 seconds for each build (1)")
    p.add_argument("--json", action="store_true")
    o = p.parse_args()
    asked = [x.strip() for x in o.only.split(",") if x.strip()]
    if not asked or set(asked) - set(PARTS):
        p.error(f"--only takes {', '.join(PARTS)}, separated by commas")
    if min(o.rounds, o.mem_rounds) < 1:
        p.error("at least one round")
    builds = t.binaries(p, [o.before, o.after])
    paths = [path for _, path in builds]
    run = {"size": lambda: size.measure_all(paths), "micro": lambda: micro.measure_all(paths, o.rounds), "mem": lambda: mem.measure_all(paths, rounds=o.mem_rounds)}
    modules, out, merged = {"size": size, "micro": micro, "mem": mem}, {}, {}
    for part in PARTS:
        if part in asked:
            before, after = run[part]()
            rows = modules[part].compare(before, after)
            out[part] = {"before": before, "after": after, "comparison": rows}
            merged.update({f"{part}: {name}": row for name, row in rows.items()})
    if o.json:
        return t.write_json(out)
    for label, path in builds:
        print(f"{label}: {path}")
    print("\n" + t.comparison(merged))
    if "size" in out and not all(out["size"][label]["packages"] for label, _ in builds):
        print("\nNot split by package, because both need their symbols: bench/size.py --help says how to build them")
    if "micro" in out:
        print("\n~ less than what it changes from run to run")


if __name__ == "__main__":
    main()
