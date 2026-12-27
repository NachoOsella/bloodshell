#!/usr/bin/env python3
"""The pictures of the gallery: wallpapers, covers and faces. All of them are computed, none is downloaded."""
import os
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gallery", "img")


def hexa(s):
    return np.array([int(s[i:i + 2], 16) for i in (0, 2, 4)], float) / 255


def noise(w, h, cells, seed):
    """Smooth noise, by stretching a small random grid."""
    r = np.random.default_rng(seed).random((max(2, int(cells * h / w) + 2), cells + 2))
    im = Image.fromarray((r * 65535).astype(np.uint16).astype(np.int32), "I").convert("F")
    return np.asarray(im.resize((w, h), Image.BICUBIC)) / 65535


def fbm(w, h, cells, seed, octaves=4):
    return sum(noise(w, h, cells * 2 ** i, seed + i) / 2 ** i for i in range(octaves)) / sum(1 / 2 ** i for i in range(octaves))


def ramp(k, stops):
    k = np.clip(k, 0, 1)[..., None] * (len(stops) - 1)
    c = np.array([hexa(s) for s in stops])
    i = np.minimum(k.astype(int), len(stops) - 2)[..., 0]
    f = k - i[..., None]
    return c[i] * (1 - f) + c[i + 1] * f


def save(name, rgb):
    g = np.random.default_rng(1).normal(0, 0.006, rgb.shape[:2])[..., None]
    Image.fromarray((np.clip(rgb + g, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, name + ".png"))


def ridges(w, h, sky, near, far, seed, layers=6, sun=None):
    y, x = np.mgrid[0:h, 0:w]
    img = ramp(y / h * 1.35, sky)
    if sun:
        sx, sy, r, color = sun
        d = np.hypot(x - sx * w, y - sy * h)
        img += (hexa(color) - img) * np.clip((r * h - d) / 2, 0, 1)[..., None]
        img += hexa(color) * (np.exp(-d / (h * 0.28)) * 0.30)[..., None]
    for i in range(layers):
        k = i / (layers - 1)
        top = h * (0.50 + 0.40 * k) - (fbm(w, 8, 4 + i * 2, seed + i * 9, 5)[3] - 0.5) * h * (0.42 - 0.18 * k)
        c = hexa(far) * (1 - k) + hexa(near) * k
        haze = np.clip((y - top) / (h * 0.30), 0, 1)[..., None] * (1 - k) * 0.35
        m = np.clip(y - top, 0, 1)[..., None]
        img = img * (1 - m) + (c * (1 - haze) + hexa(sky[-1]) * haze) * m
    return img


def silk(w, h, stops, seed, turns=5.0):
    y, x = np.mgrid[0:h, 0:w]
    a, b = fbm(w, h, 3, seed, 3), fbm(w, h, 2, seed + 40, 3)
    v = np.sin((x / w * 1.2 + y / h * 0.7 + a * 1.7) * turns + b * 7)
    return ramp((v * 0.5 + 0.5) ** 1.6 * 0.9 + 0.08 * a, stops)


def main():
    os.makedirs(OUT, exist_ok=True)
    w, h = 1920, 1080
    save("wall_blood", silk(w, h, ["060203", "16030a", "4a0613", "a10f26", "e0354a"], 3))
    save("wall_dusk", ridges(w, h, ["1b1640", "5b2a6e", "c8506f", "f7a072"], "0c0a1c", "8b4274", 11, sun=(0.68, 0.42, 0.075, "ffe0b0")))
    save("wall_forest", ridges(w, h, ["cfe0d4", "a9c7b4", "7fa891"], "10231b", "7da08c", 23))
    save("wall_ice", ridges(w, h, ["0a1230", "123a5c", "2f7f9a", "8fe0d6"], "0b1826", "b9d9e8", 31, sun=(0.2, 0.2, 0.035, "eefafa")))
    save("wall_paper", ridges(w, h, ["f3eadb", "efe0c8", "e8cfae"], "b5573a", "e3b58c", 5, sun=(0.3, 0.36, 0.10, "d9583b")))
    y, x = np.mgrid[0:h, 0:w]
    # A printed page: dots that grow towards a corner.
    u, v = (x + y) / 26.0, (x - y) / 26.0
    size = 0.08 + 0.62 * np.clip((x / w + y / h) / 1.7, 0, 1) ** 1.5
    dots = np.clip((size - np.hypot(u % 1 - 0.5, v % 1 - 0.5)) * 18, 0, 1)[..., None]
    save("wall_acid", hexa("ff6bb5") * (1 - dots) + hexa("ff3b1f") * dots)
    # A road at night: a sun with stripes over a floor of lines.
    hz = 0.62 * h
    img = ramp(y / hz, ["060214", "1a0638", "5a0f6e", "ff2bd6"])
    d = np.hypot(x - w / 2, y - hz + 60)
    sun = np.clip((290 - d) / 2, 0, 1) * np.where((y > hz - 230) & ((y - hz) % 38 < 38 * np.clip((y - hz + 230) / 330, 0, 1)), 0, 1)
    img = img * (1 - sun[..., None]) + ramp((y - hz + 350) / 350, ["ffe45e", "ff8a3d", "ff2b8a"]) * sun[..., None]
    z = 1 / np.maximum((y - hz) / (h - hz), 1e-3)
    line = np.maximum(np.exp(-(((x - w / 2) * z / 120 + 0.5) % 1 - 0.5) ** 2 * (190 / z ** 2)), np.exp(-((z * 3) % 1 - 0.5) ** 2 * (240 / z ** 1.6)))
    floor = hexa("0b0322") + hexa("d62bff") * (line * np.clip((y - hz) / 90, 0.15, 1))[..., None]
    save("wall_grid", np.where((y > hz)[..., None], floor, img) * 0.72)
    small = ridges(w // 10, h // 10, ["26264a", "4a3b8c", "d65a9a", "ffb45e"], "14142c", "7a4a9c", 42, sun=(0.5, 0.5, 0.13, "ffe45e"))
    save("wall_pixel", np.repeat(np.repeat(np.round(small * 12) / 12, 10, 0), 10, 1))
    for i, s in enumerate([["1a0206", "8d0d22", "ff5a4d", "ffd3a8"], ["0d1030", "3c3fae", "e06ad6", "ffd0e8"], ["052019", "0e7a5f", "b9f27c", "f8ffd9"], ["1c0f05", "b0480f", "ffb02e", "fff1c4"]]):
        save(f"cover{i + 1}", silk(480, 480, s, 60 + i * 5, 7))
    for i, s in enumerate([["ff6a5b", "8d0d22"], ["ffd27a", "d9583b"], ["9be7d8", "18697a"], ["d9b8ff", "4b3fae"]]):
        yy, xx = np.mgrid[0:160, 0:160]
        save(f"face{i + 1}", ramp((xx + yy) / 320 + 0.25 * (fbm(160, 160, 2, i) - 0.5), s))


main()
