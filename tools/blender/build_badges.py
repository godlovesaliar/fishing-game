"""Draws the cap badges: assets/models/angler/tex/badges.png, a 4 x 2 sheet of 256 px tiles
(AnglerLook.BADGES says which cap wears which). Plain Pillow, no Blender:

    python3 tools/blender/build_badges.py

0 bass, 1 hook, 2 pine, 3 anchor (one colour, sewn in the thread colour the game picks),
4 leather patch, 5 round bobber patch, 6 worn bass patch, 7 antlers (one colour)."""
import math, os
from PIL import Image, ImageDraw

S, K = 256, 4                       # tile size, and how much bigger it is drawn
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "angler", "tex", "badges.png")
WHITE = (255, 255, 255, 255)


def tile(draw, bleed):
    """One tile; clear pixels carry the `bleed` colour so its edge never goes dark."""
    im = Image.new("RGBA", (S * K, S * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    draw(d, lambda *p: [(x * K, y * K) for x, y in p])
    im = im.resize((S, S), Image.LANCZOS)
    flat = Image.new("RGBA", (S, S), bleed[:3] + (0,))
    rgb = Image.alpha_composite(Image.new("RGBA", (S, S), bleed[:3] + (255,)), im)
    rgb.putalpha(im.getchannel("A"))
    return rgb if im.getbbox() else flat


def curve(pts, n=16):
    """A smooth closed outline through the points (Catmull-Rom)."""
    out, m = [], len(pts)
    for i in range(m):
        p0, p1, p2, p3 = (pts[(i + j - 1) % m] for j in range(4))
        for s in range(n):
            t = s / n
            out.append(tuple(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - e) * t * t + (3 * b - a - 3 * c + e) * t ** 3)
                             for a, b, c, e in zip(p0, p1, p2, p3)))
    return out


def bass(d, P, col, eye, cx=128, cy=128, s=1.0):
    at = lambda *q: P(*[(cx + x * s, cy + y * s) for x, y in q])
    d.polygon(at(*curve([(-104, 4), (-78, -26), (-36, -42), (12, -38), (52, -20), (76, -7), (76, 9), (48, 24), (4, 38), (-44, 36), (-76, 24), (-92, 14)])), fill=col)
    d.polygon(at((68, -6), (108, -40), (98, 0), (108, 40), (68, 8)), fill=col)                     # tail
    d.polygon(at((-46, -36), (-34, -62), (-14, -56), (-4, -60), (6, -44), (24, -56), (42, -44), (48, -18)), fill=col)      # back fins
    d.polygon(at((-26, 32), (-8, 58), (6, 34)), fill=col)
    d.polygon(at((26, 28), (44, 50), (50, 20)), fill=col)
    d.line(at((-103, 6), (-82, 10), (-68, 4)), fill=eye, width=int(5 * K * s))                     # the big jaw
    d.line(at((-54, -26), (-47, -4), (-54, 20)), fill=eye, width=int(5 * K * s))                   # gill
    d.line(at((-38, -3), (0, -6), (64, 1)), fill=eye, width=int(6 * K * s))                        # the stripe down its side
    (x0, y0), (x1, y1) = at((-79, -18), (-67, -6))
    d.ellipse((x0, y0, x1, y1), fill=eye)


CLEAR = (0, 0, 0, 0)


def hook(d, P):
    w = 15 * K
    d.arc((*P((114, 34))[0], *P((150, 70))[0]), 0, 360, fill=WHITE, width=11 * K)
    d.line(P((132, 66), (132, 168)), fill=WHITE, width=w)
    d.arc((*P((56, 116))[0], *P((140, 222))[0]), 0, 180, fill=WHITE, width=w)
    d.line(P((64, 172), (64, 128)), fill=WHITE, width=w - 3 * K)
    d.polygon(P((52, 142), (66, 98), (94, 146), (72, 134)), fill=WHITE)


def pine(d, P):
    for top, half, bot in ((26, 40, 88), (62, 56, 136), (104, 72, 188)):
        d.polygon(P((128, top), (128 + half, bot), (128 + half * 0.45, bot - 8), (128, bot + 6), (128 - half * 0.45, bot - 8), (128 - half, bot)), fill=WHITE)
    d.rectangle((*P((118, 186))[0], *P((138, 226))[0]), fill=WHITE)


def anchor(d, P):
    d.arc((*P((108, 26))[0], *P((148, 66))[0]), 0, 360, fill=WHITE, width=11 * K)
    d.line(P((128, 62), (128, 218)), fill=WHITE, width=16 * K)
    d.line(P((92, 88), (164, 88)), fill=WHITE, width=14 * K)
    d.arc((*P((54, 96))[0], *P((202, 226))[0]), 12, 168, fill=WHITE, width=16 * K)
    for s in (-1, 1):
        d.polygon(P((128 + s * 92, 178), (128 + s * 70, 130), (128 + s * 44, 176)), fill=WHITE)


def leather(d, P):
    d.rounded_rectangle((*P((20, 56))[0], *P((236, 200))[0]), 16 * K, fill=(122, 78, 44, 255))
    d.rounded_rectangle((*P((29, 65))[0], *P((227, 191))[0]), 10 * K, outline=(196, 150, 98, 255), width=3 * K)
    bass(d, P, (62, 36, 20, 255), (122, 78, 44, 255), s=0.82)


def bobber(d, P):
    d.ellipse((*P((28, 28))[0], *P((228, 228))[0]), fill=(240, 230, 204, 255), outline=(34, 52, 74, 255), width=13 * K)
    box = (*P((82, 78))[0], *P((174, 170))[0])
    d.pieslice(box, 180, 360, fill=(200, 48, 38, 255))
    d.pieslice(box, 0, 180, fill=(252, 250, 244, 255))
    d.ellipse(box, outline=(34, 52, 74, 255), width=5 * K)
    d.line(P((82, 124), (174, 124)), fill=(34, 52, 74, 255), width=5 * K)
    d.line(P((128, 54), (128, 80)), fill=(34, 52, 74, 255), width=8 * K)
    wave = [(62 + i * 4, 186 + 6 * math.sin(i * 0.55)) for i in range(34)]
    d.line(P(*wave), fill=(60, 116, 150, 255), width=8 * K, joint="curve")


def worn(d, P):
    d.ellipse((*P((14, 52))[0], *P((242, 204))[0]), fill=(232, 222, 196, 255), outline=(150, 62, 44, 255), width=10 * K)
    bass(d, P, (52, 84, 66, 255), (232, 222, 196, 255), s=0.78)


def antlers(d, P):
    for s in (-1, 1):
        q = lambda *pts: P(*[(128 + s * x, y) for x, y in pts])
        d.line(q((12, 196), (30, 160), (66, 138), (88, 100), (86, 48)), fill=WHITE, width=14 * K, joint="curve")
        for a, b in (((34, 156), (30, 108)), ((64, 138), (58, 78)), ((86, 104), (112, 74))):
            d.line(q(a, b), fill=WHITE, width=11 * K)
    d.ellipse((*P((104, 180))[0], *P((152, 222))[0]), fill=WHITE)


def main():
    sheet = Image.new("RGBA", (S * 4, S * 2), (0, 0, 0, 0))
    tiles = [(lambda d, P: bass(d, P, WHITE, CLEAR), WHITE), (hook, WHITE), (pine, WHITE), (anchor, WHITE),
             (leather, (122, 78, 44)), (bobber, (34, 52, 74)), (worn, (150, 62, 44)), (antlers, WHITE)]
    for i, (f, bleed) in enumerate(tiles):
        sheet.paste(tile(f, bleed), ((i % 4) * S, (i // 4) * S))
    sheet.save(OUT)


if __name__ == "__main__":
    main()
