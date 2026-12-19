"""Synthesises assets/audio/plane_flyover.ogg: a small single-prop plane passing
high overhead (Cessna-ish drone), for the flyover the overworld only shows as a
ground shadow. No recording needed:

    python tools/audio/build_plane_sound.py

Needs ffmpeg on PATH and numpy.

How it sounds like a plane and not a drone toy:
- a low engine fundamental (~75 Hz at the source, 4-cylinder firing) with a
  buzzy stack of harmonics and a propeller blade-pass hum
- the pitch slides down through the pass (Doppler), loudest a little after
  the middle (sound arrives late from altitude)
- the far ends are muffled (air eats the highs over distance) and a breathy
  wind-noise layer fills the low end
"""
import os
import subprocess

import numpy as np

SR = 44100
SECS = 26.0          # matches Landmarks.PLANE_SECS
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "plane_flyover.ogg")


def lowpass(x, a):
    """One-pole low-pass; a (0..1) per sample may vary over time."""
    y = np.empty_like(x)
    acc = 0.0
    a = np.broadcast_to(a, x.shape)
    for i in range(len(x)):
        acc += a[i] * (x[i] - acc)
        y[i] = acc
    return y


def main():
    rng = np.random.default_rng(13)
    n = int(SR * SECS)
    t = np.arange(n) / SR
    # position along the pass: -1 .. 1, closest at 0 (just after the middle)
    u = (t / SECS) * 2.0 - 1.0 - 0.06
    alt = 0.32                                      # height vs half the pass length
    dist = np.sqrt(u * u + alt * alt)
    # radial speed sign drives the Doppler: approaching = higher
    radial = -u / dist
    doppler = 1.0 + 0.07 * radial
    wobble = 1.0 + 0.004 * np.sin(2 * np.pi * 0.37 * t) + 0.002 * np.sin(2 * np.pi * 1.3 * t)
    f0 = 74.0 * doppler * wobble
    phase = 2 * np.pi * np.cumsum(f0) / SR

    eng = np.zeros(n)
    for h, amp in [(1, 1.0), (2, 0.75), (3, 0.5), (4, 0.42), (5, 0.25), (6, 0.2), (8, 0.12), (10, 0.07), (12, 0.05)]:
        eng += amp * np.sin(h * phase + rng.uniform(0, 6.28))
    # firing pulses make it buzz instead of hum
    eng *= 0.75 + 0.25 * np.sin(phase * 0.5) ** 2
    prop = 0.35 * np.sin(phase * 1.5 + 0.5)           # 2-blade prop at 1.5x the firing rate
    noise = rng.normal(0, 1, n)
    rumble = lowpass(noise, 0.02) * 6.0                # wind-y air noise
    hiss = lowpass(noise, 0.25) * 0.25

    x = eng + prop + rumble + hiss
    # distance: louder near, highs muffled far away
    loud = (alt / dist) ** 1.4
    bright = 0.035 + 0.22 * (alt / dist) ** 2
    x = lowpass(x, bright)
    x = lowpass(x, np.minimum(bright * 1.6, 0.6))
    x *= loud
    # fade the very ends to silence
    edge = np.minimum(1.0, np.minimum(t / 3.0, (SECS - t) / 3.0))
    x *= edge * edge
    x /= np.max(np.abs(x)) + 1e-9
    x *= 10 ** (-6.0 / 20)

    # slight stereo drift left to right
    pan = np.clip((u + 1.0) / 2.0, 0, 1)
    left = x * np.sqrt(1.0 - 0.5 * pan)
    right = x * np.sqrt(0.5 + 0.5 * pan)
    st = np.stack([left, right], axis=1).astype(np.float32)
    pcm = (st * 32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2",
                    "-i", "-", "-c:a", "libvorbis", "-q:a", "3", os.path.abspath(OUT)], input=pcm, check=True)
    print("wrote", os.path.abspath(OUT), os.path.getsize(OUT) // 1024, "KB")


if __name__ == "__main__":
    main()
