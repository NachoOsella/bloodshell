#!/usr/bin/env python3
"""Joins the pairs from bench/parity.sh: crops what is not background in either one and puts them side by side."""
import pathlib
import sys

from PIL import Image, ImageChops

qs, bs, out = map(pathlib.Path, sys.argv[1:])
out.mkdir(parents=True, exist_ok=True)
for a in sorted(qs.glob("*.png")):
    pair = [Image.open(d / a.name).convert("RGB") for d in (qs, bs)]
    if a.stem.startswith("bar"):
        box = (0, 0, pair[0].width, round(pair[0].height * 0.034))
    else:
        # Without the bar, which is in all of them; the background is the color of the bottom corner.
        w, h = pair[0].size
        top = round(h * 0.034)
        boxes = []
        for i in pair:
            body = i.crop((0, top, w, h))
            boxes.append(ImageChops.difference(body, Image.new("RGB", body.size, body.getpixel((2, body.height - 3)))).getbbox() or (0, 0, 10, 10))
        # The OSD is far from the bar: everything above it is background.
        start = top + min(b[1] for b in boxes) - 8 if a.stem.startswith("osd") else 0
        box = (max(0, min(b[0] for b in boxes) - 8), start, min(w, max(b[2] for b in boxes) + 8), min(h, top + max(b[3] for b in boxes) + 8))
    pair = [i.crop(box) for i in pair]
    wide = pair[0].width > 1000
    w, h = pair[0].size
    sheet = Image.new("RGB", (w, h * 2 + 8) if wide else (w * 2 + 8, h), "white")
    for i, image in enumerate(pair):
        sheet.paste(image, (0, i * (h + 8)) if wide else (i * (w + 8), 0))
    sheet.save(out / a.name, optimize=True)
