#!/usr/bin/env python3
"""Wayne's Hawaiian shirt (Onota's shop): hibiscus and palm leaves on teal, all over. Writes
assets/models/angler/tex/shirt_wayne.png (ShopView lays it over his whole tee). Needs Pillow."""
import math
import os
import random
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 1024
K = 2                    # drawn at twice the size, then shrunk smooth
rng = random.Random(50)
TEAL = (38, 128, 140)
img = Image.new("RGB", (S * K, S * K), TEAL)
d = ImageDraw.Draw(img)


def blob(cx, cy, length, width, ang, col):
    """A pointed leaf or petal from (cx, cy) outward."""
    pts = []
    for side in (1, -1):
        for i in range(13):
            t = i / 12 if side > 0 else 1 - i / 12
            w = math.sin(math.pi * t ** 0.8) * width * side
            pts.append((cx + math.cos(ang) * length * t - math.sin(ang) * w, cy + math.sin(ang) * length * t + math.cos(ang) * w))
    d.polygon(pts, fill=col)


def frond(cx, cy, r, ang):
    col = rng.choice([(28, 92, 82), (76, 150, 98), (24, 84, 98)])
    for i in range(9):
        a = ang + (i - 4) * 0.27
        blob(cx, cy, r * (1 - abs(i - 4) * 0.09), r * 0.075, a, col)


def flower(cx, cy, r, ang):
    col, mid = rng.choice([((236, 88, 74), (170, 34, 48)), ((250, 238, 214), (240, 160, 60)), ((248, 170, 62), (214, 84, 40))])
    for i in range(5):
        blob(cx, cy, r, r * 0.42, ang + i * math.tau / 5, col)
    d.ellipse([cx - r * 0.24, cy - r * 0.24, cx + r * 0.24, cy + r * 0.24], fill=mid)
    a = ang + 0.6
    d.line([(cx, cy), (cx + math.cos(a) * r * 0.62, cy + math.sin(a) * r * 0.62)], fill=(250, 214, 90), width=int(r * 0.09))


step = 118 * K
spots = [(x * step + (y % 2) * step // 2 + rng.randint(-14, 14) * K, y * step * 0.86 + rng.randint(-12, 12) * K) for y in range(-1, 12) for x in range(-1, 11)]
for x, y in spots:
    frond(x + 34 * K, y - 20 * K, 78 * K, rng.random() * math.tau)
for x, y in spots:
    flower(x, y, rng.randint(36, 46) * K, rng.random() * math.tau)
img.resize((S, S), Image.LANCZOS).save(os.path.join(ROOT, "assets/models/angler/tex/shirt_wayne.png"))
