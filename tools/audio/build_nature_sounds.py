"""Cuts the Turner Pond ambience and nature one-shots out of the 99Sounds
"Nature Sounds" pack (free, royalty-free, no credit required; recorded by Free
To Use Sounds in Taiwan and Thailand) into small .ogg files in
assets/audio/nature/.

The pack itself (3 GB of 96 kHz WAVs) is not in the repo. Unzip it anywhere and
run:

    python tools/audio/build_nature_sounds.py "<folder with '99Sounds Nature Sounds'>"

Needs ffmpeg on PATH and numpy.

Choices, so the pond sounds like a Massachusetts cedar swamp and not the coast:
- no surf, waterfall or "high waves" files; the river and creek beds only play
  near the riffle and the spillway, never as a pond-wide bed
- the day birds and night insects beds are high-passed to drop the distant
  river and the wind rumble on the recorder, which read as waves
- loops are cross-faded into themselves so they repeat without a click
"""
import os
import subprocess
import sys

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "nature")

# name: (file in the pack, start s, length s, ffmpeg filter, kind, level)
# kind "loop" = seamless stereo bed, normalised to an RMS of `level` dBFS
# kind "shot" = mono one-shot, peak-normalised to `level` dBFS, faded out
BEDS = {
    "amb_day_birds": ("Water/AMBForst-LR_Thailand-Ambience, Forest, Birds, Wind, Distance River, Flow, Birds, Daytime, 03.wav",
                      0.0, 38.0, "highpass=f=900,highpass=f=900", "loop", -30.0),
    "amb_night_insects": ("Forest/AMBForst-LR_Thailand-Ambience, Forest, Night, Cicadas, River, Flow, Serene, 05.wav",
                          10.0, 45.0, "highpass=f=1300,highpass=f=1300,lowpass=f=9000", "loop", -30.0),
    "amb_frogs": ("Animals/ANMLAmph-LR_Taiwan-Animals, Amphibian, Frogs, Croaking, Vocalization, Village, Taiwan, 13.wav",
                  0.0, 46.0, "highpass=f=300", "loop", -28.0),
    "amb_rain": ("Rain/RAINMisc-LR_Thailand-Rain, Forest, Leaves, Bush, Tree, Wooden Roof, Cicadas, Splash, 01.wav",
                 5.0, 45.0, "highpass=f=150", "loop", -27.0),
    "amb_wind": ("Wind/WINDVege-LR_Taiwan-Wind, Vegetation, Strong, Powerful, Lakeside, Park, Daytime Taitung, 01.wav",
                 0.0, 50.0, "highpass=f=320,highpass=f=320,lowpass=f=7000,alimiter=limit=0.5", "loop", -27.0),
    "amb_stream": ("Water/WATRFlow-LR_Taiwan-Water, Flow, River, Forest, Calm, Pot Holes, Taipei, 01.wav",
                   20.0, 30.0, "highpass=f=200", "loop", -24.0),
    "amb_lapping": ("Water/WATRSplsh-LR_Taiwan-Water, Splash, Textures, Creek, Alishan, 01.wav",
                    0.0, 14.0, "highpass=f=200,lowpass=f=2600", "loop", -28.0),
    "crow_01": ("Animals/BIRDCrow-LR_Taiwan-Birds, Crow, Cawing, Park, Forest, Taipei, 01.wav", 0.0, 0.0, "highpass=f=200", "shot", -4.0),
    "crow_02": ("Animals/BIRDCrow-LR_Taiwan-Birds, Crow, Cawing, Park, Forest, Taipei, 02.wav", 0.0, 0.0, "highpass=f=200", "shot", -4.0),
    "crow_03": ("Animals/BIRDCrow-LR_Taiwan-Birds, Crow, Cawing, Park, Forest, Taipei, 05.wav", 0.0, 0.0, "highpass=f=200", "shot", -4.0),
    "squirrel_01": ("Animals/ANMLRdnt-LR_Taiwan, Animal, Rodent, Squirrel, Squeaks, Barks, Grunts, Water, Flow, Taipei, 02.wav", 0.0, 0.0, "highpass=f=500", "shot", -6.0),
    "squirrel_02": ("Animals/ANMLRdnt-LR_Taiwan, Animal, Rodent, Squirrel, Squeaks, Barks, Grunts, Water, Flow, Taipei, 04.wav", 0.0, 0.0, "highpass=f=500", "shot", -6.0),
    "frog_croak_01": ("Animals/ANMLAmph-LR_Taiwan-Animals, Amphibian, Frogs, Croaking, Vocalization, Village, Taiwan, 03.wav", 0.0, 0.0, "highpass=f=200", "shot", -6.0),
    "frog_croak_02": ("Animals/ANMLAmph-LR_Taiwan-Animals, Amphibian, Frogs, Croaking, Vocalization, Village, Taiwan, 07.wav", 0.0, 0.0, "highpass=f=200", "shot", -6.0),
    # single plops out of the creek splash recordings: fish rising, and junk coming out of the water
    "fish_jump_01": ("Water/WATRSplsh-LR_Taiwan-Water, Splash, Textures, Creek, Alishan, 03.wav", 7.58, 1.1, "highpass=f=180", "shot", -3.0),
    "fish_jump_02": ("Water/WATRSplsh-LR_Taiwan-Water, Splash, Textures, Creek, Alishan, 01.wav", 2.72, 1.1, "highpass=f=180", "shot", -3.0),
    "fish_jump_03": ("Water/WATRSplsh-LR_Taiwan-Water, Splash, Textures, Creek, Alishan, 02.wav", 13.0, 1.1, "highpass=f=180", "shot", -3.0),
}


def decode(path, start, length, filt, channels):
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start)]
    if length > 0:
        cmd += ["-t", str(length)]
    cmd += ["-i", path, "-af", filt, "-ac", str(channels), "-ar", str(SR), "-f", "f32le", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, channels).copy()


def seamless(x, fade_s=3.0):
    """Last fade_s seconds are blended over the first, so the end runs into the start."""
    n = int(fade_s * SR)
    body, tail = x[:-n].copy(), x[-n:]
    t = np.linspace(0.0, np.pi / 2, n)[:, None]
    body[:n] = body[:n] * np.sin(t) + tail * np.cos(t)   # equal power
    return body


def encode(x, name, channels, quality):
    path = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(channels), "-i", "-",
                    "-c:a", "libvorbis", "-q:a", str(quality), path],
                   input=np.clip(x, -1, 1).astype(np.float32).tobytes(), check=True)
    return path


def main():
    root = sys.argv[1]
    if os.path.isdir(os.path.join(root, "99Sounds Nature Sounds")):
        root = os.path.join(root, "99Sounds Nature Sounds")
    os.makedirs(OUT, exist_ok=True)
    for name, (rel, start, length, filt, kind, level) in BEDS.items():
        src = os.path.join(root, rel)
        if kind == "loop":
            x = decode(src, start, length + 3.0, filt, 2)
            x = seamless(x)
            rms = np.sqrt((x ** 2).mean())
            x *= 10 ** (level / 20) / max(rms, 1e-9)
            path = encode(x, name, 2, 3)
        else:
            x = decode(src, start, length, filt, 1)
            fade = min(int(0.25 * SR), len(x) // 3)
            x[-fade:] *= np.linspace(1, 0, fade)[:, None]
            x[: int(0.004 * SR)] *= np.linspace(0, 1, int(0.004 * SR))[:, None]
            x *= 10 ** (level / 20) / max(np.abs(x).max(), 1e-9)
            path = encode(x, name, 1, 4)
        print(f"{name:20s} {len(x) / SR:5.1f}s  {os.path.getsize(path) / 1024:6.0f} KB")
    x = fire_crackle()
    path = encode(x, "amb_fire", 2, 3)
    print(f"{'amb_fire':20s} {len(x) / SR:5.1f}s  {os.path.getsize(path) / 1024:6.0f} KB  (synthesised)")


def _onepole_lp(x, hz):
    a = np.exp(-2 * np.pi * hz / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):   # short signals only
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    return y


def fire_crackle(seconds=24.0, seed=7):
    """The pack has no campfire, so this one is made: a low breathy roar of flame,
    a faint hiss, and pops and snaps of wood, each a tiny decaying burst of noise."""
    rng = np.random.default_rng(seed)
    n = int((seconds + 3.0) * SR) // 8 * 8
    out = np.zeros((n, 2), np.float32)
    # roar: noise smoothed twice, slowly breathing
    roar = rng.standard_normal(n // 8).astype(np.float32)
    roar = _onepole_lp(_onepole_lp(roar, 220 / 8), 220 / 8)
    roar = np.repeat(roar, 8)[:n]
    breath = 0.65 + 0.35 * np.sin(np.linspace(0, 2 * np.pi * 5, n)) * np.sin(np.linspace(0, 2 * np.pi * 2.3, n))
    roar = roar / np.abs(roar).max() * 0.1 * breath
    hiss = np.diff(rng.standard_normal(n + 1)).astype(np.float32) * 0.006
    for c in range(2):
        out[:, c] += roar + hiss
    # crackles: many small ticks, now and then a louder snap
    for rate, amp, dur in ((16.0, 0.3, 0.0025), (2.5, 0.6, 0.006), (0.3, 0.9, 0.012)):
        k = rng.poisson(rate * n / SR)
        for t in rng.integers(0, n - SR // 10, k):
            m = int(rng.uniform(0.5, 1.5) * dur * SR) + 8
            burst = np.diff(rng.standard_normal(m + 1)) * np.exp(-np.linspace(0, 6, m))
            a = amp * rng.uniform(0.3, 1.0)
            pan = rng.uniform(0.25, 0.75)
            out[t:t + m, 0] += burst * a * (1 - pan)
            out[t:t + m, 1] += burst * a * pan
    out = seamless(out)
    out *= 10 ** (-30 / 20) / np.sqrt((out ** 2).mean())
    out = np.tanh(out / 0.6) * 0.6   # round off the loudest snaps
    return out


if __name__ == "__main__":
    main()
