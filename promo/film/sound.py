#!/usr/bin/env python3
"""The sound of the film: a song that is not ours, and effects that are, on the same beats as the picture in scenes.blood.
sound.py SONG OUT.wav

The song is "Vengeance Electro" by Of Far Different Nature, CC0: https://opengameart.org/content/vengeance-electro
It goes at 128 beats a minute, as the film does. From its beat 72 on, its parts change where the scenes do."""
import subprocess
import sys
import wave
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

SR = 48000
BEAT = 60 / 128
N = int(60 * SR)
FROM = 72   # the beat of the song that is the first of the film
KEY = -5    # the effects are written in D minor, and the song is in A minor
rng = np.random.default_rng(7)


def note(n):
    return 440 * 2 ** ((n + KEY - 69) / 12)


def ts(sec):
    return np.arange(int(sec * SR)) / SR


def band(x, lo=None, hi=None, order=2):
    if lo:
        x = sosfilt(butter(order, lo, "high", fs=SR, output="sos"), x, axis=0)
    if hi:
        x = sosfilt(butter(order, min(hi, 23000), "low", fs=SR, output="sos"), x, axis=0)
    return x


class Bus:
    def __init__(self):
        self.a = np.zeros((N + SR * 6, 2), np.float32)

    def put(self, beat, x, gain=1.0, pan=0.0):
        """A sound at a beat. `pan` goes from -1 to 1."""
        i = int(round(beat * BEAT * SR))
        if i < 0:
            x, i = x[-i:], 0
        if x.ndim == 1:
            p = (pan + 1) * np.pi / 4
            x = np.stack([x * np.cos(p), x * np.sin(p)], 1) * 1.414
        x = x[: len(self.a) - i]
        self.a[i:i + len(x)] += (x * gain).astype(np.float32)


def room(sec, bright, seed, pre=0.012):
    """The answer of a room: noise that dies away, its treble first."""
    r = np.random.default_rng(seed)
    t = ts(sec)
    x = r.normal(size=(len(t), 2)) * np.exp(-t * 6.9 / sec)[:, None]
    dark = band(x, 180, bright * 0.35)
    k = np.exp(-t * 9 / sec)[:, None]
    x = band(x, 180, bright) * k + dark * (1 - k)
    x = np.concatenate([np.zeros((int(pre * SR), 2)), x])
    return x / np.sqrt((x ** 2).sum(0))


def wet(x, ir):
    return np.stack([fftconvolve(x[:, c], ir[:, c])[: len(x)] for c in (0, 1)], 1)


# ---- instruments ----

def saw(freq, sec, cut, end=None, curve=6.0, q=0.0, det=0.0, phase=None):
    """A saw added up from its harmonics, so its filter can close without steps."""
    t = ts(sec)
    fc = (end if end else cut) + (cut - (end if end else cut)) * np.exp(-t * curve)
    f = freq * 2 ** (det / 1200)
    out = np.zeros(len(t))
    ph = rng.random() if phase is None else phase
    for k in range(1, int(min(70, 15000 / f)) + 1):
        r = k * f / fc
        out += np.sin(2 * np.pi * (k * (f * t + ph))) / k * (1 / (1 + r ** 4) + q * np.exp(-((r - 1) * 4) ** 2))
    return out * 0.6


def wide(freq, sec, cut, end=None, curve=6.0, voices=5, spread=13):
    out = np.zeros((int(sec * SR), 2))
    for i in range(voices):
        d = (i / (voices - 1) - 0.5) * 2
        x = saw(freq, sec, cut, end, curve, det=d * spread)
        p = (d * 0.85 + 1) * np.pi / 4
        out += np.stack([x * np.cos(p), x * np.sin(p)], 1)
    return out / voices ** 0.5


def env(n, a=0.004, r=0.05):
    e = np.ones(n)
    a, r = max(1, int(a * SR)), max(1, int(r * SR))
    e[:a] *= np.linspace(0, 1, a)
    e[-r:] *= np.linspace(1, 0, r) ** 2
    return e


def kick(top=1.0):
    t = ts(0.42)
    f = 46 + 175 * np.exp(-t * 32) + 60 * np.exp(-t * 120)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7.5)
    x += band(rng.normal(size=len(t)), 2500) * np.exp(-t * 260) * 0.35 * top
    return np.tanh(x * 1.9) * env(len(t), 0.0005, 0.08)


def clap():
    t = ts(0.32)
    e = sum(np.where(t > d, np.exp(-(t - d) * (150 if d < 0.03 else 17)), 0) for d in (0, 0.011, 0.022, 0.031))
    x = np.stack([band(rng.normal(size=len(t)), 850, 8500) for _ in range(2)], 1) * e[:, None]
    return x * 0.42


def hat(sec=0.05, tone=8000):
    t = ts(sec * 3)
    return band(rng.normal(size=len(t)), tone, order=4) * np.exp(-t / sec * 2.2) * 0.4


def bell(n, sec=1.6, hard=1.0):
    t = ts(sec)
    f = note(n)
    x = np.sin(2 * np.pi * f * t + 1.6 * hard * np.exp(-t * 9) * np.sin(2 * np.pi * f * 3.5 * t)) * np.exp(-t * 4.2)
    x += 0.35 * np.sin(2 * np.pi * f * 2.756 * t) * np.exp(-t * 9)
    return x * env(len(t), 0.0015, 0.2)


# ---- liquid ----

def bubble(f0, sec=0.09, rise=1.9):
    t = ts(sec)
    f = f0 * (1 + (rise - 1) * (t / sec) ** 1.5)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / sec * 4.5) * env(len(t), 0.002, 0.02)


def drip(f=620):
    x = np.zeros(int(0.5 * SR))
    a = bubble(f, 0.13, 2.3)
    x[:len(a)] += a
    b = bubble(f * 1.7, 0.07, 1.6) * 0.4
    k = int(0.075 * SR)
    x[k:k + len(b)] += b
    t = ts(0.012)
    x[:len(t)] += band(rng.normal(size=len(t)), 1500) * np.exp(-t * 400) * 0.35
    return x


def gush(sec, peak, size=1.0):
    """A sheet of liquid that goes by: a dark rush full of bubbles. `peak` is where it is loudest, from 0 to 1."""
    t = ts(sec)
    u = t / sec
    e = np.where(u < peak, (u / peak) ** 2, ((1 - u) / (1 - peak)) ** 1.6)
    out = np.zeros((len(t), 2))
    for c in range(2):
        n = rng.normal(size=len(t))
        slow = 0.6 + 0.4 * np.sin(2 * np.pi * (5 + c) * t + 3 * np.sin(2 * np.pi * 1.3 * t + c))
        out[:, c] = (band(n, 90, 480) * 1.5 + band(n, 500, 1900) * 0.5 * slow) * e
    for _ in range(int(70 * sec * size)):
        at = rng.beta(2 + 4 * peak, 2 + 4 * (1 - peak))
        b = bubble(rng.uniform(140, 900), rng.uniform(0.03, 0.12), rng.uniform(1.2, 2.4)) * rng.uniform(0.05, 0.32)
        i = int(at * (len(t) - len(b)))
        p = rng.random()
        out[i:i + len(b)] += b[:, None] * np.array([1 - p, p])
    return out * 0.6


def splash():
    t = ts(1.1)
    n = np.stack([rng.normal(size=len(t)) for _ in range(2)], 1)
    x = band(n, 300, 3800) * (np.exp(-t * 11) * (1 - np.exp(-t * 300)))[:, None] * 0.7
    x += (np.sin(2 * np.pi * np.cumsum(58 + 130 * np.exp(-t * 26)) / SR) * np.exp(-t * 8))[:, None] * 0.9
    for _ in range(26):
        b = bubble(rng.uniform(260, 1500), rng.uniform(0.03, 0.1), rng.uniform(1.3, 2.3)) * rng.uniform(0.08, 0.3)
        i = int(rng.beta(1.4, 4) * (len(t) - len(b)))
        p = rng.random()
        x[i:i + len(b)] += b[:, None] * np.array([1 - p, p])
    return x


# ---- the rest of the effects ----

def heart(soft=1.0):
    out = np.zeros(int(0.7 * SR))
    for at, f, g in ((0.0, 52, 1.0), (0.24, 44, 0.7)):
        t = ts(0.34)
        x = np.sin(2 * np.pi * np.cumsum(f + 45 * np.exp(-t * 38)) / SR) * np.exp(-t * 13) * env(len(t), 0.004, 0.08)
        x = np.tanh(x * 1.7) * g
        i = int(at * SR)
        out[i:i + len(x)] += x
    return out * soft


def boom(sec=2.2):
    t = ts(sec)
    x = np.sin(2 * np.pi * np.cumsum(34 + 95 * np.exp(-t * 9)) / SR) * np.exp(-t * 2.6)
    n = np.stack([band(rng.normal(size=len(t)), 60, 2600) for _ in range(2)], 1) * np.exp(-t * 7)[:, None] * 0.55
    return (np.tanh(x * 1.6)[:, None] + n) * env(len(t), 0.001, 0.4)[:, None]


def rush(sec=0.42, lo=500, hi=6500, peak=0.55, way=1):
    """Something that goes past, from one side to the other."""
    t = ts(sec)
    u = t / sec
    e = np.where(u < peak, (u / peak) ** 2.2, ((1 - u) / (1 - peak)) ** 1.8)
    n = rng.normal(size=len(t))
    x = (band(n, lo, hi * 0.4) * (1 - e) + band(n, lo * 1.6, hi) * e) * e
    p = (np.clip((u - 0.5) * way * 1.7, -1, 1) + 1) * np.pi / 4
    return np.stack([x * np.cos(p), x * np.sin(p)], 1) * 0.55


def riser(beats, top=9000):
    t = ts(beats * BEAT)
    u = t / t[-1]
    out = np.zeros((len(t), 2))
    for c in range(2):
        n = rng.normal(size=len(t))
        for k in range(8):
            f = 260 * (top / 260) ** (k / 7)
            out[:, c] += band(n, f * 0.75, f * 1.3) * np.exp(-((u * 7 - k) / 1.5) ** 2)
    f = 110 * 2 ** (u * 3)
    out += (np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.18 * u)[:, None]
    return out * (u ** 1.8)[:, None] * 0.5


def tick(f=2600, sec=0.028):
    t = ts(sec)
    return (band(rng.normal(size=len(t)), f * 0.6, f * 1.8) * 1.5 + np.sin(2 * np.pi * f * 0.21 * t) * 0.5) * np.exp(-t / sec * 6)


def click():
    x = np.zeros(int(0.12 * SR))
    for at, f, g in ((0, 3400, 1.0), (0.055, 2300, 0.6)):
        a = tick(f, 0.03) * g
        i = int(at * SR)
        x[i:i + len(a)] += a
    return x


def pop(n=74):
    t = ts(0.14)
    f = note(n) * (0.55 + 0.45 * np.minimum(t / 0.018, 1))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 34) * env(len(t), 0.001, 0.03)


def effects():
    s, dry = Bus(), Bus()
    # The heart, the drop, and what it does when it lands.
    for b, g in ((0, 0.9), (2, 1.0)):
        dry.put(b, heart(), 0.95 * g)
    s.put(1.1, drip(380), 0.10, 0.2)
    s.put(3.05, rush(0.42, 300, 2600, 0.95, 0), 0.30)
    s.put(4, splash(), 0.95)
    s.put(4, boom(1.8), 0.55)
    for b, f in ((4.7, 700), (5.1, 980), (5.45, 560)):
        s.put(b, drip(f), 0.16, rng.uniform(-0.7, 0.7))
    # It is pulled back in, and it is a name.
    s.put(5.6, gush(1.35, 0.8, 0.7), 0.50)
    s.put(8, boom(2.6), 0.75)
    for b in (8, 10, 12, 14):
        dry.put(b, heart(), 0.85)
    s.put(10, pop(69), 0.12)
    s.put(12, riser(4), 0.55)
    s.put(13.3, gush(2.4, 0.82, 1.2), 0.85)
    # A bar on each beat.
    for k in range(8):
        w = 1 if k % 2 else -1
        s.put(16 + k - 0.32, rush(0.30, 700, 8000, 0.75, w), 0.42)
        s.put(16 + k, pop(62 + (0, 3, 7, 10, 12, 15, 19, 24)[k]), 0.26, w * 0.3)
    s.put(16, boom(1.8), 0.70)
    s.put(23.2, rush(0.9, 200, 5000, 0.42, 1), 0.6)
    s.put(24, boom(1.6), 0.55)
    # A slab of colour with its title.
    for b in (27, 44, 52, 62, 110):
        s.put(b - 0.15, rush(0.22, 900, 9000, 0.6, 1), 0.38)
        dry.put(b + 0.02, boom(0.7), 0.42)
        for i in range(6):
            dry.put(b + 0.15 + i * 0.045, tick(1700 + 140 * i), 0.10, -0.5 + i * 0.15)
    # The sheets that cut from one scene to the next.
    for b in (32, 48, 64, 80):
        s.put(b - 1.6, gush(3.0 * BEAT + 0.15, 0.5, 1.2), 0.80)
        s.put(b, boom(1.2), 0.38)
    for b, w, n in ((34, -1, 57), (36, 1, 62), (38, -1, 65), (40, 1, 69)):
        s.put(b - 0.35, rush(0.36, 400, 7000, 0.62, w), 0.50)
        s.put(b, pop(n), 0.20)
    # The board fills up.
    for i in range(24):
        s.put(40.1 + i * 0.095, pop(62 + (0, 3, 5, 7, 10, 12, 15, 17)[i % 8] + 12 * (i // 12)), 0.10, rng.uniform(-0.8, 0.8))
    # Fourteen notifications: each one with a tone of its own, in the same scale.
    for i, n in enumerate((81, 74, 77, 86, 84, 79, 88, 69, 82, 86, 65, 89, 76, 91)):
        b = 48.5 + i * 0.40
        pan = (0.7, -0.7, 0.0)[i % 3]
        s.put(b, bell(n, 0.9, 0.7 + 0.5 * (i % 3)), 0.21, pan)
        if i % 2:
            s.put(b + 0.17, bell(n + 5, 0.8, 0.8), 0.13, pan)
        dry.put(b, tick(1500, 0.03), 0.22, pan)
    s.put(55.0, rush(0.45, 150, 3000, 0.35, 0), 0.55)
    for k in range(1, 5):
        s.put(56 + k - 0.25, rush(0.32, 350, 7000, 0.6, 1 if k % 2 else -1), 0.55)
    s.put(56, boom(1.2), 0.5)
    s.put(61, rush(0.7, 200, 5000, 0.3, 1), 0.5)
    # The keyboard, at the speed of the editor on screen.
    def keys(a, z, every=0.115):
        b = a
        while b < z:
            dry.put(b, tick(rng.uniform(1700, 3300), rng.uniform(0.02, 0.034)), rng.uniform(0.16, 0.30), rng.uniform(-0.55, -0.1))
            b += every * rng.uniform(0.6, 1.5)
    keys(64.3, 67.6)
    keys(70.3, 71.6, 0.17)
    keys(72.6, 73.6, 0.15)
    keys(74.6, 75.6, 0.10)
    for b in (68, 72, 74, 76):
        dry.put(b - 0.02, click(), 0.65, -0.2)
        s.put(b, bell(81 if b < 76 else 86, 1.2, 0.5), 0.17, 0.4)
        s.put(b, rush(0.25, 900, 8000, 0.15, 1), 0.18)
    s.put(76, riser(4), 0.55)
    # The numbers: they count up, and they land.
    s.put(80.6, gush(1.0, 0.7, 0.8), 0.45)
    for b in (82, 84, 86):
        dry.put(b, heart(), 0.55)
    for a in (83.25, 88.85, 92.85):
        for i in range(18):
            dry.put(a + 1.3 * (i / 18) ** 0.8, tick(2100 + 60 * i, 0.018), 0.13, -0.5 + i / 18)
    for b in (88, 92):
        s.put(b - 0.25, rush(0.25, 700, 8000, 0.8, 1), 0.40)
        s.put(b, boom(1.4), 0.55)
    s.put(92, riser(4), 0.50)
    # A menu on each beat.
    s.put(96, boom(2.0), 0.75)
    for k in range(1, 8):
        s.put(96 + k - 0.28, rush(0.28, 600, 8500, 0.72, 1 if k % 2 else -1), 0.45)
        dry.put(96 + k, click(), 0.30)
    # Through all of it.
    s.put(103.4, rush(1.5, 120, 4200, 0.35, 0), 0.65)
    for b in (104, 106, 108):
        s.put(b, boom(1.3), 0.50)
    for b in (105.7, 107.6, 109.5):
        s.put(b, rush(0.5, 300, 6500, 0.55, 1), 0.36)
    s.put(108.5, riser(3.4), 0.50)
    s.put(110.5, gush(1.9, 0.75, 1.6), 0.95)
    # What is left: the name, and the heart.
    s.put(112, boom(2.6), 0.75)
    s.put(112.8, gush(1.6, 0.35, 1.0), 0.55)
    for b, g in ((116, 0.9), (118, 0.9), (120, 0.85), (122, 0.8), (124, 0.75)):
        dry.put(b, heart(), g)
    s.put(119, pop(74), 0.12)
    s.put(126.1, drip(520), 0.42)
    s.put(126.5, drip(860), 0.12, 0.4)
    return s.a + wet(s.a, room(1.5, 6500, 5)) * 0.20 + dry.a + wet(dry.a, room(0.5, 8000, 6)) * 0.07


def song(path):
    """The part of the song that the film uses. It is mastered loud and dark: less bass, more air."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"],
                         stdout=subprocess.PIPE, check=True).stdout
    i = int(round(FROM * BEAT * SR))
    x = np.frombuffer(raw, np.float32).reshape(-1, 2)[i:i + N].astype(np.float64)
    x = x - band(x, None, 120, 1) * 0.30 + band(x, 3000, None, 1) * 1.1
    # Its quiet part is almost out of phase, and a phone with one speaker would lose it.
    x = x * 0.75 + x[:, ::-1] * 0.25
    # It stops before the last beats, and the room keeps it for a moment: the drop falls in silence.
    b = np.arange(N) / SR / BEAT
    dry = x * np.interp(b, [123.9, 124.0], [1, 0])[:, None]
    return dry + wet(dry * (b > 122)[:, None], room(2.6, 5000, 8))[:N] * 0.30


def main():
    with ProcessPoolExecutor(2) as pool:
        fx = pool.submit(effects)
        music = song(sys.argv[1])
        fx = fx.result()[:N]
    n = N
    # The effects push the music down a little, so that both are heard.
    level = np.sqrt(np.maximum(sosfilt(butter(1, 9, "low", fs=SR, output="sos"), (fx ** 2).mean(1)), 0))
    music = music / (1 + 0.8 * level)[:, None]
    # The effects are heard for their body and not for their rumble, which belongs to the kick.
    fx = fx * 0.8 - band(fx, None, 110) * 0.28 + band(fx, 2200) * 0.35
    # How loud each scene is: the heart is alone at first, and the quiet part of the song comes forward.
    b = np.arange(n) / SR / BEAT
    music *= np.interp(b, [0, 3.9, 4.2, 7.9, 8, 15.9, 16, 79.9, 80, 111.9, 112, 128],
                       [0.08, 0.35, 0.60, 0.7, 0.85, 1.2, 1, 1, 0.9, 1.25, 1, 1])[:, None]
    fx = fx * np.interp(b, [0, 3.9, 4, 7.9, 8, 15, 16, 128], [0.62, 0.62, 0.8, 0.7, 0.75, 0.9, 1, 1])[:, None]
    x = music * 0.62 + fx * 0.78
    x = band(x, 26)
    x = np.tanh(x * 0.92) / 0.92
    t = np.arange(n) / SR
    x *= (np.minimum(t / 0.02, 1) * np.clip((60 - t) / 1.1, 0, 1))[:, None]
    x *= 0.80 / np.abs(x).max()
    with wave.open(sys.argv[2], "wb") as w:
        w.setnchannels(2), w.setsampwidth(2), w.setframerate(SR)
        w.writeframes((x * 32767 + rng.uniform(-0.5, 0.5, x.shape)).clip(-32767, 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main()
