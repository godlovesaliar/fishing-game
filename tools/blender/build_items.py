"""Builds the small item models the menus render pictures from, and exports one
.glb per item to assets/models/items/<category>/<id>.glb (<id> = the .tres name in data/).

Run inside Blender; it borrows build_angler.py's mesh and texture helpers and removes
what it made from the open scene when it is done. Every model has a centred origin,
its long axis and its front along +X, and one small painted texture.

    exec(open(".../build_items.py").read(), {"RUN": True})                 # everything
    exec(open(".../build_items.py").read(), {"RUN": True, "ONLY": "lures"}) # one category or id
"""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
_g = {"ROOT": ROOT, "__name__": "build_angler"}
exec(compile(open(os.path.join(ROOT, "tools", "blender", "build_angler.py")).read(), "build_angler.py", "exec"), _g)
Part, Tex, R, material, collection, export, mul = (_g[k] for k in ("Part", "Tex", "R", "material", "collection", "export", "mul"))

OUT = os.path.join(ROOT, "assets", "models", "items")
X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)
STEEL = (0.70, 0.71, 0.72)
GOLD = (0.86, 0.68, 0.26)
BRASS = (0.74, 0.58, 0.24)
BLACK = (0.09, 0.09, 0.10)
WHITE = (0.94, 0.94, 0.91)
CORK = (0.78, 0.62, 0.44)
PUMPKIN = (0.33, 0.36, 0.18)
ITEMS = []


def item(cat, name, n=64, base=(0.5, 0.5, 0.5)):
    def deco(fn):
        ITEMS.append((cat, name, fn, n, base))
        return fn
    return deco


# ---------------------------------------------------------------- helpers

class Sheet:
    """One item's texture: painted strips from the bottom, flat colour cells from the top."""

    def __init__(self, n, base):
        self.t = Tex("tex", n, base)
        self.n, self.i = n, 0

    def strip(self, x, y, w, h):
        return self.t.strip(x, y, w, h)

    def cs(self, col):
        per = self.n // 4
        st = self.t.strip((self.i % per) * 4, self.n - 4 - 4 * (self.i // per), 4, 4)
        self.i += 1
        st.fill(col)
        return st


def grid(s):
    xs, ys = s._grids()
    A = np.broadcast_to((xs - s.x0) / s.w, (s.h, s.w))
    C = np.broadcast_to(np.interp((ys - s.y0) / s.h, s.ts, s.keys), (s.h, s.w))
    return s.tex.a[s.y0:s.y0 + s.h, s.x0:s.x0 + s.w], A, C


def blend(reg, col, M):
    M = np.clip(M, 0.0, 1.0)[..., None]
    reg[:] = reg * (1.0 - M) + np.array(col) * M


def dot(s, a, c, rx, ry, col):
    xs, ys = s._grids()
    M = np.broadcast_to(((xs - s.X(a)) / rx) ** 2 + ((ys - s.Y(c)) / ry) ** 2 <= 1.0, (s.h, s.w))
    s.tex.a[s.y0:s.y0 + s.h, s.x0:s.x0 + s.w][M] = col


def flakes(s, col, count, seed=1):
    rng = np.random.default_rng(seed)
    reg = s.tex.a[s.y0:s.y0 + s.h, s.x0:s.x0 + s.w]
    for _ in range(count):
        reg[rng.integers(0, s.h), rng.integers(0, s.w)] = col


def ribs(s, step, k):
    s.tex.a[s.y0:s.y0 + s.h:step, s.x0:s.x0 + s.w] *= k


def streaks(s, k=0.25, seed=3):
    rng = np.random.default_rng(seed)
    reg = s.tex.a[s.y0:s.y0 + s.h, s.x0:s.x0 + s.w]
    reg *= (1.0 - k + 2 * k * rng.random((1, s.w, 1)))


def xl(p, rings, strip, n=8, e=1.0, caps=(True, True)):
    """A loft along X. rings: (x, half height, half width[, centre z[, centre y]])."""
    rs = []
    for r in rings:
        x, rz, ry = r[0], r[1], r[2]
        rs.append(R((x, r[4] if len(r) > 4 else 0.0, r[3] if len(r) > 3 else 0.0), rz, ry))
    return p.loft(rs, n=n, axis=X, ref=Z, e=e, strip=strip, caps=caps)


def tube(p, pts, r, strip, n=5, ref=Y, caps=(True, True)):
    rr = r if isinstance(r, (list, tuple)) else [r] * len(pts)
    return p.loft([R(c, q) for c, q in zip(pts, rr)], n=n, ref=ref, strip=strip, caps=caps)


def xform(p, v0, M=None, at=(0, 0, 0)):
    M = M or Matrix.Identity(3)
    for i in range(v0, len(p.v)):
        p.v[i] = M @ p.v[i] + Vector(at)


def rot(axis, deg):
    return Matrix.Rotation(math.radians(deg), 3, axis)


def hook(p, at, s, strip, roll=0.0, M=None):
    """A J hook: eye at `at`, shank running back along -X, bend hanging down."""
    v0 = len(p.v)
    w = 0.035 * s
    pts = [(0, 0, 0), (-1.0 * s, 0, 0), (-1.22 * s, 0, -0.12 * s), (-1.3 * s, 0, -0.38 * s),
           (-1.12 * s, 0, -0.58 * s), (-0.85 * s, 0, -0.52 * s), (-0.72 * s, 0, -0.33 * s)]
    tube(p, pts, [w] * 6 + [w * 0.3], strip, n=4)
    m = rot("X", roll)
    xform(p, v0, (M @ m) if M else m, at)


def treble(p, at, s, strip, M=None):
    for k in range(3):
        hook(p, at, s, strip, roll=k * 120.0, M=M)


def blade(p, l, w, strip):
    """A thin oval blade lying in the XZ plane, centred on the origin. Returns its first vertex."""
    v0 = len(p.v)
    rings = []
    for i in range(7):
        t = i / 6.0
        rings.append(((t - 0.5) * l, w / 2 * math.sin(math.pi * t) ** 0.7 + 0.002, max(l * 0.012, 0.001)))
    xl(p, rings, strip, n=8)
    return v0


def ball(p, c, r, strip, n=8, m=5):
    rings = []
    for j in range(m + 1):
        th = math.pi * j / m
        rings.append((c[0] - r * math.cos(th), r * math.sin(th) + 1e-4, r * math.sin(th) + 1e-4, c[2], c[1]))
    return xl(p, rings, strip, n=n)


def poly(p, pts, strip):
    ids = [p._add(q, {}) for q in pts]
    p._face(ids, 0, [strip.uv(0.5, 0.5)] * len(ids))


def quad(p, pts, strip, uvs=((0, 0), (1, 0), (1, 1), (0, 1))):
    ids = [p._add(q, {}) for q in pts]
    p._face(ids, 0, [strip.uv(a, c) for a, c in uvs])


def zloft(p, rings, strip, n=12, e=1.0, caps=(True, True), ref=(-1, 0, 0)):
    """A loft up Z. rings: (z, radius along X, radius along Y). With the default ref,
    a = 0.5 is the +X (front) side."""
    return p.loft([R((0, 0, z), rx, ry) for z, rx, ry in rings], n=n, axis=Z, ref=ref, e=e, strip=strip, caps=caps)


# ---------------------------------------------------------------- fish

def fish(p, S, prof, H, W, back, side, belly, fin, pattern=None, dorsal=(), anal=(), tail="fork", tail_h=0.9,
         eye=(0.9, 0.12), iris=(0.92, 0.78, 0.25), barbels=False, mouth=0.08, belly_fin=None):
    """A fish one unit long, nose at +X. prof: (x 0..1 from the tail, half height, half
    width, centre height), the last three as fractions of H/2, W/2 and H/2."""
    back, side, belly = np.array(back), np.array(side), np.array(belly)
    Xn = lambda x: x - 0.5

    def at(x):
        for a, b in zip(prof, prof[1:]):
            if x <= b[0]:
                t = max(0.0, (x - a[0]) / (b[0] - a[0]))
                return [a[i] + (b[i] - a[i]) * t for i in (1, 2, 3)]
        return list(prof[-1][1:])

    top = lambda x: (at(x)[2] + at(x)[0]) * H / 2
    bot = lambda x: (at(x)[2] - at(x)[0]) * H / 2
    body = p.loft([R((Xn(x), 0, c * H / 2), h * H / 2, w * W / 2) for x, h, w, c in prof],
                  n=12, axis=X, ref=Z, strip=S.strip(0, 0, 128, 244))
    reg, A, C = grid(body)
    V = np.cos(2 * np.pi * A)                 # +1 along the back, -1 along the belly
    XN = C + 0.5
    t1 = np.clip((V - 0.2) / 0.5, 0, 1)[..., None]
    t2 = np.clip((-V - 0.4) / 0.35, 0, 1)[..., None]
    reg[:] = (side * (1 - t1) + back * t1) * (1 - t2) + belly * t2
    if pattern:
        pattern(reg, V, XN, np.random.default_rng(5))
    reg *= (1.0 - 0.10 * np.clip((0.3 - XN) / 0.3, 0, 1))[..., None]
    ex, ev = eye
    ea = math.acos(ev) / (2 * math.pi)
    for a in (ea, 1.0 - ea):
        dot(body, a, Xn(ex), 4.2, 7.0, iris)
        dot(body, a, Xn(ex), 2.4, 4.0, (0.05, 0.05, 0.05))
        body.hline(Xn(ex - 0.085), a - 0.10, a + 0.12, k=0.62, w=2)                 # gill cover
        body.stroke(a + (0.10 if a < 0.5 else -0.10), Xn(1.0), a + (0.12 if a < 0.5 else -0.12), Xn(1.0 - mouth), k=0.45, w=1.5)
    fs = S.cs(fin)
    fb = S.cs(belly_fin or fin)
    for xa, xb, h in dorsal:
        sp = xb - xa
        poly(p, [(Xn(xa), 0, top(xa) - 0.01), (Xn(xa + 0.05 * sp), 0, top(xa) + h * H * 0.55),
                 (Xn(xb - 0.3 * sp), 0, top(xb - 0.3 * sp) + h * H), (Xn(xb), 0, top(xb) - 0.01)], fs)
    for xa, xb, h in anal:
        sp = xb - xa
        poly(p, [(Xn(xb), 0, bot(xb) + 0.01), (Xn(xb - 0.25 * sp), 0, bot(xb) - h * H),
                 (Xn(xa + 0.05 * sp), 0, bot(xa) - h * H * 0.5), (Xn(xa), 0, bot(xa) + 0.01)], fb)
    x0 = prof[0][0] + 0.02
    ph, th = prof[0][1] * H / 2, tail_h * H / 2
    if tail == "fork":
        poly(p, [(Xn(x0), 0, ph * 0.8), (Xn(0.0), 0, th), (Xn(0.07), 0, 0), (Xn(0.0), 0, -th), (Xn(x0), 0, -ph * 0.8)], fs)
    else:
        poly(p, [(Xn(x0), 0, ph * 0.8), (Xn(0.04), 0, th * 0.85), (Xn(0.0), 0, th * 0.4), (Xn(0.0), 0, -th * 0.4),
                 (Xn(0.04), 0, -th * 0.85), (Xn(x0), 0, -ph * 0.8)], fs)
    xp = ex - 0.14
    wy = at(xp)[1] * W / 2 * 0.92
    zc = at(xp)[2] * H / 2 - 0.18 * at(xp)[0] * H / 2
    for s in (-1, 1):                                                              # pectoral and pelvic fins
        poly(p, [(Xn(xp), s * wy, zc + 0.02), (Xn(xp - 0.11), s * (wy + 0.05), zc - 0.01), (Xn(xp - 0.07), s * (wy + 0.01), zc - 0.07)], fb)
        poly(p, [(Xn(xp - 0.06), s * 0.012, bot(xp - 0.06) + 0.01), (Xn(xp - 0.16), s * 0.03, bot(xp - 0.1) - 0.06 * H / 0.3),
                 (Xn(xp - 0.13), s * 0.012, bot(xp - 0.13) + 0.01)], fb)
    if barbels:
        bs = S.cs(mul(tuple(back), 0.7))
        zz = at(0.99)[2] * H / 2
        for s in (-1, 1):
            tube(p, [(0.48, s * 0.035, zz), (0.50, s * 0.09, zz - 0.01), (0.44, s * 0.15, zz - 0.05)], [0.007, 0.006, 0.003], bs, n=4, ref=Z)
            tube(p, [(0.47, s * 0.02, zz - 0.03), (0.47, s * 0.03, zz - 0.08), (0.44, s * 0.04, zz - 0.11)], [0.006, 0.005, 0.003], bs, n=4, ref=X)
            tube(p, [(0.485, s * 0.02, zz + 0.02), (0.51, s * 0.03, zz + 0.05)], [0.005, 0.003], bs, n=4, ref=Y)
    S.t.noise(0.06, 4)
    return body


BASS = [(0.13, 0.22, 0.20, 0), (0.24, 0.42, 0.48, 0), (0.42, 0.85, 0.90, 0), (0.60, 1.0, 1.0, 0), (0.76, 0.92, 0.96, -0.03),
        (0.88, 0.66, 0.80, -0.06), (0.96, 0.34, 0.50, -0.10), (1.0, 0.10, 0.18, -0.13)]
DEEP = [(0.13, 0.18, 0.2, 0), (0.22, 0.45, 0.5, 0), (0.38, 0.88, 0.9, 0), (0.56, 1.0, 1.0, 0), (0.74, 0.86, 0.95, 0),
        (0.88, 0.52, 0.75, -0.04), (0.96, 0.26, 0.45, -0.06), (1.0, 0.08, 0.15, -0.08)]
SLIM = [(0.10, 0.34, 0.3, 0), (0.20, 0.72, 0.75, 0), (0.45, 1.0, 1.0, 0), (0.70, 0.96, 1.0, 0), (0.82, 0.74, 0.9, -0.04),
        (0.92, 0.44, 0.72, -0.12), (1.0, 0.12, 0.42, -0.2)]
CAT = [(0.12, 0.30, 0.18, 0), (0.25, 0.58, 0.42, 0), (0.48, 0.90, 0.78, 0), (0.70, 1.0, 1.0, 0), (0.86, 0.86, 1.08, -0.05),
       (0.95, 0.60, 0.95, -0.10), (1.0, 0.30, 0.60, -0.14)]
MINNOW = [(0.13, 0.24, 0.25, 0), (0.25, 0.55, 0.6, 0), (0.50, 1.0, 1.0, 0), (0.72, 0.92, 0.95, 0), (0.88, 0.60, 0.75, -0.03),
          (0.96, 0.32, 0.45, -0.05), (1.0, 0.10, 0.15, -0.06)]


def bars(count, depth, col, lo=-0.5, x0=0.18, x1=0.82, width=0.3):
    def fn(reg, V, XN, rng):
        ph = (XN - x0) / (x1 - x0) * count
        M = (np.abs((ph % 1.0) - 0.5) < width / 2) & (XN > x0) & (XN < x1)
        fade = np.clip((V - lo) / 0.5, 0, 1)
        blend(reg, col, M * fade * depth)
    return fn


def blotch_band(col, depth=0.75):
    def fn(reg, V, XN, rng):
        wob = 0.10 * np.sin(XN * 37) + 0.07 * np.sin(XN * 83 + 1.3)
        M = (np.abs(V + 0.02 - wob * 0.5) < 0.16 + wob) & (XN > 0.14) & (XN < 0.93)
        blend(reg, col, M * depth)
        sp = (rng.random(reg.shape[:2]) < 0.05) & (V > 0.0) & (V < 0.6)
        blend(reg, col, sp * 0.5)
    return fn


def chain(col):
    def fn(reg, V, XN, rng):
        a = np.abs(np.sin(XN * 46 + 2.2 * np.sin(V * 7))) < 0.22
        b = np.abs(np.sin(V * 9 + 1.6 * np.sin(XN * 40))) < 0.2
        M = (a | b) & (V > -0.55) & (V < 0.75) & (XN > 0.12) & (XN < 0.9)
        blend(reg, col, M * 0.7)
    return fn


def speckle(col, dens=0.3):
    def fn(reg, V, XN, rng):
        n = rng.random((reg.shape[0] // 3 + 1, reg.shape[1] // 3 + 1))
        n = np.kron(n, np.ones((3, 3)))[:reg.shape[0], :reg.shape[1]]
        M = (n < dens * np.clip((V + 0.6) / 1.2, 0.15, 1.0)) & (XN > 0.12) & (XN < 0.95)
        blend(reg, col, M * 0.85)
    return fn


def lateral(col):
    def fn(reg, V, XN, rng):
        blend(reg, col, (np.abs(V + 0.05) < 0.06) * 0.6)
    return fn


def both(*fns):
    def fn(reg, V, XN, rng):
        for f in fns:
            f(reg, V, XN, rng)
    return fn


@item("species", "largemouth_bass", 256)
def largemouth(p, S):
    fish(p, S, BASS, 0.30, 0.15, (0.22, 0.30, 0.15), (0.52, 0.60, 0.30), (0.93, 0.93, 0.85), (0.30, 0.36, 0.20),
         pattern=blotch_band((0.12, 0.16, 0.09)), dorsal=[(0.52, 0.70, 0.16), (0.34, 0.52, 0.2)], anal=[(0.30, 0.44, 0.16)],
         tail_h=0.95, eye=(0.90, 0.2), mouth=0.13)


@item("species", "smallmouth_bass", 256)
def smallmouth(p, S):
    fish(p, S, BASS, 0.27, 0.14, (0.30, 0.24, 0.11), (0.60, 0.47, 0.24), (0.90, 0.85, 0.70), (0.38, 0.29, 0.14),
         pattern=bars(9, 0.6, (0.22, 0.16, 0.08), width=0.4), dorsal=[(0.52, 0.70, 0.13), (0.34, 0.52, 0.18)], anal=[(0.30, 0.44, 0.15)],
         tail_h=0.9, eye=(0.90, 0.2), iris=(0.78, 0.2, 0.12), mouth=0.09)


@item("species", "chain_pickerel", 256)
def pickerel(p, S):
    fish(p, S, SLIM, 0.15, 0.10, (0.20, 0.27, 0.12), (0.66, 0.68, 0.34), (0.93, 0.92, 0.80), (0.34, 0.38, 0.18),
         pattern=chain((0.17, 0.22, 0.10)), dorsal=[(0.17, 0.31, 0.5)], anal=[(0.17, 0.30, 0.45)], tail_h=1.5,
         eye=(0.86, 0.35), mouth=0.12)


@item("species", "black_crappie", 256)
def crappie(p, S):
    fish(p, S, DEEP, 0.44, 0.10, (0.20, 0.24, 0.18), (0.70, 0.74, 0.64), (0.93, 0.93, 0.88), (0.30, 0.32, 0.26),
         pattern=speckle((0.08, 0.09, 0.08), 0.42), dorsal=[(0.28, 0.62, 0.22)], anal=[(0.26, 0.56, 0.22)], tail_h=0.75,
         eye=(0.90, 0.1), mouth=0.07)


@item("species", "yellow_perch", 256)
def perch(p, S):
    fish(p, S, BASS, 0.27, 0.12, (0.30, 0.33, 0.12), (0.86, 0.72, 0.20), (0.95, 0.93, 0.80), (0.36, 0.38, 0.16),
         pattern=bars(7, 0.85, (0.16, 0.18, 0.08), lo=-0.45, width=0.42), dorsal=[(0.54, 0.72, 0.17), (0.36, 0.52, 0.15)],
         anal=[(0.32, 0.44, 0.14)], tail_h=0.85, eye=(0.90, 0.15), mouth=0.07, belly_fin=(0.93, 0.48, 0.14))


@item("species", "brown_bullhead", 256)
def bullhead(p, S):
    fish(p, S, CAT, 0.22, 0.21, (0.26, 0.19, 0.11), (0.42, 0.32, 0.18), (0.90, 0.84, 0.62), (0.24, 0.18, 0.11),
         pattern=speckle((0.16, 0.11, 0.07), 0.28), dorsal=[(0.56, 0.66, 0.3), (0.22, 0.30, 0.12)], anal=[(0.24, 0.44, 0.2)],
         tail="round", tail_h=1.0, eye=(0.93, 0.5), iris=(0.75, 0.68, 0.4), barbels=True, mouth=0.04)


@item("species", "banded_sunfish", 256)
def sunfish(p, S):
    fish(p, S, DEEP, 0.46, 0.12, (0.26, 0.29, 0.14), (0.56, 0.56, 0.30), (0.88, 0.80, 0.48), (0.32, 0.34, 0.18),
         pattern=both(bars(6, 0.75, (0.13, 0.14, 0.08), lo=-0.7, width=0.4), speckle((0.80, 0.78, 0.5), 0.07)),
         dorsal=[(0.30, 0.68, 0.14)], anal=[(0.28, 0.5, 0.16)], tail="round", tail_h=0.7, eye=(0.90, 0.1), mouth=0.05)


@item("lures", "shiners", 256)
def shiner(p, S):
    fish(p, S, MINNOW, 0.26, 0.09, (0.30, 0.33, 0.16), (0.84, 0.72, 0.34), (0.95, 0.93, 0.84), (0.72, 0.56, 0.24),
         pattern=lateral((0.45, 0.42, 0.22)), dorsal=[(0.44, 0.58, 0.2)], anal=[(0.28, 0.44, 0.18)], tail_h=1.0,
         eye=(0.92, 0.1), iris=(0.92, 0.86, 0.6), mouth=0.04)


@item("lures", "mumpers", 256)
def mumper(p, S):
    fish(p, S, MINNOW, 0.25, 0.15, (0.25, 0.27, 0.15), (0.52, 0.52, 0.32), (0.90, 0.84, 0.56), (0.50, 0.48, 0.26),
         pattern=bars(11, 0.6, (0.82, 0.82, 0.66), lo=-0.6, width=0.3), dorsal=[(0.30, 0.46, 0.2)], anal=[(0.26, 0.40, 0.18)],
         tail="round", tail_h=0.9, eye=(0.93, 0.3), iris=(0.86, 0.78, 0.4), mouth=0.03)


# ---------------------------------------------------------------- lures

def lure_body(p, S, rings, back, side, belly, strip=None, scales=True, gill=(0.85, 0.2, 0.15), eye_at=None, n=10):
    """A hard bait: dark back, flashy sides with scale lines, pale belly, an eye and a gill slash."""
    st = xl(p, rings, strip or S.strip(0, 0, 64, 112), n=n)
    reg, A, C = grid(st)
    V = np.cos(2 * np.pi * A)
    t1 = np.clip((V - 0.35) / 0.3, 0, 1)[..., None]
    t2 = np.clip((-V - 0.45) / 0.3, 0, 1)[..., None]
    reg[:] = (np.array(side) * (1 - t1) + np.array(back) * t1) * (1 - t2) + np.array(belly) * t2
    if scales:
        xs, ys = st._grids()
        M = (((xs + ys) % 4 < 1) | ((xs - ys) % 4 < 1)) & (np.abs(V) < 0.5)
        reg[M] *= 0.86
    x1 = rings[-1][0]
    ex = eye_at if eye_at is not None else x1 - 0.10 * (x1 - rings[0][0])
    for a in (0.21, 0.79):
        dot(st, a, ex, 3.0, 4.5, (0.95, 0.85, 0.3))
        dot(st, a, ex, 1.6, 2.4, (0.04, 0.04, 0.04))
        st.hline(ex - 0.07 * (x1 - rings[0][0]), a - 0.08, a + 0.08, col=gill, w=2)
    return st


@item("lures", "inline_spinner")
def inline_spinner(p, S):
    steel, red, brown = S.cs(STEEL), S.cs((0.78, 0.14, 0.12)), S.cs((0.36, 0.22, 0.12))
    tube(p, [(0.46, 0, 0), (-0.36, 0, 0)], 0.008, steel, n=4)
    tube(p, [(0.46, 0, 0), (0.49, 0, 0.03), (0.52, 0, 0), (0.49, 0, -0.03), (0.46, 0, 0)], 0.007, steel, n=4)
    body = xl(p, [(0.02, 0.012, 0.012), (-0.02, 0.045, 0.045), (-0.13, 0.05, 0.05), (-0.21, 0.03, 0.03), (-0.23, 0.012, 0.012)],
              S.strip(0, 0, 32, 32))
    body.fill(BRASS)
    body.fill((0.78, 0.14, 0.12), 0, 1, -0.15, -0.05)
    body.shade(lambda A, C: 0.8 + 0.4 * np.exp(-((A - 0.15) / 0.1) ** 2))
    ball(p, (0.07, 0, 0), 0.028, red)
    bl = S.strip(32, 0, 32, 32)
    v0 = blade(p, 0.30, 0.14, bl)
    bl.fill((0.86, 0.87, 0.88))
    bl.shade(lambda A, C: 0.82 + 0.3 * np.cos(C * 60.0) ** 2)
    xform(p, v0, rot("Y", -24), (0.20, 0, 0.085))
    hk = xl(p, [(-0.24, 0.02, 0.02), (-0.34, 0.05, 0.05), (-0.50, 0.075, 0.075)], S.strip(0, 32, 32, 16), caps=(False, False))
    hk.fill((0.40, 0.25, 0.13))
    streaks(hk, 0.35)
    treble(p, (-0.36, 0, 0), 0.12, steel)


def soft_worm(p, S, col, pts, radii, flake=(0.05, 0.05, 0.05)):
    st = S.strip(0, 0, 32, 56)
    p.loft([R(c, r[0], r[1]) if isinstance(r, tuple) else R(c, r) for c, r in zip(pts, radii)], n=8, ref=Y, strip=st)
    st.fill(col)
    ribs(st, 3, 0.82)
    st.shade(lambda A, C: 0.85 + 0.3 * np.exp(-((A - 0.5) / 0.12) ** 2))
    flakes(st, flake, 40)
    return st


@item("lures", "texas_worm")
def texas_worm(p, S):
    pts, rad = [], []
    for i in range(15):
        t = i / 14.0
        x = 0.46 - 1.0 * t
        pts.append((x, 0, 0.035 * math.sin(t * 7.0) * (0.3 + t)))
        rad.append(0.036 - 0.014 * t if t < 0.8 else (0.05 + 0.05 * (t - 0.8) / 0.2, 0.006))
    rad[0] = 0.02
    soft_worm(p, S, (0.30, 0.11, 0.30), pts, rad, flake=(0.55, 0.3, 0.6))
    xl(p, [(0.46, 0.036, 0.036), (0.52, 0.03, 0.03), (0.585, 0.01, 0.01)], S.cs(BRASS))
    hook(p, (0.45, 0, 0.0), 0.24, S.cs(BLACK), roll=0)


@item("lures", "stick_worm")
def stick_worm(p, S):
    pts = [(0.5 - i / 10.0, 0, 0.012 * math.sin(i * 0.9)) for i in range(11)]
    rad = [0.02] + [0.042] * 4 + [0.045] + [0.04] * 3 + [0.034, 0.018]
    st = soft_worm(p, S, PUMPKIN, pts, rad)
    st.fill(BLACK, 0, 1, 0.49, 0.53)                     # the O-ring of a wacky rig
    hook(p, (0.0, 0.0, 0.17), 0.2, S.cs(BLACK), M=rot("Y", -90))


@item("lures", "squarebill_crank", 128)
def squarebill(p, S):
    lure_body(p, S, [(-0.33, 0.025, 0.018), (-0.26, 0.09, 0.05), (-0.10, 0.15, 0.085), (0.08, 0.17, 0.095), (0.22, 0.14, 0.085),
                     (0.30, 0.09, 0.06), (0.345, 0.035, 0.03)], (0.10, 0.16, 0.10), (0.78, 0.86, 0.22), (0.95, 0.55, 0.16))
    lip = S.cs((0.80, 0.88, 0.90))
    v0 = len(p.v)
    p.box((0.06, 0, 0), (0.15, 0.13, 0.008), {}, uv=lip.uv(0.5, 0.5))
    xform(p, v0, rot("Y", 38), (0.33, 0, -0.075))
    steel = S.cs(STEEL)
    treble(p, (0.03, 0, -0.165), 0.085, steel, M=rot("Y", -90))
    treble(p, (-0.335, 0, 0), 0.085, steel)


@item("lures", "jerkbait", 128)
def jerkbait(p, S):
    lure_body(p, S, [(-0.47, 0.02, 0.015), (-0.38, 0.055, 0.035), (-0.15, 0.085, 0.055), (0.12, 0.095, 0.06), (0.32, 0.08, 0.055),
                     (0.42, 0.05, 0.04), (0.47, 0.02, 0.018)], (0.13, 0.22, 0.42), (0.80, 0.83, 0.86), (0.95, 0.94, 0.90))
    lip = S.cs((0.80, 0.88, 0.90))
    v0 = len(p.v)
    p.box((0.045, 0, 0), (0.10, 0.07, 0.006), {}, uv=lip.uv(0.5, 0.5))
    xform(p, v0, rot("Y", 30), (0.44, 0, -0.04))
    steel = S.cs(STEEL)
    for x in (0.2, -0.12):
        treble(p, (x, 0, -0.09), 0.06, steel, M=rot("Y", -90))
    treble(p, (-0.47, 0, 0), 0.06, steel)


@item("lures", "chug_popper", 128)
def chug_popper(p, S):
    st = lure_body(p, S, [(-0.30, 0.03, 0.03), (-0.18, 0.07, 0.065), (0.05, 0.095, 0.09), (0.24, 0.115, 0.105), (0.30, 0.12, 0.11),
                          (0.30, 0.085, 0.078), (0.255, 0.05, 0.045)], (0.16, 0.30, 0.14), (0.88, 0.80, 0.26), (0.95, 0.94, 0.90),
                   gill=(0.1, 0.1, 0.1), eye_at=0.2)
    st.fill((0.82, 0.14, 0.12), 0, 1, 0.295, None)       # the cupped red mouth
    flakes(st, (0.05, 0.05, 0.05), 30)
    fe = xl(p, [(-0.29, 0.025, 0.025), (-0.42, 0.06, 0.05), (-0.60, 0.03, 0.02)], S.strip(0, 112, 64, 12), caps=(False, True))
    fe.fill(WHITE)
    fe.fill((0.82, 0.14, 0.12), 0.0, 0.3)
    fe.fill((0.82, 0.14, 0.12), 0.6, 0.8)
    streaks(fe, 0.2)
    steel = S.cs(STEEL)
    treble(p, (0.02, 0, -0.095), 0.07, steel, M=rot("Y", -90))
    hook(p, (-0.3, 0, 0), 0.12, steel)


@item("lures", "crappie_jig")
def crappie_jig(p, S):
    head = ball(p, (0.22, 0, 0), 0.055, S.strip(0, 0, 32, 16))
    head.fill((0.93, 0.36, 0.56))
    for a in (0.22, 0.78):
        dot(head, a, 0.235, 3.0, 2.5, (0.98, 0.95, 0.3))
        dot(head, a, 0.235, 1.4, 1.2, BLACK)
    body = xl(p, [(0.17, 0.035, 0.035), (0.0, 0.04, 0.04), (-0.08, 0.03, 0.03)], S.strip(0, 16, 32, 12))
    body.fill((0.72, 0.88, 0.18))
    ribs(body, 2, 0.85)
    tail = xl(p, [(-0.07, 0.03, 0.03), (-0.2, 0.075, 0.06), (-0.34, 0.06, 0.045), (-0.46, 0.015, 0.012)], S.strip(0, 28, 32, 24), n=8)
    tail.fill(WHITE)
    tail.fill((0.72, 0.88, 0.18), 0, 1, -0.2, None, k=0.5)
    streaks(tail, 0.22)
    steel = S.cs(STEEL)
    tube(p, [(0.22, 0, 0.05), (0.22, 0, 0.10)], 0.008, steel, n=4, ref=X)
    hook(p, (0.2, 0, 0.01), 0.26, steel, roll=180)


@item("lures", "tube_jig")
def tube_jig(p, S):
    st = xl(p, [(0.33, 0.02, 0.02), (0.29, 0.055, 0.055), (0.2, 0.07, 0.07), (-0.08, 0.07, 0.07)], S.strip(0, 0, 32, 32), n=10, caps=(True, False))
    st.fill(PUMPKIN)
    st.shade(lambda A, C: 0.8 + 0.35 * np.exp(-(A / 0.12) ** 2) + 0.35 * np.exp(-((A - 1) / 0.12) ** 2))
    flakes(st, BLACK, 60)
    flakes(st, (0.8, 0.6, 0.2), 14, 2)
    ts = S.strip(0, 32, 32, 16)
    ts.fill(mul(PUMPKIN, 0.9))
    streaks(ts, 0.2)
    for i in range(10):                                   # the tentacle skirt
        a = 2 * math.pi * i / 10
        cy, cz = math.cos(a), math.sin(a)
        w = 0.02
        ty, tz = -cz * w, cy * w
        flare = 1.0 + 0.9 * (0.6 + 0.4 * math.sin(i * 2.4))
        quad(p, [(-0.08, 0.07 * cy - ty, 0.07 * cz - tz), (-0.08, 0.07 * cy + ty, 0.07 * cz + tz),
                 (-0.48, 0.07 * cy * flare + ty * 0.5, 0.07 * cz * flare + tz * 0.5), (-0.48, 0.07 * cy * flare - ty * 0.5, 0.07 * cz * flare - tz * 0.5)], ts)
    steel = S.cs(STEEL)
    tube(p, [(0.24, 0, 0.06), (0.24, 0, 0.12)], 0.008, steel, n=4, ref=X)
    hook(p, (0.1, 0, 0.0), 0.3, steel, roll=180)


@item("lures", "weedless_spoon")
def weedless_spoon(p, S):
    bl = S.strip(0, 0, 32, 48)
    v0 = len(p.v)
    rings = []
    for i in range(9):
        t = i / 8.0
        w = 0.125 * (math.sin(math.pi * t) ** 0.6) * (1.15 - 0.45 * t) + 0.003
        rings.append((-0.32 + 0.64 * t, w, 0.008, 0.035 * math.sin(math.pi * t)))
    xl(p, rings, bl, n=8)
    xform(p, v0, rot("X", 90))
    bl.fill(GOLD)
    reg, A, C = grid(bl)
    reg *= (0.82 + 0.3 * (np.sin(C * 55) * np.sin(A * 40) > 0.2))[..., None]     # hammered finish
    steel = S.cs(STEEL)
    tube(p, [(0.33, 0, 0.0), (0.37, 0.025, 0.0), (0.41, 0, 0.0), (0.37, -0.025, 0.0), (0.33, 0, 0.0)], 0.007, steel, n=4, ref=Z)
    hook(p, (-0.02, 0, 0.03), 0.26, steel, roll=180)
    tube(p, [(0.18, 0, 0.02), (0.0, 0, 0.12), (-0.2, 0, 0.19)], 0.005, steel, n=4)


@item("lures", "spinnerbait")
def spinnerbait(p, S):
    steel = S.cs(STEEL)
    tube(p, [(-0.14, 0, 0.30), (0.12, 0, 0.17), (0.30, 0, 0.05), (0.33, 0, 0.02), (0.30, 0, -0.01), (0.08, 0, -0.15)], 0.008, steel, n=4)
    head = xl(p, [(0.13, 0.012, 0.012, -0.12), (0.08, 0.05, 0.045, -0.15), (-0.02, 0.055, 0.05, -0.16), (-0.08, 0.035, 0.035, -0.16)],
              S.strip(0, 0, 32, 16))
    head.fill(WHITE)
    for a in (0.22, 0.78):
        dot(head, a, 0.04, 3.0, 2.5, (0.9, 0.2, 0.15))
        dot(head, a, 0.04, 1.4, 1.2, BLACK)
    sk = xl(p, [(-0.07, 0.035, 0.035, -0.16), (-0.2, 0.09, 0.085, -0.16), (-0.42, 0.10, 0.09, -0.17), (-0.56, 0.045, 0.04, -0.17)],
            S.strip(0, 16, 32, 32), n=10)
    sk.fill(WHITE)
    streaks(sk, 0.18)
    for a0 in (0.1, 0.35, 0.6, 0.85):
        sk.fill((0.72, 0.88, 0.18), a0, a0 + 0.09)
    hook(p, (-0.02, 0, -0.16), 0.42, steel, roll=180)
    bw, bc = S.strip(32, 0, 32, 24), S.strip(32, 24, 32, 16)
    v0 = blade(p, 0.32, 0.10, bw)
    bw.fill(GOLD)
    bw.shade(lambda A, C: 0.8 + 0.35 * np.cos(C * 50.0) ** 2)
    xform(p, v0, rot("Y", 12), (-0.30, 0, 0.27))
    v0 = blade(p, 0.15, 0.11, bc)
    bc.fill((0.86, 0.87, 0.88))
    xform(p, v0, rot("Y", 50), (0.02, 0, 0.14))
    ball(p, (-0.13, 0, 0.30), 0.02, S.cs((0.8, 0.15, 0.12)))


@item("lures", "hollow_frog", 128)
def hollow_frog(p, S):
    st = xl(p, [(0.34, 0.02, 0.03, 0.0), (0.26, 0.06, 0.09, 0.0), (0.10, 0.085, 0.16, 0.005), (-0.08, 0.09, 0.175, 0.005),
                (-0.22, 0.07, 0.13, 0.0), (-0.28, 0.03, 0.06, 0.0)], S.strip(0, 0, 64, 80), n=12, e=0.85)
    reg, A, C = grid(st)
    V = np.cos(2 * np.pi * A)
    t = np.clip((-V - 0.15) / 0.3, 0, 1)[..., None]
    reg[:] = np.array((0.30, 0.52, 0.16)) * (1 - t) + np.array((0.95, 0.92, 0.66)) * t
    rng = np.random.default_rng(3)
    n = np.kron(rng.random((27, 22)), np.ones((3, 3)))[:reg.shape[0], :reg.shape[1]]
    blend(reg, (0.10, 0.20, 0.08), (n < 0.22) & (V > 0.0))
    for a in (0.12, 0.88):
        blend(reg, (0.78, 0.74, 0.28), np.abs(A - a) < 0.018)
    for s in (-1, 1):
        eb = ball(p, (0.22, s * 0.065, 0.065), 0.036, S.strip(0, 80, 16, 16))
        leg = tube(p, [(-0.25, s * 0.07, 0), (-0.42, s * 0.12, -0.01), (-0.62, s * 0.2, -0.03), (-0.74, s * 0.24, -0.04)],
                   [0.04, 0.05, 0.04, 0.012], S.strip(16, 80, 32, 24), n=6, ref=Z)
    eb.fill((0.86, 0.78, 0.2))
    eb.fill(BLACK, 0, 1, 0.235, None)
    leg.fill((0.30, 0.52, 0.16))
    streaks(leg, 0.3)
    for a0 in (0.1, 0.45, 0.8):
        leg.fill((0.9, 0.86, 0.4), a0, a0 + 0.08)
    steel = S.cs(STEEL)
    for s in (-1, 1):
        hook(p, (0.0, s * 0.03, 0.07), 0.22, steel, roll=180)
    tube(p, [(0.33, 0, 0), (0.39, 0, 0)], 0.008, steel, n=4)


@item("lures", "nightcrawlers")
def nightcrawlers(p, S):
    st = S.strip(0, 0, 32, 60)

    def worm(off, turn, lift):
        pts, rad = [], []
        for i in range(17):
            t = i / 16.0
            a = turn * (t - 0.5) * 3.4
            pts.append((off[0] + 0.5 * (t - 0.5) * 2 * 0.55 + 0.05 * math.sin(a * 2), off[1] + 0.13 * math.sin(a), lift + 0.02 * math.sin(t * 9)))
            rad.append(0.036 * (0.35 + 0.65 * math.sin(math.pi * min(1.0, 0.08 + t * 0.92)) ** 0.5))
        p.loft([R(c, r) for c, r in zip(pts, rad)], n=7, ref=Z, strip=st)

    worm((0.0, 0.05), 1.0, 0.0)
    worm((0.03, -0.06), -1.2, 0.03)
    st.fill((0.60, 0.33, 0.30))
    ribs(st, 2, 0.84)
    k = st.keys[0] + (st.keys[-1] - st.keys[0]) * 0.62
    st.fill((0.80, 0.55, 0.47), 0, 1, k, k + (st.keys[-1] - st.keys[0]) * 0.12)
    st.shade(lambda A, C: 0.85 + 0.3 * np.exp(-(A / 0.15) ** 2) + 0.3 * np.exp(-((A - 1) / 0.15) ** 2))


# ---------------------------------------------------------------- rods and reels

def rod(blank, wrap, casting):
    def fn(p, S):
        cork, seat, steel = S.cs(CORK), S.cs(BLACK), S.cs(STEEL)
        bs = S.strip(0, 0, 16, 56)
        xl(p, [(-0.70, 0.022, 0.022), (-0.69, 0.03, 0.03), (-0.50, 0.028, 0.028)], cork)
        xl(p, [(-0.50, 0.026, 0.026), (-0.36, 0.026, 0.026)], seat)
        xl(p, [(-0.36, 0.028, 0.028), (-0.26, 0.02, 0.02)], cork)
        st = xl(p, [(-0.26, 0.014, 0.014), (0.2, 0.009, 0.009), (0.70, 0.004, 0.004)], bs, n=6)
        st.fill(blank)
        st.fill(wrap, 0, 1, -0.26, -0.20)
        side = 1 if casting else -1
        guides = [(-0.05, 0.03), (0.15, 0.024), (0.32, 0.02), (0.46, 0.017), (0.58, 0.014), (0.69, 0.011)]
        if not casting:
            guides[0] = (-0.05, 0.055)
            guides[1] = (0.15, 0.04)
        for gx, g in guides:
            st.fill(wrap, 0, 1, gx - 0.012, gx + 0.012)
            ring = [(gx, 0.012 * math.cos(a), side * (0.01 + g * 0.5) + 0.5 * g * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 9)]
            tube(p, ring, 0.004, steel, n=4, ref=X)
            tube(p, [(gx, 0, side * 0.006), (gx, 0, side * 0.012)], 0.004, steel, n=4, ref=X)
        if casting:
            p.box((-0.44, 0, -0.045), (0.02, 0.014, 0.05), {}, uv=seat.uv(0.5, 0.5))          # trigger
        p.box((-0.43, 0, side * 0.032), (0.09, 0.016, 0.012), {}, uv=steel.uv(0.5, 0.5))      # reel foot clamp
    return fn


for _id, _blank, _wrap, _cast in (("ultralight_spinning", (0.55, 0.68, 0.78), (0.20, 0.30, 0.50), False),
                                  ("ml_spinning", (0.20, 0.36, 0.22), (0.80, 0.66, 0.26), False),
                                  ("medium_spinning", (0.12, 0.12, 0.13), (0.72, 0.16, 0.13), False),
                                  ("mh_baitcaster", (0.22, 0.22, 0.25), (0.82, 0.64, 0.24), True),
                                  ("heavy_baitcaster", (0.38, 0.10, 0.10), (0.10, 0.10, 0.10), True)):
    item("rods", _id)(rod(_blank, _wrap, _cast))


def spinning_reel(body_col, accent):
    def fn(p, S):
        body, acc, steel, line, dark = S.cs(body_col), S.cs(accent), S.cs(STEEL), S.cs((0.90, 0.92, 0.80)), S.cs(BLACK)
        p.box((-0.02, 0, 0.30), (0.26, 0.04, 0.025), {}, uv=body.uv(0.5, 0.5))                 # foot
        tube(p, [(-0.02, 0, 0.29), (-0.03, 0, 0.14)], [0.022, 0.03], body, n=6, ref=X)         # stem
        xl(p, [(-0.20, 0.05, 0.04), (-0.14, 0.11, 0.06), (-0.02, 0.13, 0.065), (0.06, 0.10, 0.06)], body, n=10, e=0.8)
        xl(p, [(0.06, 0.11, 0.11), (0.10, 0.125, 0.125), (0.12, 0.10, 0.10)], acc, n=12)       # rotor
        sp = xl(p, [(0.12, 0.085, 0.085), (0.13, 0.11, 0.11), (0.145, 0.085, 0.085), (0.27, 0.085, 0.085), (0.285, 0.115, 0.115),
                    (0.30, 0.10, 0.10)], S.strip(0, 0, 32, 32), n=12)
        sp.fill((0.90, 0.92, 0.80))
        ribs(sp, 2, 0.9)
        sp.fill(accent, 0, 1, None, 0.146)
        sp.fill(accent, 0, 1, 0.268, None)
        ball(p, (0.31, 0, 0), 0.035, steel)                                                    # drag knob
        arc = [(0.10, 0.12 * math.cos(a), 0.12 * math.sin(a)) for a in np.linspace(-0.3, math.pi + 0.3, 7)]
        arc = [(0.10 + 0.19 * math.sin(i / 6.0 * math.pi), y, z) for i, (x, y, z) in enumerate(arc)]
        tube(p, arc, 0.006, steel, n=4, ref=X)                                                 # bail
        tube(p, [(-0.06, 0.06, 0.0), (-0.06, 0.13, 0.0), (-0.10, 0.15, -0.12)], 0.012, steel, n=5, ref=Z)
        xl(p, [(-0.14, 0.02, 0.02, -0.12, 0.16), (-0.10, 0.032, 0.022, -0.12, 0.16), (-0.06, 0.02, 0.02, -0.12, 0.16)], dark)
    return fn


def baitcast_reel(body_col, accent):
    def fn(p, S):
        body, acc, steel, dark = S.cs(body_col), S.cs(accent), S.cs(STEEL), S.cs(BLACK)
        p.box((0, 0, -0.10), (0.24, 0.05, 0.02), {}, uv=steel.uv(0.5, 0.5))                    # foot
        yl = lambda rings, st, n=10, e=0.75: p.loft([R((x, y, z), rx, rz) for y, rx, rz, x, z in rings], n=n, axis=Y, ref=X, e=e, strip=st)
        yl([(-0.13, 0.05, 0.05, 0, 0), (-0.11, 0.10, 0.085, 0, 0), (-0.06, 0.11, 0.09, 0, 0)], body)   # left side plate
        yl([(0.06, 0.11, 0.09, 0, 0), (0.11, 0.10, 0.085, 0, 0), (0.13, 0.05, 0.05, 0, 0)], body)      # right side plate
        sp = yl([(-0.06, 0.07, 0.07, 0, 0), (0.06, 0.07, 0.07, 0, 0)], S.strip(0, 0, 32, 16), n=12, e=1.0)
        sp.fill((0.90, 0.92, 0.80))
        ribs(sp, 2, 0.9)
        p.box((0.095, 0, 0.0), (0.03, 0.12, 0.10), {}, uv=acc.uv(0.5, 0.5))                    # front frame and line guide
        p.box((0.10, 0, 0.055), (0.02, 0.13, 0.012), {}, uv=steel.uv(0.5, 0.5))
        p.box((-0.07, 0, 0.075), (0.07, 0.11, 0.02), {}, uv=acc.uv(0.5, 0.5))                  # thumb bar
        yl([(0.13, 0.045, 0.045, 0, 0), (0.15, 0.06, 0.06, 0, 0), (0.16, 0.02, 0.02, 0, 0)], steel, n=10, e=1.0)   # star drag
        p.box((0, 0.175, 0), (0.24, 0.012, 0.03), {}, uv=steel.uv(0.5, 0.5))                   # handle arm
        for s in (-1, 1):
            yl([(0.18, 0.02, 0.02, s * 0.105, 0), (0.20, 0.035, 0.03, s * 0.105, 0), (0.25, 0.03, 0.026, s * 0.105, 0),
                (0.26, 0.012, 0.012, s * 0.105, 0)], dark, n=8, e=0.8)
    return fn


item("reels", "basic_spinning")(spinning_reel((0.36, 0.37, 0.40), (0.14, 0.14, 0.15)))
item("reels", "smooth_spinning")(spinning_reel((0.16, 0.26, 0.48), (0.80, 0.81, 0.83)))
item("reels", "basic_baitcast")(baitcast_reel((0.13, 0.13, 0.14), (0.72, 0.16, 0.13)))
item("reels", "highspeed_baitcast")(baitcast_reel((0.80, 0.63, 0.24), (0.12, 0.12, 0.13)))


# ---------------------------------------------------------------- camp gear

@item("gear", "tent", 128)
def tent(p, S):
    L, Wd, Hh = 1.05, 0.78, 1.15
    slope = S.strip(0, 0, 64, 64)
    front = S.strip(64, 0, 64, 64)
    for s in (-1, 1):
        pts = [(-L, s * Wd, 0), (L, s * Wd, 0), (L, 0, Hh), (-L, 0, Hh)]
        quad(p, pts if s < 0 else list(reversed(pts)), slope, ((0, 0), (1, 0), (1, 1), (0, 1)) if s < 0 else ((0, 1), (1, 1), (1, 0), (0, 0)))
    ids = [p._add(q, {}) for q in ((L, -Wd, 0), (L, Wd, 0), (L, 0, Hh))]
    p._face(ids, 0, [front.uv(0, 0), front.uv(1, 0), front.uv(0.5, 1)])
    ids = [p._add(q, {}) for q in ((-L, Wd, 0), (-L, -Wd, 0), (-L, 0, Hh))]
    p._face(ids, 0, [slope.uv(0, 0), slope.uv(1, 0), slope.uv(0.5, 1)])
    quad(p, [(-L, -Wd, 0.01), (-L, Wd, 0.01), (L, Wd, 0.01), (L, -Wd, 0.01)], S.cs((0.25, 0.27, 0.24)))
    green = (0.30, 0.44, 0.27)
    slope.fill(green)
    for a in (0.25, 0.5, 0.75):
        slope.vline(a, k=0.82)
    slope.hline(0.96, 0, 1, k=0.7, w=3)
    slope.shade(lambda A, C: 0.86 + 0.14 * C)
    front.fill(mul(green, 0.9))
    reg, A, C = grid(front)
    door = (np.abs(A - 0.5) < 0.24 * (1 - C / 0.8)) & (C < 0.8)
    blend(reg, (0.10, 0.12, 0.10), door)
    blend(reg, mul(green, 0.6), (np.abs(np.abs(A - 0.5) - 0.24 * (1 - C / 0.8)) < 0.02) & (C < 0.8))
    wood = S.cs((0.55, 0.42, 0.26))
    for x in (-L - 0.02, L + 0.02):
        tube(p, [(x, 0, 0), (x, 0, Hh + 0.08)], 0.022, wood, n=5, ref=X)
    rope = S.cs((0.85, 0.80, 0.62))
    for x, dx in ((-L - 0.02, -0.5), (L + 0.02, 0.5)):
        tube(p, [(x, 0, Hh + 0.05), (x + dx, 0, 0)], 0.008, rope, n=4)
    S.t.noise(0.06, 2)


@item("gear", "sleeping_bag")
def sleeping_bag(p, S):
    st = xl(p, [(-0.34, 0.10, 0.10), (-0.33, 0.17, 0.17), (0.33, 0.17, 0.17), (0.34, 0.10, 0.10)], S.strip(0, 0, 64, 48), n=14)
    st.fill((0.17, 0.32, 0.56))
    ribs(st, 6, 0.86)
    st.fill((0.86, 0.50, 0.20), 0, 1, None, -0.332)
    st.fill((0.86, 0.50, 0.20), 0, 1, 0.332, None)
    for c in (-0.17, 0.17):
        st.fill(BLACK, 0, 1, c - 0.02, c + 0.02)
        st.px(0.25, c, -3, -2, 6, 4, STEEL)
    st.shade(lambda A, C: 0.85 + 0.2 * np.exp(-(A / 0.2) ** 2) + 0.2 * np.exp(-((A - 1) / 0.2) ** 2))
    S.t.noise(0.05, 2)


@item("gear", "cooler")
def cooler(p, S):
    red, white, grey = S.cs((0.74, 0.15, 0.12)), S.cs(WHITE), S.cs((0.55, 0.56, 0.58))
    p.box((0, 0, 0.17), (0.62, 0.36, 0.34), {}, uv=red.uv(0.5, 0.5))
    p.box((0, 0, 0.375), (0.65, 0.39, 0.07), {}, uv=white.uv(0.5, 0.5))
    p.box((0, 0, 0.26), (0.626, 0.366, 0.03), {}, uv=white.uv(0.5, 0.5))
    p.box((0, -0.185, 0.33), (0.07, 0.02, 0.07), {}, uv=grey.uv(0.5, 0.5))
    for s in (-1, 1):
        p.box((s * 0.32, 0, 0.25), (0.03, 0.14, 0.03), {}, uv=grey.uv(0.5, 0.5))
        p.box((s * 0.25, 0.13, -0.005), (0.06, 0.05, 0.02), {}, uv=grey.uv(0.5, 0.5))
        p.box((s * 0.25, -0.13, -0.005), (0.06, 0.05, 0.02), {}, uv=grey.uv(0.5, 0.5))
    tube(p, [(-0.2, 0, 0.41), (-0.18, 0, 0.47), (0.18, 0, 0.47), (0.2, 0, 0.41)], 0.014, grey, n=5)


@item("gear", "headlamp")
def headlamp(p, S):
    band = p.loft([R((0, 0, -0.02), 0.10, 0.08), R((0, 0, 0.02), 0.10, 0.08)], n=16, axis=Z, ref=(-1, 0, 0), strip=S.strip(0, 0, 64, 8), caps=(False, False))
    band.fill((0.16, 0.17, 0.19))
    reg, A, C = grid(band)
    xs, ys = band._grids()
    blend(reg, (0.92, 0.48, 0.12), np.broadcast_to(np.abs(((xs + (ys - band.y0)) % 8) - 4) < 1.0, reg.shape[:2]))
    dark, lens, steel = S.cs((0.20, 0.21, 0.23)), S.cs((1.0, 0.96, 0.72)), S.cs(STEEL)
    p.box((0.115, 0, 0.0), (0.05, 0.075, 0.055), {}, uv=dark.uv(0.5, 0.5))
    xl(p, [(0.135, 0.024, 0.024), (0.155, 0.028, 0.028)], steel, n=10)
    xl(p, [(0.155, 0.022, 0.022), (0.16, 0.02, 0.02)], lens, n=10)
    p.box((0.115, 0, 0.034), (0.02, 0.02, 0.012), {}, uv=S.cs((0.85, 0.2, 0.15)).uv(0.5, 0.5))
    tube(p, [(0.10, 0, 0.02), (0.06, 0, 0.09), (-0.04, 0, 0.11), (-0.10, 0, 0.02)], [0.012, 0.012, 0.012, 0.012], dark, n=4)


@item("gear", "cook_kit")
def cook_kit(p, S):
    alu, black, blue = S.cs((0.68, 0.69, 0.70)), S.cs((0.12, 0.12, 0.13)), S.cs((0.16, 0.30, 0.56))
    v0 = len(p.v)
    zloft(p, [(0.0, 0.17, 0.17), (0.20, 0.18, 0.18), (0.20, 0.165, 0.165), (0.02, 0.16, 0.16)], alu, n=14)
    tube(p, [(0, -0.18, 0.18), (0, -0.13, 0.33), (0, 0.13, 0.33), (0, 0.18, 0.18)], 0.008, S.cs(STEEL), n=4, ref=X)
    xform(p, v0, None, (-0.12, 0.05, 0))
    v0 = len(p.v)
    zloft(p, [(0.0, 0.15, 0.15), (0.05, 0.17, 0.17), (0.05, 0.158, 0.158), (0.012, 0.145, 0.145)], black, n=14)
    p.box((0.27, 0, 0.045), (0.22, 0.03, 0.014), {}, uv=black.uv(0.5, 0.5))
    xform(p, v0, rot("Z", -25), (0.22, -0.17, 0))
    v0 = len(p.v)
    mug = zloft(p, [(0.0, 0.055, 0.055), (0.11, 0.06, 0.06), (0.11, 0.052, 0.052), (0.01, 0.05, 0.05)], S.strip(0, 0, 32, 24), n=10)
    mug.fill((0.16, 0.30, 0.56))
    flakes(mug, WHITE, 40)
    mug.fill(WHITE, 0, 1, 0.105, None)
    tube(p, [(0.055, 0, 0.09), (0.10, 0, 0.08), (0.10, 0, 0.04), (0.055, 0, 0.03)], 0.008, blue, n=4)
    xform(p, v0, None, (0.22, 0.2, 0))


@item("gear", "depth_finder", 128)
def depth_finder(p, S):
    dark, grey, btn = S.cs((0.16, 0.17, 0.19)), S.cs((0.34, 0.35, 0.38)), S.cs((0.75, 0.76, 0.78))
    p.box((0, 0, 0.19), (0.09, 0.30, 0.20), {}, uv=dark.uv(0.5, 0.5))
    scr = S.strip(0, 0, 96, 64)
    quad(p, [(0.047, 0.13, 0.11), (0.047, -0.07, 0.11), (0.047, -0.07, 0.27), (0.047, 0.13, 0.27)], scr)
    reg, A, C = grid(scr)
    reg[:] = (0.06, 0.16, 0.34)
    bottom = 0.25 + 0.10 * np.sin(A * 7.0) + 0.05 * np.sin(A * 19.0)
    blend(reg, (0.62, 0.36, 0.14), C < bottom)
    blend(reg, (0.95, 0.80, 0.22), np.abs(C - bottom) < 0.03)
    for cx, cy in ((0.3, 0.62), (0.55, 0.5), (0.72, 0.7)):
        arc = np.abs(C - (cy - 6.0 * (A - cx) ** 2)) < 0.03
        blend(reg, (0.98, 0.86, 0.3), arc & (np.abs(A - cx) < 0.09))
    scr.fill((0.9, 0.95, 1.0), 0.04, 0.2, 0.82, 0.94)
    scr.fill((0.06, 0.16, 0.34), 0.07, 0.17, 0.85, 0.91)
    for i in range(4):
        p.box((0.047, -0.115, 0.13 + i * 0.04), (0.012, 0.03, 0.022), {}, uv=btn.uv(0.5, 0.5))
    p.box((0, 0, 0.01), (0.16, 0.22, 0.02), {}, uv=grey.uv(0.5, 0.5))                          # gimbal bracket
    for s in (-1, 1):
        p.box((0, s * 0.16, 0.10), (0.04, 0.015, 0.2), {}, uv=grey.uv(0.5, 0.5))
        ball(p, (0, s * 0.175, 0.19), 0.025, dark)
    p.box((0, 0, 0.05), (0.05, 0.32, 0.015), {}, uv=grey.uv(0.5, 0.5))


@item("gear", "wire_leader")
def wire_leader(p, S):
    steel, brass = S.cs((0.62, 0.63, 0.65)), S.cs(BRASS)
    pts = [(0.16 * math.cos(a), 0.16 * math.sin(a), 0.012 * a) for a in np.linspace(0.4, 4 * math.pi - 0.4, 40)]
    tube(p, pts, 0.006, steel, n=4, ref=Z)
    a, b = Vector(pts[0]), Vector(pts[-1])
    for q, d in ((a, Vector((0.9, -0.4, 0)).normalized()), (b, Vector((0.9, 0.4, 0)).normalized())):
        tube(p, [q, q + d * 0.05], 0.006, steel, n=4, ref=Z)
        tube(p, [q + d * 0.05, q + d * 0.07, q + d * 0.11, q + d * 0.13], [0.008, 0.016, 0.016, 0.008], brass, n=6, ref=Z)
        c = q + d * 0.17
        n_ = Vector((-d.y, d.x, 0))
        loop = [c + d * 0.04 * math.cos(t) + n_ * 0.025 * math.sin(t) for t in np.linspace(math.pi, 3 * math.pi, 9)]
        tube(p, loop, 0.005, steel, n=4, ref=Z)


# ---------------------------------------------------------------- food and line

@item("food", "sandwich")
def sandwich(p, S):
    def slab(z0, z1, r, strip, e=0.45, wav=0.0):
        rings = [R((0, 0, z0), r, r), R((0, 0, z1), r, r)]
        if wav:
            for rr in rings:
                rr["mod"] = lambda q, a, w=wav: Vector((q.x * (1 + 0.06 * math.sin(a * 9)), q.y * (1 + 0.06 * math.sin(a * 9)), q.z + w * math.sin(a * 7)))
        return p.loft(rings, n=16, axis=Z, ref=(-1, 0, 0), e=e, strip=strip)

    crumb, crust = (0.93, 0.86, 0.68), (0.62, 0.42, 0.20)
    for i, (z0, z1) in enumerate(((0.0, 0.07), (0.17, 0.25))):
        st = slab(z0, z1, 0.30, S.strip(0, i * 12, 64, 12))
        st.fill(crust)
        st.fill(crumb, 0, 1, None, z0 + 0.008)
        st.fill(crumb, 0, 1, z1 - 0.008, None)
    lt = slab(0.072, 0.09, 0.33, S.strip(0, 24, 64, 6), e=0.6, wav=0.012)
    lt.fill((0.42, 0.66, 0.22))
    streaks(lt, 0.2)
    slab(0.09, 0.115, 0.31, S.cs((0.90, 0.56, 0.52)), e=0.6)
    v0 = len(p.v)
    slab(0.115, 0.13, 0.30, S.cs((0.96, 0.78, 0.22)), e=0.45)
    xform(p, v0, rot("Z", 45))
    slab(0.13, 0.168, 0.27, S.cs((0.80, 0.20, 0.14)), e=0.8)


@item("food", "trail_mix")
def trail_mix(p, S):
    st = zloft(p, [(0.0, 0.07, 0.17), (0.03, 0.085, 0.19), (0.25, 0.07, 0.185), (0.40, 0.012, 0.18), (0.45, 0.006, 0.18)],
               S.strip(0, 0, 64, 56), n=12, e=0.7)
    st.fill((0.72, 0.58, 0.38))
    st.fill((0.55, 0.42, 0.26), 0, 1, 0.40, None)
    st.fill((0.90, 0.88, 0.78), 0.30, 0.70, 0.05, 0.24)                    # window on the front
    rng = np.random.default_rng(8)
    cols = [(0.45, 0.28, 0.14), (0.86, 0.68, 0.28), (0.70, 0.16, 0.14), (0.28, 0.48, 0.18), (0.25, 0.15, 0.08), (0.93, 0.88, 0.70)]
    for _ in range(70):
        st.px(0.31 + 0.36 * rng.random(), 0.055 + 0.17 * rng.random(), 0, 0, 2, 2, cols[rng.integers(0, len(cols))])
    st.fill((0.30, 0.42, 0.22), 0.26, 0.74, 0.27, 0.35)                    # label
    st.fill((0.93, 0.88, 0.70), 0.32, 0.68, 0.295, 0.325)
    S.t.noise(0.05, 2)


@item("food", "canned_stew")
def canned_stew(p, S):
    st = zloft(p, [(0.0, 0.165, 0.165), (0.012, 0.175, 0.175), (0.024, 0.168, 0.168), (0.40, 0.168, 0.168), (0.412, 0.175, 0.175),
                   (0.424, 0.165, 0.165)], S.strip(0, 0, 64, 56), n=16)
    st.fill(STEEL)
    st.fill((0.60, 0.16, 0.10), 0, 1, 0.03, 0.39)
    st.fill((0.93, 0.87, 0.66), 0, 1, 0.26, 0.34)
    st.fill((0.93, 0.87, 0.66), 0.34, 0.66, 0.07, 0.24)
    bowl = ["..CCCCCC..", ".CBOBGBOC.", "WWWWWWWWWW", ".WWWWWWWW.", "..WWWWWW.."]
    st.bitmap(0.5, 0.155, bowl, {"C": (0.45, 0.25, 0.1), "B": (0.42, 0.22, 0.1), "O": (0.9, 0.5, 0.15), "G": (0.35, 0.55, 0.2), "W": (0.3, 0.3, 0.34)})
    st.fill((0.60, 0.16, 0.10), 0.38, 0.62, 0.29, 0.31)
    st.shade(lambda A, C: 0.85 + 0.25 * np.exp(-((A - 0.42) / 0.08) ** 2))


@item("lines", "spool")
def spool(p, S):
    rings = [(-0.10, 0.10, 0.10), (-0.095, 0.21, 0.21), (-0.075, 0.21, 0.21), (-0.07, 0.15, 0.15), (0.07, 0.15, 0.15),
             (0.075, 0.21, 0.21), (0.095, 0.21, 0.21), (0.10, 0.10, 0.10)]
    st = p.loft([R((0, y, 0), r1, r2) for y, r1, r2 in rings], n=18, axis=Y, ref=X, strip=S.strip(0, 0, 64, 56))
    st.fill((0.80, 0.80, 0.80))
    st.fill((0.97, 0.97, 0.97), 0, 1, -0.07, 0.07)       # the line itself, left pale so the game can tint it
    reg = st.tex.a[st.y0:st.y0 + st.h, st.x0:st.x0 + st.w]
    y0, y1 = int(round(st.Y(-0.07))) - st.y0, int(round(st.Y(0.07))) - st.y0
    reg[y0:y1:2] *= 0.90
    st.fill((0.62, 0.62, 0.62), 0, 1, None, -0.097)
    st.fill((0.62, 0.62, 0.62), 0, 1, 0.097, None)


# ---------------------------------------------------------------- run

def main(only=None):
    mode = bpy.context.mode
    active = bpy.context.view_layer.objects.active
    if mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    coll = collection("Items_tmp")
    done, failed = [], []
    for cat, name, fn, n, base in ITEMS:
        if only and only not in (cat, name):
            continue
        try:
            S = Sheet(n, base)
            p = Part(name)
            fn(p, S)
            lo = Vector([min(v[i] for v in p.v) for i in range(3)])
            hi = Vector([max(v[i] for v in p.v) for i in range(3)])
            c = (lo + hi) / 2
            p.v = [v - c for v in p.v]
            img = S.t.image()
            p.mats = [material("item_mat", image=img, rough=0.75)]
            ob = p.build(None, coll)
            os.makedirs(os.path.join(OUT, cat), exist_ok=True)
            export([ob], os.path.join(OUT, cat, name + ".glb"))
            me = ob.data
            bpy.data.objects.remove(ob, do_unlink=True)
            bpy.data.meshes.remove(me)
            bpy.data.images.remove(img)
            done.append(cat + "/" + name)
        except Exception:
            import traceback
            failed.append((cat + "/" + name, traceback.format_exc()[-600:]))
    mat = bpy.data.materials.get("item_mat")
    if mat:
        bpy.data.materials.remove(mat)
    bpy.context.scene.collection.children.unlink(coll)
    bpy.data.collections.remove(coll)
    bpy.ops.object.select_all(action="DESELECT")
    if active:
        active.select_set(True)
        bpy.context.view_layer.objects.active = active
        if mode == "POSE":
            bpy.ops.object.mode_set(mode="POSE")
    return done, failed


if globals().get("RUN", False):
    RESULT = main(globals().get("ONLY"))
