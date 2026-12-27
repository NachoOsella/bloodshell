#!/usr/bin/env python3
"""What the film needs besides the plates: its grounds, the grid of desktops, the letters that are made of blood, and
the size of every picture for the code.   assets.py PLATES ANTON.ttf"""
import os
import shutil
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import distance_transform_edt, gaussian_filter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT, ANTON = sys.argv[1:3]
W, H = 960, 540
# The order the scenes use: it is not the alphabetical one.
BARS = "neon pills glass island sunset brutal paper crimson pixel dock powerline metro nord split player mono sketch tty".split()
NOTES = "message brutal crimson music call update calendar neon shot paper battery pixel tty sketch".split()
LIVE = "call update tty music crimson".split()
DESKS = "crimson dusk forest paper neon brutal pixel tty nord".split()


def path(name):
    return os.path.join(OUT, name)


def grid():
    """The nine desktops in one picture, for the camera to fly over."""
    sheet = Image.new("RGBA", (2880, 1620), (0, 0, 0, 0))
    mask = Image.new("L", (1880, 1058), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1879, 1057), 32, fill=255)
    mask = mask.resize((940, 529), Image.LANCZOS)
    for i, name in enumerate(DESKS):
        desk = Image.open(path(f"desks_{name}.png")).convert("RGB").resize((940, 529), Image.LANCZOS)
        sheet.paste(desk, (i % 3 * 960 + 10, i // 3 * 540 + 5), mask)
    sheet.save(path("grid.png"))


def grounds():
    """A light in the middle, with noise so that the video does not show steps in it."""
    rng = np.random.default_rng(2)
    y, x = np.mgrid[0:2 * H, 0:2 * W]
    k = np.clip(np.hypot((x - W) / (W * 1.24), (y - H) / (H * 1.44)), 0, 1)[..., None] ** 1.4
    for name, a, b in (("dark", (38, 9, 14), (9, 5, 6)), ("red", (232, 40, 68), (150, 12, 34)), ("bone", (250, 244, 238), (228, 214, 203))):
        c = np.array(a) * (1 - k) + np.array(b) * k + rng.normal(0, 0.7, k.shape) + rng.uniform(-0.5, 0.5, k.shape)
        Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).save(path(f"bg_{name}.png"))


def field(draw, name, ss=4):
    """A shape as the liquid shader reads it, in 16 bits: above, the distance to its edge; below, how thick it is."""
    im = Image.new("L", (W * ss, H * ss), 0)
    draw(ImageDraw.Draw(im), ss)
    a = np.asarray(im) > 127
    small = lambda d: d.reshape(H, ss, W, ss).mean((1, 3))
    inside = distance_transform_edt(a) / ss
    edge = np.clip(small(distance_transform_edt(~a) / ss - inside) / 48 * 0.5 + 0.5, 0, 1)
    dome = np.sqrt(1 - (1 - np.clip(inside / 11, 0, 1)) ** 2) * 11
    dome = np.clip(small(gaussian_filter(dome, 1.7 * ss)) * 1.05 / 16, 0, 1)
    q = (np.vstack([edge, dome]) * 65535 + 0.5).astype(np.uint32)
    out = np.zeros((2 * H, W, 4), np.uint8)
    out[..., 0], out[..., 1], out[..., 3] = q >> 8, q & 255, 255
    Image.fromarray(out).save(path(name + ".png"))


def text(d, s, words, size, middle, track, extra=0):
    """Centred on the height of its capitals. `extra` is room to the left. Gives where it starts, its top and height."""
    font = ImageFont.truetype(ANTON, int(size * s))
    steps = [d.textlength(c, font=font) + track * s for c in words]
    x = W / 2 * s - (sum(steps) - track * s + extra * s) / 2 + extra * s
    _, top, _, bottom = font.getbbox("H")
    y, start = middle * s - (bottom - top) / 2 - top, x
    for c, step in zip(words, steps):
        d.text((x, y), c, font=font, fill=255)
        x += step
    return start / s, middle - (bottom - top) / 2 / s, (bottom - top) / s


def logo(d, s):
    """The name, and a window with its bar as tall as the letters."""
    _, a, _, b = ImageFont.truetype(ANTON, 150).getbbox("H")
    room = b - a + 24
    x, top, h = text(d, s, "BLOODSHELL", 150, 270, 2, room)
    x -= room
    d.rectangle([x * s, top * s, (x + h) * s, (top + h) * s], fill=255)
    d.rectangle([(x + 9) * s, (top + h * 0.30) * s, (x + h - 9) * s, (top + h - 9) * s], fill=0)


def sizes():
    """In points: the plates have two pixels in each."""
    half = lambda name, k: f"{Image.open(path(name)).size[k] / 2:.1f}"
    widgets = sorted(f[8:-4] for f in os.listdir(OUT) if f.startswith("widgets_"))
    out = ["/// Written by film/assets.py: the size of every picture and movie, in points.", "namespace bloodshot.promo", ""]

    def row(name, kind, xs):
        out.append(f"priv const {name}: [{kind}; {len(xs)}] = [{', '.join(xs)}]")
    row("BAR", "str", [f'"{n}"' for n in BARS])
    row("BAR_H", "f32", [half(f"frames/bar_{n}/00000.png", 1) for n in BARS])
    row("NOTE", "str", [f'"{n}"' for n in NOTES])
    row("NOTE_H", "f32", [half(f"notices_{n}.png", 1) for n in NOTES])
    row("NOTE_LIVE", "u64", [str(18 + LIVE.index(n)) if n in LIVE else "0" for n in NOTES])
    row("LIVE", "str", [f'"{n}"' for n in LIVE])
    row("WIDGET", "str", [f'"{n}"' for n in widgets])
    row("WIDGET_W", "f32", [half(f"widgets_{n}.png", 0) for n in widgets])
    row("WIDGET_H", "f32", [half(f"widgets_{n}.png", 1) for n in widgets])
    with open(os.path.join(HERE, "src", "assets.blood"), "w") as f:
        f.write("\n".join(out) + "\n")


if __name__ == "__main__":
    if os.path.abspath(ANTON) != os.path.abspath(path("Anton.ttf")):
        shutil.copy(ANTON, path("Anton.ttf"))
    grid()
    grounds()
    field(logo, "logo")
    field(lambda d, s: text(d, s, "8.8 MB", 300, 250, 4), "mb")
    sizes()
