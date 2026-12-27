#!/usr/bin/env python3
"""Has bloodshell draw every picture and every moving plate of the film. Nothing here is a mock-up: each frame is one
`bloodshell shot` of the gallery at that instant.   plates.py OUT [name...]"""
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
GALLERY = os.path.join(HERE, "gallery")
os.environ["GALLERY_IMG"] = os.path.join(GALLERY, "img")
BEAT = 60 / 128
FPS = 60

# The screen each kind is drawn on. It costs as much as its size, so no bigger than what is needed.
SCREEN = {"bars": "980x120", "notices": "400x240", "widgets": "340x340", "boards": "1640x820", "desks": "960x540", "studio": "960x540"}


def shot(out, code, scale=2, size="960x540"):
    r = subprocess.run(["bloodshell", "shot", "--scale", str(scale), "--size", size, "--background", "transparent", "--window", "piece", "--eval", code, GALLERY, out], capture_output=True, text=True)
    if r.returncode or not os.path.exists(out):
        raise SystemExit(f"{out}: {r.stdout}{r.stderr}")


def says(code):
    """What the gallery prints: it goes to stderr."""
    return subprocess.run(["bloodshell", "shot", "--eval", code, GALLERY], capture_output=True, text=True, check=True).stderr


def names(kind):
    out = says(f"names('{kind}')")
    return [l for l in out.split("\n") if l and not l.startswith("ok:")][0].split()


def studio():
    """The four configs of the editor, run for real. The clock is the only thing that is fixed."""
    for step in range(1, 5):
        text = says(f"source({step})")
        text = "\n".join(l[1:] for l in text.split("\n") if l.startswith("|"))
        folder = os.path.join(OUT, f"config{step}")
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, "init.lua"), "w") as f:
            f.write('defaults { font = "JetBrains Mono", size = 16, weight = 700, color = "#ffffff" }\n' + text.replace('time.format("%H:%M")', '"09:41"') + "\n")
        subprocess.run(["bloodshell", "shot", "--size", "558x330", "--scale", "2", "--background", os.path.join(GALLERY, "img", "wall_dusk.png"),
                        "--eval", 'fake("battery", { available = true, percent = 72 })', folder, os.path.join(GALLERY, "img", f"studio{step}.png")], check=True, capture_output=True)
    subprocess.run(["bloodshell", "shot", "--size", "558x330", "--scale", "2", "--background", os.path.join(GALLERY, "img", "wall_dusk.png"),
                    "--eval", "show('bars','tty',0)", "--window", "none", GALLERY, os.path.join(GALLERY, "img", "studio0.png")], capture_output=True)


# Moving plates: parts of (kind, name, beats it lasts, scale, second where it starts), one after another in one movie.
def one(kind, name, beats, scale=2.0, start=0.0, size=None):
    return [(kind, name, beats, scale, start, size)]


FULL = (1920, 1080)


def movies():
    m = {f"bar_{n}": one("bars", n, 16) for n in names("bars")}
    m |= {f"note_{n}": one("notices", n, 9) for n in ("call", "update", "tty", "music", "crimson")}
    m["heroes"] = [("widgets", n, 2, s, 0.0, FULL) for n, s in (("player", 2.6), ("pulse", 4), ("weather", 4), ("space", 4))]
    m["board"] = one("boards", "widgets", 14, 2)
    m["desks"] = [("desks", n, 1.5, 2, 0.12, FULL) for n in ("dusk", "neon", "paper", "brutal", "forest", "pixel", "nord", "tty")]
    m["studio"] = one("studio", "code", 16, 2)
    m["menus"] = [("menus", n, 1, s, t, FULL) for n, s, t in (("launcher", 2.6, 0.9), ("control", 2.9, 0.5), ("lock", 2, 0.6), ("mixer", 3.2, 0.8), ("power", 2.5, 0.9), ("emoji", 3.2, 0.4), ("switcher", 2.3, 0.5), ("osd", 4, 0.1))]
    return m


def movie(name, parts, pool):
    folder = os.path.join(OUT, "frames", name)
    os.makedirs(folder, exist_ok=True)
    for old in os.listdir(folder):
        os.remove(os.path.join(folder, old))
    jobs, beat, total = [], 0, round(sum(p[2] for p in parts) * BEAT * FPS)
    edges = []
    for p in parts:
        edges.append((beat, p))
        beat += p[2]
    for f in range(total):
        at, (kind, piece, _, scale, start, size) = [e for e in edges if e[0] * BEAT * FPS <= f + 1e-6][-1]
        t = start + f / FPS - at * BEAT
        place = f",{size[0] / scale},{size[1] / scale}" if size else ""
        jobs.append(pool.submit(shot, f"{folder}/{f:05d}.png", f"show('{kind}','{piece}',{t:.5f}{place})", scale, f"{int(size[0] / scale) + 60}x{int(size[1] / scale) + 60}" if size else SCREEN[kind]))
    for j in jobs:
        j.result()
    # A fraction of a pixel can be left over: every frame of a movie has to be the same size, and even.
    w, h = (size if parts[0][5] else map(int, re.search(r", (\d+) x (\d+)", subprocess.run(["file", f"{folder}/00000.png"], capture_output=True, text=True).stdout).groups()))
    w, h = w - w % 2, h - h % 2
    subprocess.run([os.environ.get("FFMPEG", "ffmpeg"), "-v", "error", "-y", "-framerate", str(FPS), "-i", f"{folder}/%05d.png", "-vf", f"pad=max(iw\\,{w}):max(ih\\,{h}):0:0:color=black@0,crop={w}:{h}:0:0,format=argb", "-c:v", "qtrle", os.path.join(OUT, name + ".mov")], check=True)
    print(f"{name}: {total} frames, {w}x{h}", flush=True)


def main():
    global OUT
    OUT = os.path.abspath(sys.argv[1])
    want = sys.argv[2:]
    os.makedirs(OUT, exist_ok=True)
    studio()
    if not want or "stills" in want:
        for kind in ("widgets", "notices"):
            for n in names(kind):
                shot(os.path.join(OUT, f"{kind}_{n}.png"), f"show('{kind}','{n}',1.3)", 2, SCREEN[kind])
        for n in names("desks"):
            shot(os.path.join(OUT, f"desks_{n}.png"), f"show('desks','{n}',2)", 2)
    with ThreadPoolExecutor(4) as pool:
        for name, parts in movies().items():
            if not want or name in want:
                movie(name, parts, pool)


main()
