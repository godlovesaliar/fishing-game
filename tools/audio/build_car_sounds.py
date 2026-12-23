"""Synthesises the traffic sounds in assets/audio: car_horn_01.ogg (a car's two-note beep),
car_horn_02.ogg (a box truck's lower one) and car_bump_01.ogg (a dull bumper thud).
No recordings needed:

    python tools/audio/build_car_sounds.py

Needs ffmpeg on PATH and numpy.
"""
import os
import subprocess

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio")


def write(name, x, peak_db):
    x = x / (np.max(np.abs(x)) + 1e-9) * 10 ** (peak_db / 20)
    path = os.path.abspath(os.path.join(OUT, name))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "4", path], input=(x * 32767).astype("<i2").tobytes(), check=True)
    print("wrote", path)


def horn(notes, secs):
    """Two reeds a third apart, soft-edged so it reads as a polite tap, not a blare."""
    t = np.arange(int(SR * secs)) / SR
    x = np.zeros(len(t))
    for f in notes:
        for h in range(1, 12):
            # a horn's trumpet favours the middle harmonics
            x += np.sin(2 * np.pi * f * h * t + h) * np.exp(-((h - 3.0) / 3.2) ** 2) / h ** 0.4
    env = np.minimum(1.0, t / 0.012) * np.minimum(1.0, (secs - t) / 0.06)
    return x * np.clip(env, 0, 1)


def bump():
    rng = np.random.default_rng(7)
    t = np.arange(int(SR * 0.45)) / SR
    f = 62 + 70 * np.exp(-t * 28)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 13)
    noise = np.convolve(rng.normal(0, 1, len(t)), np.ones(24) / 24, "same") * np.exp(-t * 34) * 2.2
    rattle = np.sin(2 * np.pi * 410 * t) * np.exp(-t * 26) * 0.12
    x = (body + noise + rattle) * np.minimum(1.0, t / 0.002)
    return x * np.minimum(1.0, (t[-1] - t) / 0.05)


if __name__ == "__main__":
    write("car_horn_01.ogg", horn([415, 520], 0.28), -5.0)
    write("car_horn_02.ogg", horn([250, 310], 0.42), -5.0)
    write("car_bump_01.ogg", bump(), -3.0)
