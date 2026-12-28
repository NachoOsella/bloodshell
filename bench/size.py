#!/usr/bin/env python3
"""What a bloodshell binary takes on disk, and which part of it is whose. Nothing is run.

  bench/size.py                      build/bloodshell
  bench/size.py BEFORE AFTER         two builds, with the difference of each part
  bench/size.py --top 20             also the largest functions
  bench/size.py --json

The split by package needs the names of the functions, that a normal build does not have. They come from the binary
itself or, if it has none, from the same build next to it with `-symbols` at the end of its name:

  source tools/env.sh && cd engine && blood build --release --lto full --symbols -o ../build/bloodshell-symbols

.text is split by the function that is at each address. A constant has no owner in its name, so .rodata is split by
who points at it: what several packages use is `shared`, and what only a table of pointers does is `data`.
"""
import argparse, bisect, os, re, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import tables as t

SHOWN = [".text", ".rodata", ".blood_blame", ".eh_frame", ".eh_frame_hdr", ".data.rel.ro", ".data", ".bss"]
PACKAGES = ["std", "bloodshell_bs", "image_image", "lua_lua", "svg_svg", "xml_xml", "c/rt"]
NOBITS, OBJECT, FUNC = 8, 1, 2


class Elf:
    """The sections and the symbols of a 64 bit little endian ELF."""

    def __init__(self, path):
        self.path = path
        with open(path, "rb") as f:
            self.raw = f.read()
        if self.raw[:6] != b"\x7fELF\x02\x01":
            sys.exit(f"{path} is not a 64 bit ELF")
        at, = struct.unpack_from("<Q", self.raw, 0x28)
        size, count, names = struct.unpack_from("<HHH", self.raw, 0x3A)
        heads = [struct.unpack_from("<IIQQQQIIQQ", self.raw, at + i * size) for i in range(count)]
        self.sections = {}
        for i, (name, kind, _, addr, offset, length, link, *_) in enumerate(heads):
            if kind:
                self.sections[self.word(heads[names][4] + name)] = {"index": i, "kind": kind, "addr": addr, "offset": offset, "size": length, "link": link}
        self.symbols = []
        if ".symtab" in self.sections:
            table = self.sections[".symtab"]
            words = heads[table["link"]][4]
            for name, info, _, index, addr, length in struct.iter_unpack("<IBBHQQ", self.data(".symtab")):
                if length and info & 15 in (OBJECT, FUNC):
                    self.symbols.append((addr, length, index, self.word(words + name)))
            self.symbols.sort()

    def word(self, at):
        return self.raw[at:self.raw.index(b"\0", at)].decode()

    def data(self, name):
        s = self.sections[name]
        return b"" if s["kind"] == NOBITS else self.raw[s["offset"]:s["offset"] + s["size"]]

    def size(self, name):
        return self.sections.get(name, {"size": 0})["size"]


def package(function):
    """Blood writes `blood$PACKAGE.module.function$hash`. The rest is C, the runtime and what the compiler makes."""
    if not function.startswith("blood$") or function.startswith("blood$priv."):
        return "c/rt"
    return re.match(r"\w+", function[6:])[0]


def ordered(sizes):
    known = {p: sizes[p] for p in PACKAGES if p in sizes}
    return {**known, **dict(sorted(((k, v) for k, v in sizes.items() if k not in known), key=lambda x: -x[1]))}


def text_packages(elf):
    """Bytes of each package in .text. Two names for the same code count once."""
    text = elf.sections[".text"]
    sizes, end = {}, text["addr"]
    for addr, length, index, name in elf.symbols:
        if index != text["index"]:
            continue
        mine = addr + length - max(addr, end)
        if mine > 0:
            sizes[package(name)] = sizes.get(package(name), 0) + mine
            end = addr + length
    return {**ordered(sizes), "padding": text["size"] - sum(sizes.values())}


def rodata_packages(elf):
    """Bytes of each package in .rodata: each piece goes from an address that something points at to the next one."""
    ro = elf.sections[".rodata"]
    low, high = ro["addr"], ro["addr"] + ro["size"]
    owners = {low: set()}
    code = subprocess.run(["objdump", "-d", "--no-show-raw-insn", "-j", ".text", elf.path], capture_output=True, text=True, check=True).stdout
    here = "c/rt"
    for m in re.finditer(r"^[0-9a-f]+ <(.+)>:$|# ([0-9a-f]+) <", code, re.M):
        if m[1]:
            here = package(m[1])
        elif low <= (addr := int(m[2], 16)) < high:
            owners.setdefault(addr, set()).add(here)
    for name in (".data.rel.ro", ".data"):
        if name in elf.sections:
            data = elf.data(name)
            for addr, in struct.iter_unpack("<Q", data[:len(data) // 8 * 8]):
                if low <= addr < high:
                    owners.setdefault(addr, set())
    starts, sizes = sorted(owners), {}
    for addr, after in zip(starts, [*starts[1:], high]):
        who = owners[addr]
        name = "data" if not who else "shared" if len(who) > 1 else next(iter(who))
        sizes[name] = sizes.get(name, 0) + after - addr
    return ordered(sizes)


def stripped(path):
    with tempfile.TemporaryDirectory() as folder:
        out = os.path.join(folder, "stripped")
        subprocess.run(["strip", "-o", out, path], check=True)
        return os.path.getsize(out)


def with_names(elf):
    """The same build with symbols: itself, or the one next to it if it is really the same."""
    if elf.symbols:
        return elf
    path = elf.path + "-symbols"
    if not os.path.exists(path):
        return None
    other = Elf(path)
    near = abs(other.size(".text") - elf.size(".text")) <= elf.size(".text") // 200
    if other.symbols and near and other.size(".rodata") == elf.size(".rodata"):
        return other
    print(f"{path} is not from the same build as {elf.path}: build it again to split by package", file=sys.stderr)
    return None


def measure(path, top=0):
    path = os.path.abspath(path)
    elf = Elf(path)
    out = {"path": path, "sha256": t.digest(path), "file_bytes": len(elf.raw), "stripped_bytes": stripped(path),
           "sections": {k: v["size"] for k, v in elf.sections.items()},
           "debug_bytes": sum(v["size"] for k, v in elf.sections.items() if k.startswith(".debug_")),
           "symbol_bytes": elf.size(".symtab") + elf.size(".strtab"), "packages": None}
    named = with_names(elf)
    if named:
        out["packages"] = {"from": named.path, ".text": text_packages(named), ".rodata": rodata_packages(named)}
        if top:
            index = named.sections[".text"]["index"]
            all_ = sorted(((n, name) for _, n, i, name in named.symbols if i == index), reverse=True)
            out["largest"] = [{"bytes": n, "name": re.sub(r"_[0-9a-f]{20,}$", "", name.removeprefix("blood$").split("$")[0])} for n, name in all_[:top]]
    return out


def measure_all(paths, top=0):
    with ThreadPoolExecutor() as pool:
        return list(pool.map(lambda p: measure(p, top), paths))


def rows(r):
    out = {"file": (r["file_bytes"], "B"), "stripped": (r["stripped_bytes"], "B")}
    out.update({s: (r["sections"].get(s, 0), "B") for s in SHOWN})
    out["debug sections"], out["symbol tables"] = (r["debug_bytes"], "B"), (r["symbol_bytes"], "B")
    # Everything else that is in the file: the small sections, the headers and what is lost lining them up.
    on_disk = sum(r["sections"].get(s, 0) for s in SHOWN if s != ".bss") + r["debug_bytes"] + r["symbol_bytes"]
    out["rest of the file"] = (r["file_bytes"] - on_disk, "B")
    for section in (".text", ".rodata"):
        for name, size in ((r["packages"] or {}).get(section) or {}).items():
            out[f"{section} {name}"] = (size, "B")
    return out


def compare(before, after):
    """If only one has symbols, its packages are not new: there is nothing to compare them with."""
    if not (before["packages"] and after["packages"]):
        before, after = {**before, "packages": None}, {**after, "packages": None}
    return t.compare(rows(before), rows(after))


def show(results):
    """The table of one result, or of two."""
    if len(results) == 2:
        return t.comparison(compare(*results), "part")
    r = results[0]
    of = lambda name: r["sections"][name.split()[0]] if " " in name and name[0] == "." else r["file_bytes"]
    return t.table(["part", "bytes", "KiB", "share"], [[name, f"{v:,}", f"{v / 1024:,.1f}", "in memory" if name == ".bss" else f"{100 * v / of(name):.1f}%"] for name, (v, _) in rows(r).items()])


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("binaries", nargs="*", metavar="BINARY", help="one, or BEFORE and AFTER (build/bloodshell)")
    p.add_argument("--top", type=int, default=0, metavar="N", help="also the N largest functions")
    p.add_argument("--json", action="store_true")
    o = p.parse_args()
    builds = t.binaries(p, o.binaries)
    results = measure_all([path for _, path in builds], o.top)
    if o.json:
        out = {label: r for (label, _), r in zip(builds, results)}
        if len(results) == 2:
            out["comparison"] = compare(*results)
        return t.write_json(out)
    for (label, path), r in zip(builds, results):
        print(f"{label}: {path}")
        if not r["packages"]:
            print("  it has no symbols, so it is not split by package: bench/size.py --help says how to build them")
    print("\n" + show(results))
    for (label, _), r in zip(builds, results):
        if r.get("largest"):
            print(f"\n{label}: the largest functions\n\n" + t.table(["function", "bytes"], [[f["name"], f"{f['bytes']:,}"] for f in r["largest"]]))


if __name__ == "__main__":
    main()
