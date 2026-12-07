"""Синтетические гласные через анализатор. С аргументом-путём пишет из них тестовый WAV."""
import os
import sys
import wave

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mic"))
import mic

RATE = mic.RATE


def vowel(formants, f0=120, sec=0.6):
    n = int(RATE * sec)
    src = np.zeros(n)
    src[::RATE // f0] = 1.0
    for i in range(1, n):  # спад голосового источника
        src[i] += 0.97 * src[i - 1]
    src = np.append(0, np.diff(src))
    out = src
    for f, bw in zip((*formants, 3500), (80, 100, 160, 250)):
        r = np.exp(-np.pi * bw / RATE)
        b1, b2 = 2 * r * np.cos(2 * np.pi * f / RATE), -r * r
        y = np.zeros(n)
        for i in range(n):
            y[i] = out[i] + b1 * y[i - 1] + b2 * y[i - 2]
        out = y
    return out / np.abs(out).max() * 0.4


def pcm(x):
    return (x * 32767).astype(np.int16).tobytes()


rng = np.random.default_rng(1)
quiet = rng.normal(0, 0.0008, int(RATE * 0.5))
hiss = rng.normal(0, 1, int(RATE * 0.5))
hiss = np.diff(np.diff(hiss, prepend=0), prepend=0)
hiss = hiss / np.abs(hiss).max() * 0.2

SOUNDS = {k: vowel(mic.FORMANTS[k]) for k in "AOUIE"}
SOUNDS["S"] = hiss

failed = 0
for pitch in (110, 150):
    for key in "AOUIES":
        sound = hiss if key == "S" else vowel(mic.FORMANTS[key], pitch)
        an = mic.Analyzer()
        data = pcm(np.concatenate((quiet, sound)))
        got = []
        for i in range(0, len(data) - 959, 960):
            v = an.feed(data[i:i + 960])
            if i > len(quiet) * 2 + 4000:
                got.append(v)
        mean = {k: float(np.mean([g[k] for g in got])) for k in got[0]}
        best = max("AOUIES", key=mean.get)
        failed += best != key or mean["loud"] < 0.3
        print(f"{pitch} Гц {key} -> {best}  громкость {mean['loud']:.2f}  доля {mean[best]:.2f}")

an = mic.Analyzer()
silent = pcm(rng.normal(0, 0.0008, RATE))
levels = [an.feed(silent[i:i + 960])["loud"] for i in range(0, len(silent) - 959, 960)]
failed += max(levels[20:]) > 0.05
print(f"тишина: максимум {max(levels[20:]):.2f}")

if len(sys.argv) > 1:
    parts = []
    for key in "AOUIES":
        parts += [SOUNDS[key], quiet]
    with wave.open(sys.argv[1], "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(pcm(np.concatenate(parts)))

print("OK" if not failed else f"ОШИБОК: {failed}")
sys.exit(1 if failed else 0)
