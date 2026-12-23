#!/usr/bin/env python3
"""Makes the synthetic sounds in packages/table_sound/assets.

    python3 tool/make_sounds.py

Everything whose name starts with wood, soft or retro comes from here, from
arithmetic alone. The recorded ones come from tool/get_sounds.sh.
"""
import math, random, struct, wave
from pathlib import Path

RATE = 32000
OUT = Path(__file__).parent.parent / "packages/table_sound/assets"
rnd = random.Random(7)


def empty(seconds):
    return [0.0] * int(RATE * seconds)


def mix(into, part, at=0.0, gain=1.0):
    i = int(at * RATE)
    into.extend([0.0] * max(0, i + len(part) - len(into)))
    for k, x in enumerate(part):
        into[i + k] += x * gain
    return into


def tone(freq, seconds, decay, shape="sine", attack=0.002, slide=0.0):
    out, phase = [], 0.0
    for k in range(int(RATE * seconds)):
        t = k / RATE
        phase += freq * (1 + slide * t) / RATE
        p = phase % 1
        x = math.sin(2 * math.pi * p) if shape == "sine" else (0.6 if p < 0.5 else -0.6)
        out.append(x * math.exp(-t / decay) * min(1, t / attack))
    return out


def noise(seconds, low, high, decay=None, swell=False):
    """Hiss between two frequencies: a card on felt, a sleeve, a click."""
    a, b = 1 - math.exp(-2 * math.pi * high / RATE), 1 - math.exp(-2 * math.pi * low / RATE)
    n, y, z, out = int(RATE * seconds), 0.0, 0.0, []
    for k in range(n):
        y += a * (rnd.uniform(-1, 1) - y)
        z += b * (y - z)
        t = k / RATE
        env = math.sin(math.pi * k / n) ** 2 if swell else math.exp(-t / decay) * min(1, t / 0.0008)
        out.append((y - z) * env)
    return out


def partials(freqs, seconds, decay, shape="sine"):
    """Struck things ring at uneven multiples; the high ones die first."""
    out = empty(seconds)
    for i, f in enumerate(freqs):
        mix(out, tone(f, seconds, decay / (1 + i * 0.7), shape), gain=1 / (1 + i))
    return out


def wood(freq, decay=0.05):
    out = partials([freq, freq * 2.8, freq * 5.1], 0.16, decay)
    return mix(out, noise(0.01, 400, 3000, 0.003), gain=0.5)


def bell(freq, seconds=1.1):
    return partials([freq, freq * 2.0, freq * 2.76, freq * 5.4], seconds, seconds / 3.2)


def bar(freq, seconds=0.5):
    """A soft wooden bar, like a marimba."""
    return mix(tone(freq, seconds, seconds / 4, attack=0.004), tone(freq * 4, 0.1, 0.025), gain=0.25)


def run(notes, make, gap):
    out = []
    for i, n in enumerate(notes):
        mix(out, make(n), i * gap)
    return out


def wooden():
    return {
        "knock": mix(wood(190), wood(180), 0.12, 0.85),
        "turn": run([659.3, 880.0], bar, 0.1),
        "win": run([523.3, 659.3, 784.0, 1046.5], bar, 0.085),
        "bell": bell(740),
        "start": bell(1108.7, 0.8),
        "tick": wood(980, 0.018),
        "error": mix(wood(130, 0.07), wood(116, 0.07), 0.09),
    }


def soft():
    def pad(f, s=0.45):
        return tone(f, s, s / 3.5, attack=0.014)

    return {
        "card": noise(0.09, 500, 2200, swell=True),
        "flip": noise(0.13, 500, 2600, swell=True),
        "fold": noise(0.24, 300, 1500, swell=True),
        "chip": tone(1250, 0.12, 0.026, attack=0.004),
        "chips": run([1180, 1320, 1240, 1400], lambda f: tone(f, 0.12, 0.024, attack=0.004), 0.05),
        "knock": run([210, 200], lambda f: tone(f, 0.16, 0.035, attack=0.004), 0.13),
        "turn": run([587.3, 784.0], pad, 0.13),
        "win": run([523.3, 659.3, 784.0], pad, 0.13),
        "bell": pad(659.3, 1.2),
        "start": pad(880.0, 0.8),
        "tick": tone(900, 0.05, 0.012, attack=0.003),
        "buy": pad(784.0, 0.3),
        "sell": pad(587.3, 0.3),
        "trade": tone(1000, 0.09, 0.02, attack=0.004),
        "error": pad(196.0, 0.3),
    }


def retro():
    def beep(f, s=0.07):
        return tone(f, s, s * 1.4, "square")

    return {
        "card": noise(0.035, 1000, 12000, 0.02),
        "flip": beep(990, 0.03) + beep(1320, 0.03),
        "fold": tone(520, 0.14, 0.1, "square", slide=-4),
        "chip": beep(1568, 0.04),
        "chips": run([1318, 1568, 1318, 1760], lambda f: beep(f, 0.04), 0.045),
        "knock": run([220, 220], lambda f: beep(f, 0.05), 0.1),
        "turn": run([784, 1175], beep, 0.08),
        "win": run([523, 659, 784, 1047, 1319], beep, 0.075),
        "bell": run([1047, 784, 523], lambda f: beep(f, 0.14), 0.15),
        "start": run([523, 784, 1047], beep, 0.09),
        "tick": beep(1760, 0.02),
        "buy": run([988, 1319], lambda f: beep(f, 0.09), 0.07),
        "sell": run([988, 740], lambda f: beep(f, 0.09), 0.07),
        "trade": beep(1175, 0.03),
        "error": beep(147, 0.18),
    }


# How loud each sound sits: a card is not a bell.
LEVEL = {"card": 0.4, "flip": 0.45, "fold": 0.35, "chip": 0.45, "chips": 0.55, "knock": 0.6,
         "turn": 0.5, "win": 0.6, "bell": 0.6, "start": 0.45, "tick": 0.35, "buy": 0.6,
         "sell": 0.6, "trade": 0.28, "error": 0.45}

for name, sounds in {"wood": wooden(), "soft": soft(), "retro": retro()}.items():
    OUT.mkdir(parents=True, exist_ok=True)
    for key, x in sounds.items():
        fade = int(RATE * 0.004)
        for k in range(min(fade, len(x))):
            x[-1 - k] *= k / fade
        peak = max(abs(v) for v in x)
        gain = LEVEL[key] * (0.7 if name == "retro" else 1) / peak
        with wave.open(str(OUT / f"{name}{key.capitalize()}-1.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(b"".join(struct.pack("<h", int(v * gain * 32767)) for v in x))
