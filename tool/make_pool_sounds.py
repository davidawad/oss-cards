#!/usr/bin/env python3
"""Makes the pool sounds in packages/table_sound/assets, from arithmetic alone.

    python3 tool/make_pool_sounds.py

Ball clicks, cushion thuds, pockets and the cue: all synthetic, so all CC0.
Reuses the helpers of make_sounds.py, which must sit beside it.
"""
import math, random, struct, wave, importlib.util, sys
from pathlib import Path

# make_sounds.py writes files when imported, so take only its helpers.
src = (Path(__file__).parent / "make_sounds.py").read_text().split("# How loud each sound sits")[0]
ns = {"__file__": str(Path(__file__).parent / "make_sounds.py")}
exec(compile(src, "make_sounds.py", "exec"), ns)
RATE, OUT = ns["RATE"], ns["OUT"]
mix, tone, noise, empty, partials, run = (ns[k] for k in ("mix", "tone", "noise", "empty", "partials", "run"))
rnd = random.Random(11)


def click(pitch=1.0, hard=False):
    """Two phenolic balls meeting: a bright, very short ring and a tick."""
    f = [2650 * pitch, 4900 * pitch, 7200 * pitch]
    out = partials(f, 0.09, 0.012 if not hard else 0.018)
    mix(out, noise(0.004, 2500, 11000, 0.0012), gain=0.9)
    if hard:
        mix(out, tone(1250 * pitch, 0.05, 0.012), gain=0.5)
    return out


def crack():
    out = click(0.9, True)
    for i in range(1, 9):
        mix(out, click(rnd.uniform(0.8, 1.2), True), i * rnd.uniform(0.004, 0.009), 0.7 / (1 + i * 0.15))
    mix(out, tone(95, 0.18, 0.06), 0.0, 0.8)
    return out


def rail(pitch=1.0):
    out = tone(150 * pitch, 0.13, 0.03, attack=0.001)
    mix(out, noise(0.05, 200, 1100, 0.012), gain=0.8)
    return out


def pocket(pitch=1.0):
    """The ball drops into leather and rolls down the gutter."""
    out = tone(240 * pitch, 0.22, 0.07, attack=0.003, slide=-0.7)
    mix(out, noise(0.15, 300, 1600, swell=True), gain=0.55)
    mix(out, click(0.6), 0.02, 0.3)
    for i, t in enumerate([0.09, 0.16, 0.21]):
        mix(out, click(0.5 - i * 0.05), t, 0.18 / (1 + i))
    return out


def cue(pitch=1.0):
    out = noise(0.012, 2500, 9000, 0.004)
    mix(out, tone(950 * pitch, 0.05, 0.012), gain=0.55)
    return out


def place():
    out = tone(420, 0.09, 0.025, attack=0.002)
    mix(out, noise(0.03, 300, 2000, 0.008), gain=0.5)
    return out


def soft_click():
    return tone(780, 0.08, 0.018, attack=0.003)


def soft_thud():
    return tone(190, 0.15, 0.04, attack=0.005)


def soft_drop():
    return tone(430, 0.2, 0.06, attack=0.004, slide=-0.6)


def beep(f, s=0.05):
    return tone(f, s, s * 1.4, "square")


SOUNDS = {
    "poolClick": ([click(p) for p in (1.0, 1.07, 0.94)], 0.42),
    "poolClack": ([click(p, True) for p in (1.0, 0.93)], 0.62),
    "poolCrack": ([crack()], 0.9),
    "poolRail": ([rail(p) for p in (1.0, 1.12)], 0.55),
    "poolPocket": ([pocket(p) for p in (1.0, 1.1)], 0.6),
    "poolCue": ([cue(p) for p in (1.0, 1.08)], 0.5),
    "poolSet": ([place()], 0.5),
    "softClick": ([soft_click()], 0.4),
    "softThud": ([soft_thud()], 0.5),
    "softDrop": ([soft_drop()], 0.5),
    "retroClick": ([beep(1568, 0.03)], 0.3),
    "retroThud": ([beep(262, 0.06)], 0.3),
    "retroDrop": ([run([988, 740, 523], lambda f: beep(f, 0.05), 0.045)], 0.3),
    "retroCue": ([beep(2093, 0.015)], 0.25),
}

OUT.mkdir(parents=True, exist_ok=True)
for name, (takes, level) in SOUNDS.items():
    for i, x in enumerate(takes, 1):
        fade = int(RATE * 0.004)
        for k in range(min(fade, len(x))):
            x[-1 - k] *= k / fade
        peak = max(abs(v) for v in x)
        gain = level / peak
        with wave.open(str(OUT / f"{name}-{i}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(b"".join(struct.pack("<h", int(v * gain * 32767)) for v in x))
print(f"{sum(len(t) for t, _ in SOUNDS.values())} files in {OUT}")
