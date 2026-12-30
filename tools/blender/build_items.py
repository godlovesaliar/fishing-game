"""Builds the small item models the menus render pictures from, and exports one
.glb per item to assets/models/items/<category>/<id>.glb (<id> = the .tres name in data/).

Run inside Blender; it borrows build_angler.py's mesh and texture helpers and removes
what it made from the open scene when it is done. Every model has a centred origin,
its long axis and its front along +X, and one small painted texture.

    exec(open(".../build_items.py").read(), {"RUN": True})                 # everything
    exec(open(".../build_items.py").read(), {"RUN": True, "ONLY": "food"}) # one category or id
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


# Fish (species, shiners, mumpers, crayfish) are built by build_fish.py.


# Lures and baits are built by build_lures.py.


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


@item("gear", "heavy_leader")
def heavy_leader(p, S):
    """A straight length of thick coated wire, a big swivel at one end and a snap at the other."""
    wire, steel = S.cs((0.16, 0.15, 0.13)), S.cs(STEEL)
    tube(p, [(-0.40, 0, 0), (-0.13, 0, 0.012), (0.13, 0, -0.012), (0.40, 0, 0)], 0.012, wire, n=5)
    for x, d in ((-0.40, -1.0), (0.40, 1.0)):
        tube(p, [(x - d * 0.05, 0, 0), (x + d * 0.02, 0, 0)], 0.022, S.cs(BRASS), n=6)              # crimped sleeve
        tube(p, [(x + d * 0.02, 0, 0), (x + d * 0.04, 0, 0), (x + d * 0.09, 0, 0), (x + d * 0.11, 0, 0)], [0.012, 0.028, 0.028, 0.012], steel, n=7)
        loop = [(x + d * (0.155 + 0.045 * math.cos(t)), 0, 0.032 * math.sin(t)) for t in np.linspace(math.pi, 3 * math.pi, 10)]
        tube(p, loop, 0.008, steel, n=4)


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
