"""Builds the Mass Bass angler in Blender and exports it for the game.

Run inside Blender (Scripting tab, or exec() it), or headless with the `bpy` module:

    python3 tools/blender/build_angler.py            # every body type
    python3 tools/blender/build_angler.py m_normal   # just one
    python3 tools/blender/build_angler.py owners     # the bait shop owners' heads (face_<name>.glb)

The figure is the MakeHuman base mesh (CC0, tools/blender/makehuman/), shaped into six
body types and posed onto the Mixamo Y Bot skeleton the game animates (angler_core.py).
Everything the angler wears is then measured off that body: each garment is a smooth
skin lofted over the body's own cross-sections (see Tube and HeadField), a set margin
outside it, so clothes fit every body type and never have a hand-typed shape to go
stale. Hems, collars, cuffs and brims are rolled edges, not cut-off tubes.

It writes, into assets/models/angler/:

    angler_<body>.glb    one per body type (m_normal, m_thin, m_heavy, f_normal, ...),
                         every part skinned to the Mixamo bones
    tex/<texture>.png    the textures, shared by all six

(rod.glb in that folder came from the earlier version of this script and is left alone.)

Each part is its own mesh named <Slot>_<Variant> (Hair_Bun, Top_Flannel, Bottom_Waders,
Hat_Beanie, Beard_Goatee, Body_Head ...; Hair_<Style>_Hat is that hair pressed flat
to go under any hat) so the game can swap one slot at a time (the
Create an Angler screen, scripts/ui/angler_editor.gd). The game keeps the Y Bot's
skeleton and re-binds these meshes to it, which is why every Mixamo animation keeps
working (scripts/iso/angler_model.gd).

Colours: textures are painted in light neutral tones and the game multiplies them by
the colour picked in the editor. A texture's alpha says where: TINT (0.6) takes the
colour, FIXED (1.0) keeps its own (buttons, buckles, the cap logo, eyes), and 0 is cut
away (necklines, armholes, hairlines). Materials are named angler_<texture>[_suffix];
the suffix picks the game's shader: _lin skin, _cut hair and beards, _soft stubble and
brows, none for cloth.

To add a garment: write another build_<thing>(B) that returns a Part, add it to PARTS
at the bottom, add it to scripts/iso/angler_look.gd, and run the script again.
"""
import bpy, json, math, os, sys
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else os.getcwd()
ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import angler_core as core

OUT = os.path.join(ROOT, "assets", "models", "angler")
YBOT = os.path.join(ROOT, "assets", "animations", "_Basic Locomotion Pack", "Y Bot.fbx")
P = "mixamorig:"
TAU = 2 * math.pi
FRONT = 0.75        # `a` of the front centre line on anything wrapped round the body or head

SKIN = (0.87, 0.67, 0.54)
NEUTRAL = (0.90, 0.90, 0.88)      # cloth is painted light; the game tints it
HAIR_GREY = (0.80, 0.78, 0.76)
CREAM = (0.92, 0.89, 0.80)
STEEL = (0.62, 0.62, 0.60)
BRASS = (0.78, 0.62, 0.30)
STITCH = (0.86, 0.62, 0.30)
BOOT = (0.36, 0.27, 0.19)
DARK = (0.15, 0.15, 0.14)

TINT, FIXED, CUT = 0.6, 1.0, 0.0    # texture alpha: takes the outfit colour / keeps its own / cut away


def mul(c, k):
    return tuple(min(1.0, v * k) for v in c)


def ss(a, b, x):
    """Smoothstep: 0 at a, 1 at b (either way round). Floats or numpy arrays."""
    t = np.clip((np.asarray(x, dtype=np.float64) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def gs(x, c, s):
    """A soft bump: 1 at c, falling off over s."""
    return np.exp(-((np.asarray(x, dtype=np.float64) - c) / s) ** 2)


def wrap(a):
    """Signed distance round a loop whose length is 1 (-0.5 .. 0.5)."""
    return (np.asarray(a, dtype=np.float64) + 0.5) % 1.0 - 0.5


def blur1(a, sigma, axis, loop=False):
    """Gaussian blur along one axis of an array (loop: the axis wraps round)."""
    if sigma <= 0:
        return a
    r = max(1, int(math.ceil(sigma * 3)))
    k = np.exp(-(np.arange(-r, r + 1) / sigma) ** 2 / 2.0)
    k /= k.sum()
    pad = [(0, 0)] * a.ndim
    pad[axis] = (r, r)
    q = np.pad(a, pad, mode="wrap" if loop else "edge")
    out = np.zeros_like(a, dtype=np.float64)
    for i, w in enumerate(k):
        sl = [slice(None)] * a.ndim
        sl[axis] = slice(i, i + a.shape[axis])
        out += w * q[tuple(sl)]
    return out


def blur2(a, sigma, loop_x=False):
    return blur1(blur1(a, sigma, 0), sigma, 1, loop_x)


# ---------------------------------------------------------------- textures

class Tex:
    """A square texture painted in code. Sheets of mesh each own a Strip of it."""

    def __init__(self, name, n=1024, base=NEUTRAL):
        self.name, self.n = name, n
        self.a = np.empty((n, n, 3), dtype=np.float64)
        self.a[:] = base
        self.m = np.full((n, n), TINT, dtype=np.float64)
        self._y = 0

    def strip(self, h, c0, c1, girth=1.0, loop=True, x0=0, w=None, y0=None):
        """The next h rows down the texture (or a rectangle of it, with x0/w/y0): `a`
        runs 0..1 across it, `c` from c0 to c1 (metres) up it; `girth` is how many
        metres `a` 0..1 covers, so paint can be sized in metres."""
        if y0 is None:
            y0 = self._y
            self._y += h
        assert y0 + h <= self.n, (self.name, "is full")
        return Strip(self, x0, y0, self.n if w is None else w, h, c0, c1, girth, loop and w is None)

    def grain(self, amount, seed=1, scale=1):
        """Fine fabric noise over the whole texture."""
        rng = np.random.default_rng(seed)
        n = self.n // scale
        g = rng.random((n, n))
        g = np.kron(g, np.ones((scale, scale)))[:self.n, :self.n] if scale > 1 else g
        self.a *= (1.0 + (g - 0.5) * amount)[..., None]

    def weave(self, amount=0.06, period=4):
        """A twill: fine diagonal ribs."""
        yy, xx = np.mgrid[0:self.n, 0:self.n]
        self.a *= (1.0 - amount * (((xx + yy) % period) < period / 2))[..., None]

    def save(self, folder):
        img = bpy.data.images.get(self.name)
        if img is not None:
            bpy.data.images.remove(img)
        img = bpy.data.images.new(self.name, self.n, self.n, alpha=True)
        px = np.ones((self.n, self.n, 4), dtype=np.float32)
        px[..., :3] = np.clip(self.a, 0.0, 1.0)
        px[..., 3] = np.clip(self.m, 0.0, 1.0)
        img.alpha_mode = "STRAIGHT"
        img.pixels.foreach_set(px.ravel())
        img.update()
        os.makedirs(folder, exist_ok=True)
        img.filepath_raw = os.path.join(folder, self.name + ".png")
        img.file_format = "PNG"
        img.save()
        return img


class Strip:
    """A rectangle of a texture laid over one sheet of mesh. Paint on it in the sheet's
    own measurements: `a` 0..1 across (round the body), `c` in metres along it."""

    def __init__(self, tex, x0, y0, w, h, c0, c1, girth, loop):
        self.tex, self.x0, self.y0, self.w, self.h = tex, x0, y0, w, h
        self.c0, self.c1, self.girth, self.loop = c0, c1, girth, loop
        xs = (np.arange(w) + 0.5) / w
        ys = (np.arange(h) + 0.5) / h
        self.A = np.broadcast_to(xs[None, :], (h, w))
        self.C = np.broadcast_to((c0 + ys * (c1 - c0))[:, None], (h, w))
        self.sl = (slice(y0, y0 + h), slice(x0, x0 + w))
        self.px = abs(c1 - c0) / h                       # metres per pixel (along c)

    def uv(self, a, c):
        """Texture coordinates of (a, c); numpy arrays are fine. A strip that loops
        spans the whole width of the texture, so `a` may run past 1 at the seam."""
        n = self.tex.n
        a, c = np.asarray(a, dtype=np.float64), np.asarray(c, dtype=np.float64)
        pad = 0.0 if self.loop else 0.75
        u = (self.x0 + pad + a * (self.w - 2 * pad)) / n
        t = np.clip((c - self.c0) / (self.c1 - self.c0), 0.0, 1.0)
        v = (self.y0 + 1.0 + t * (self.h - 2.0)) / n
        return np.stack(np.broadcast_arrays(u, v), axis=-1)

    # -- masks (float arrays over the strip, 0..1)
    def da(self, a):
        """Metres round from `a` (signed)."""
        d = self.A - a
        return (wrap(d) if self.loop else d) * self.girth

    def rect(self, a0, a1, c0, c1, soft=0.0012):
        """a0..a1 by c0..c1, edges softened over `soft` metres."""
        ac, hw = (a0 + a1) / 2.0, abs(a1 - a0) / 2.0 * self.girth
        dx = hw - np.abs(self.da(ac))
        lo, hi = min(c0, c1), max(c0, c1)
        dy = np.minimum(self.C - lo, hi - self.C)
        return ss(-soft / 2, soft / 2, dx) * ss(-soft / 2, soft / 2, dy)

    def box(self, a, c, w, h, soft=0.0012, r=0.0):
        """A w by h metre box centred on (a, c), corners rounded by r."""
        dx = np.abs(self.da(a)) - (w / 2.0 - r)
        dy = np.abs(self.C - c) - (h / 2.0 - r)
        d = np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - r
        return ss(soft / 2, -soft / 2, d)

    def dist(self, a0, c0, a1, c1):
        """Metres from the segment (a0, c0)-(a1, c1)."""
        X, Y = self.da(a0), self.C - c0
        dx, dy = float(wrap(a1 - a0) if self.loop else a1 - a0) * self.girth, c1 - c0
        L = max(dx * dx + dy * dy, 1e-12)
        u = np.clip((X * dx + Y * dy) / L, 0.0, 1.0)
        return np.hypot(X - u * dx, Y - u * dy), u * math.sqrt(L)

    def line(self, a0, c0, a1, c1, w=0.002, soft=0.001, dash=None):
        """A line w metres wide; dash=(on, off) in metres makes it stitching."""
        d, along = self.dist(a0, c0, a1, c1)
        m = ss(w / 2 + soft / 2, w / 2 - soft / 2, d)
        if dash:
            m = m * (((along % (dash[0] + dash[1])) < dash[0]).astype(np.float64))
        return m

    def poly(self, pts, w=0.002, soft=0.001, dash=None):
        m = 0.0
        for (a0, c0), (a1, c1) in zip(pts, pts[1:]):
            m = np.maximum(m, self.line(a0, c0, a1, c1, w, soft, dash))
        return m

    def disc(self, a, c, r, soft=0.0008):
        return ss(r + soft / 2, r - soft / 2, np.hypot(self.da(a), self.C - c))

    def band(self, c0, c1, soft=0.0012):
        lo, hi = min(c0, c1), max(c0, c1)
        return ss(-soft / 2, soft / 2, np.minimum(self.C - lo, hi - self.C))

    # -- paint
    def paint(self, mask=1.0, col=None, k=None, fixed=None, cut=False):
        """Through `mask`: col paints that colour, k multiplies (k < 1 darkens), both
        blends toward col by k. fixed=True keeps the paint's colour in game; cut removes."""
        m = np.broadcast_to(np.asarray(mask, dtype=np.float64), (self.h, self.w))
        reg = self.tex.a[self.sl]
        if col is not None:
            kk = m if k is None else m * k
            reg[:] = reg * (1.0 - kk[..., None]) + np.array(col) * kk[..., None]
        elif k is not None:
            reg *= (1.0 + (k - 1.0) * m)[..., None]
        al = self.tex.m[self.sl]
        if cut:
            al[:] = al * (1.0 - m)
        elif fixed is not None:
            al[:] = al * (1.0 - m) + (FIXED if fixed else TINT) * m

    def shade(self, k):
        """Multiplies by an array (or a function of the A and C grids)."""
        if callable(k):
            k = k(self.A, self.C)
        self.tex.a[self.sl] *= np.broadcast_to(k, (self.h, self.w))[..., None]

    def seam(self, a0, c0, a1, c1, k=0.72, w=0.0016, stitch=None, off=0.004):
        """A sewn seam: a dark line, with a row of stitches `off` metres to one side."""
        self.paint(self.line(a0, c0, a1, c1, w), k=k)
        if stitch is not None:
            da = off / self.girth
            horizontal = abs(c1 - c0) < abs(a1 - a0) * self.girth
            if horizontal:
                m = self.line(a0, c0 + off, a1, c1 + off, 0.0011, 0.0006, dash=(0.0035, 0.002))
            else:
                m = self.line(a0 + da, c0, a1 + da, c1, 0.0011, 0.0006, dash=(0.0035, 0.002))
            if stitch is True:
                self.paint(m, k=0.80)
            else:
                self.paint(m, col=stitch, fixed=True)

    def plaid(self, cell=0.055, dark=0.56):
        """Buffalo-ish plaid with fine over-check lines; cell is the repeat in metres."""
        n = max(1, round(self.girth / cell))               # whole repeats round the loop
        X = (self.A * n) % 1.0
        Y = (self.C / cell) % 1.0
        e = 0.03
        bx = ss(0.0, e, X) * ss(0.48, 0.48 - e, X)
        by = ss(0.0, e, Y) * ss(0.48, 0.48 - e, Y)
        k = (1.0 - (1.0 - dark) * bx) * (1.0 - (1.0 - dark) * by)
        tx = gs(X, 0.74, 0.018) + gs(Y, 0.74, 0.018)
        self.tex.a[self.sl] *= (k * (1.0 + 0.22 * np.clip(tx, 0, 1)))[..., None]

    def folds(self, n=6, depth=0.08, seed=1, c0=None, c1=None, slant=0.3, length=0.07, width=0.010):
        """Soft creases scattered over the strip (painted light and shade)."""
        rng = np.random.default_rng(seed)
        c0 = self.c0 if c0 is None else c0
        c1 = self.c1 if c1 is None else c1
        for _ in range(n):
            a, c = rng.random(), c0 + rng.random() * (c1 - c0)
            la = length / self.girth * (0.6 + 0.8 * rng.random())
            dc = (rng.random() - 0.5) * 2 * slant * length
            d, _ = self.dist(a, c, a + la, c + dc)
            self.tex.a[self.sl] *= (1.0 - depth * gs(d, 0.0, width) + depth * 0.5 * gs(d, width * 1.6, width))[..., None]


# ---------------------------------------------------------------- measuring the body

def _hull(pts):
    """Convex hull of 2D points, counter-clockwise."""
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]
    if len(pts) < 3:
        return pts

    def half(seq):
        out = []
        for p in seq:
            while len(out) >= 2 and ((out[-1][0] - out[-2][0]) * (p[1] - out[-2][1])
                                     - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0])) <= 0:
                out.pop()
            out.append(p)
        return out

    lo, up = half(pts), half(pts[::-1])
    return np.array(lo[:-1] + up[:-1])


def _radii(poly, centre, na):
    """Distance from `centre` to a convex polygon along na evenly spaced directions."""
    ang = TAU * np.arange(na) / na
    d = np.stack([np.cos(ang), np.sin(ang)], axis=1)
    p0 = poly - centre
    p1 = np.roll(p0, -1, axis=0)
    e = p1 - p0
    # ray t*d meets edge p0 + s*e
    den = d[:, None, 0] * e[None, :, 1] - d[:, None, 1] * e[None, :, 0]
    den = np.where(np.abs(den) < 1e-12, 1e-12, den)
    t = (p0[None, :, 0] * e[None, :, 1] - p0[None, :, 1] * e[None, :, 0]) / den
    s = (p0[None, :, 0] * d[:, None, 1] - p0[None, :, 1] * d[:, None, 0]) / den
    ok = (t > 0) & (s >= -1e-6) & (s <= 1 + 1e-6)
    t = np.where(ok, t, np.inf)
    return t.min(axis=1)


FRAMES = {            # axis -> (along, a = 0, a = 0.25)
    "z": ((0, 0, 1), (1, 0, 0), (0, 1, 0)),          # up the body: a 0 the left side, 0.25 the back, 0.75 the front
    "x": ((1, 0, 0), (0, -1, 0), (0, 0, -1)),        # out along the left arm: a 0 front, 0.25 underneath, 0.75 on top
    "-y": ((0, -1, 0), (1, 0, 0), (0, 0, 1)),        # heel to toe: a 0 outer side, 0.25 on top
}


class Tube:
    """A limb or the trunk as cloth sees it: at each station along an axis, the convex
    outline of the body's cross-section, kept as a radius for each direction round a
    centre line. pt(a, c, m) is the point `a` of the way round, at `c` metres along the
    axis, m metres outside the body. Garments are sheets of such points."""

    def __init__(self, v, edges, axis, c0, c1, step=0.01, na=72, smooth_c=1.3, smooth_a=1.2, floor=None, clip=None, extra=None):
        """v, edges: the mesh to slice. floor: nothing sits lower than this (second
        axis). clip(points) -> which cut points count. extra(c, q) -> more 2D points
        for the outline at station c (q: the ones found)."""
        self.axis = axis
        T, U, V = (np.array(x, dtype=np.float64) for x in FRAMES[axis])
        self.T, self.U, self.V = T, U, V
        self.na = na
        self.cs = np.arange(c0, c1 + step * 0.5, step)
        self.c0, self.step = c0, step
        s = v @ T
        e0, e1 = s[edges[:, 0]], s[edges[:, 1]]
        hulls = []
        for c in self.cs:
            hit = (e0 - c) * (e1 - c) < 0
            if hit.sum() < 3:
                hulls.append(None)
                continue
            t = ((c - e0[hit]) / (e1[hit] - e0[hit]))[:, None]
            p = v[edges[hit, 0]] * (1 - t) + v[edges[hit, 1]] * t
            if clip is not None:
                p = p[clip(p)]
                if len(p) < 3:
                    hulls.append(None)
                    continue
            q = np.stack([p @ U, p @ V], axis=1)
            if extra is not None:
                q = np.concatenate([q, extra(c, q)])
            if floor is not None:
                q[:, 1] = np.maximum(q[:, 1], floor)
            h = _hull(q)
            hulls.append(h if len(h) >= 3 else None)
        ok = [i for i, h in enumerate(hulls) if h is not None]
        assert ok, "nothing to measure along " + axis
        for i in range(len(hulls)):                       # stations past the end repeat the nearest
            if hulls[i] is None:
                hulls[i] = hulls[min(ok, key=lambda k: abs(k - i))]
        cen = []
        for h in hulls:
            x, y = h[:, 0], h[:, 1]
            x1, y1 = np.roll(x, -1), np.roll(y, -1)
            cr = x * y1 - x1 * y
            area = cr.sum() / 2.0
            cen.append([((x + x1) * cr).sum() / (6 * area), ((y + y1) * cr).sum() / (6 * area)])
        self.cen = blur1(np.array(cen), 2.5, 0)
        if axis == "z" and abs(np.mean(self.cen[:, 0])) < 0.02:
            self.cen[:, 0] = 0.0                          # the trunk is symmetric
        R = np.array([_radii(h, c, na) for h, c in zip(hulls, self.cen)])
        R = np.where(np.isfinite(R), R, 0.0)
        self.R = blur1(blur1(R, smooth_c, 0), smooth_a, 1, loop=True)

    def draped(self, sigma, lo=None, hi=None, fade=0.05):
        """The same tube as loose cloth hangs on it: bridging the hollows along its
        length (sigma, in metres) instead of following every curve. lo / hi keep
        that to part of its length (it fits as measured outside them)."""
        import copy
        t = copy.copy(self)
        R = self.R
        sigma = sigma / self.step
        for _ in range(3):
            R = np.maximum(R, blur1(R, sigma, 0))
        R = blur1(R, 1.0, 0)
        k = np.ones(len(self.cs))
        if lo is not None:
            k *= ss(lo - fade, lo, self.cs)
        if hi is not None:
            k *= ss(hi + fade, hi, self.cs)
        t.R = self.R + (R - self.R) * k[:, None]
        return t

    def _sample(self, a, c):
        a, c = np.broadcast_arrays(np.asarray(a, dtype=np.float64), np.asarray(c, dtype=np.float64))
        fc = np.clip((c - self.c0) / self.step, 0, len(self.cs) - 1.0001)
        j = np.floor(fc).astype(int)
        tc = fc - j
        fa = (a % 1.0) * self.na
        i = np.floor(fa).astype(int) % self.na
        ta = fa - np.floor(fa)
        i1 = (i + 1) % self.na
        r = ((self.R[j, i] * (1 - ta) + self.R[j, i1] * ta) * (1 - tc)
             + (self.R[j + 1, i] * (1 - ta) + self.R[j + 1, i1] * ta) * tc)
        cen = self.cen[j] * (1 - tc)[..., None] + self.cen[j + 1] * tc[..., None]
        return r, cen

    def radius(self, a, c):
        return self._sample(a, c)[0]

    def _pt(self, a, c, extra=0.0, scale=1.0):
        r, cen = self._sample(a, c)
        r = r * scale
        a, c = np.broadcast_arrays(np.asarray(a, dtype=np.float64), np.asarray(c, dtype=np.float64))
        ang = TAU * a
        u = cen[..., 0] + (r + extra) * np.cos(ang)
        w = cen[..., 1] + (r + extra) * np.sin(ang)
        return c[..., None] * self.T + u[..., None] * self.U + w[..., None] * self.V

    def normal(self, a, c):
        ea, ec = 0.5 / self.na, self.step * 0.5
        da = self._pt(a + ea, c) - self._pt(a - ea, c)
        dc = self._pt(a, np.asarray(c) + ec) - self._pt(a, np.asarray(c) - ec)
        n = np.cross(da, dc)
        return n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)

    def pt(self, a, c, m=0.0, loose=0.0, scale=1.0):
        """m: metres out along the surface's own normal; loose: metres straight out from
        the centre line (hangs like loose cloth rather than hugging); scale: the whole
        section shrunk toward its centre (to round an end off)."""
        p = self._pt(a, c, loose, scale)
        if np.any(np.asarray(m) != 0.0):
            p = p + self.normal(a, c) * np.asarray(m, dtype=np.float64)[..., None]
        return p

    def girth(self, c, m=0.0):
        a = np.arange(64) / 64.0
        p = self.pt(a, np.full(64, c), m)
        return float(np.linalg.norm(p - np.roll(p, -1, axis=0), axis=1).sum())

    def find(self, c, target, lo, hi, coord=0, m=0.0):
        """The `a` between lo and hi where the surface point's `coord` equals target."""
        f = lambda a: float(self.pt(a, c, m)[coord]) - target
        flo = f(lo)
        for _ in range(28):
            mid = (lo + hi) / 2.0
            if (f(mid) > 0) == (flo > 0):
                lo = mid
            else:
                hi = mid
        return (lo + hi) / 2.0


class HeadField:
    """The skull as hats and hair see it: its distance from a centre point for every
    direction (`a` round the head as on a Tube, `lat` up from level, radians).
    pt(a, lat, m) is the point m metres off the scalp in that direction."""

    def __init__(self, v, tris, centre, na=96, nl=64, lat0=-1.25, inner=0.06):
        self.c = np.array(centre, dtype=np.float64)
        self.na, self.nl, self.lat0 = na, nl, lat0
        bvh = BVHTree.FromPolygons([tuple(p) for p in v], [tuple(t) for t in tris], epsilon=1e-5)      # (a ray down the middle of an even face runs right along the edges)
        self.bvh = bvh
        self.lats = np.linspace(lat0, math.pi / 2, nl)
        R = np.zeros((nl, na))
        self.tri = np.full((nl, na), -1, dtype=int)         # which triangle each direction meets
        o = Vector(centre)
        for j, lat in enumerate(self.lats):
            for i in range(na):
                d = Vector(self.dir(i / na, lat))
                # the outermost surface that way (the mouth and eye sockets are modelled inside the head)
                far, at = np.nan, 0.0
                for _ in range(12):
                    hit = bvh.ray_cast(o + d * (at + 1e-4), d)
                    if hit[0] is None:
                        break
                    at += hit[3] + 1e-4
                    far = at
                    self.tri[j, i] = hit[2]
                R[j, i] = far if far > inner else np.nan
        for _ in range(64):                                 # directions that met nothing take their neighbours' distance
            bad = ~np.isfinite(R)
            if not bad.any():
                break
            ok = (~bad).astype(np.float64)
            Rz = np.where(bad, 0.0, R)
            num = sum(np.roll(Rz, s_, ax) for s_ in (-1, 1) for ax in (0, 1))
            den = sum(np.roll(ok, s_, ax) for s_ in (-1, 1) for ax in (0, 1))
            R = np.where(bad & (den > 0), num / np.maximum(den, 1), R)
        self.R = blur1(blur1(R, 1.0, 0), 1.0, 1, loop=True)

    @staticmethod
    def dir(a, lat):
        a, lat = np.broadcast_arrays(np.asarray(a, dtype=np.float64), np.asarray(lat, dtype=np.float64))
        return np.stack([np.cos(TAU * a) * np.cos(lat), np.sin(TAU * a) * np.cos(lat), np.sin(lat)], axis=-1)

    def radius(self, a, lat):
        return self.sample(self.R, a, lat)

    def sample(self, G, a, lat):
        """A grid like R (one value per direction) read at any direction."""
        a, lat = np.broadcast_arrays(np.asarray(a, dtype=np.float64), np.asarray(lat, dtype=np.float64))
        fl = np.clip((lat - self.lat0) / (math.pi / 2 - self.lat0) * (self.nl - 1), 0, self.nl - 1.0001)
        j = np.floor(fl).astype(int)
        tl = fl - j
        fa = (a % 1.0) * self.na
        i = np.floor(fa).astype(int) % self.na
        ta = fa - np.floor(fa)
        i1 = (i + 1) % self.na
        return ((G[j, i] * (1 - ta) + G[j, i1] * ta) * (1 - tl)
                + (G[j + 1, i] * (1 - ta) + G[j + 1, i1] * ta) * tl)

    def front(self, x, z):
        """The point on the face straight behind (x, z) seen from the front, and its normal."""
        for off in (0.0, 1e-4, 1e-3, 3e-3, 6e-3):                  # (a ray right on an edge can slip between the triangles; one past the side of the head comes in)
            hit = self.bvh.ray_cast(Vector((x - math.copysign(off, x), -1.0, z + min(off, 1e-4))), Vector((0, 1, 0)))
            if hit[0] is not None:
                break
        return np.array(hit[0]), np.array(hit[1])

    def _pt(self, a, lat):
        return self.c + self.dir(a, lat) * self.radius(a, lat)[..., None]

    def normal(self, a, lat):
        ea, el = 0.004, 0.012
        lat = np.asarray(lat, dtype=np.float64)
        da = self._pt(a + ea, lat) - self._pt(a - ea, lat)
        dl = self._pt(a, np.minimum(lat + el, math.pi / 2)) - self._pt(a, lat - el)
        n = np.cross(da, dl)
        ln = np.linalg.norm(n, axis=-1, keepdims=True)
        d = self.dir(a, lat)
        n = np.where(ln > 1e-9, n / np.maximum(ln, 1e-9), d)
        # near the crown the grid pinches; lean on the plain direction there
        k = ss(1.25, 1.5, lat)[..., None]
        n = n * (1 - k) + d * k
        return n / np.linalg.norm(n, axis=-1, keepdims=True)

    def pt(self, a, lat, m=0.0):
        p = self._pt(a, lat)
        return p + self.normal(a, lat) * np.broadcast_to(np.asarray(m, dtype=np.float64), p.shape[:-1])[..., None]

    def at_height(self, a, z, m=0.0):
        """The latitude at which the surface (m out) round `a` is at height z."""
        a = np.asarray(a, dtype=np.float64)
        lo = np.full(a.shape, self.lat0)
        hi = np.full(a.shape, math.pi / 2)
        for _ in range(26):
            mid = (lo + hi) / 2
            up = self.pt(a, mid, m)[..., 2] < z
            lo = np.where(up, mid, lo)
            hi = np.where(up, hi, mid)
        return (lo + hi) / 2


# ---------------------------------------------------------------- a body

ARM_BONES = ["Arm", "ForeArm", "Hand"] + ["Hand%s%d" % (f, i) for f in ("Thumb", "Index", "Middle", "Ring", "Pinky") for i in (1, 2, 3)]
LEG_BONES = ["UpLeg", "Leg", "Foot", "ToeBase"]


def _swap(name):
    if "Left" in name:
        return name.replace("Left", "Right")
    return name.replace("Right", "Left")


def face_set(name):
    """Indices (in the base mesh) of the faces MakeHuman marks as lips / eyelids / scalp."""
    import json
    return np.array(json.load(open(os.path.join(core.MH, "face_sets.json")))[name])


SOFT = {"m": (4, 5), "f": (3, 4)}        # how far _simplify_face smooths a young face (and its shading)


class Body:
    """One body type, fitted to the skeleton, with everything measured off it."""

    def __init__(self, base, key, rest, face="", head=None):
        self.base, self.key, self.sex, self.face = base, key, key[0], face
        self.old = face in core.OWNERS                    # a weathered face
        self.v, joints = core.fit(base, base.shaped(core.BODIES[key], head or (core.OWNERS[face] if face else core.HEAD[key[0]]), even=not self.old), rest, key[0])
        rest = self.rest = {b: tuple(p) for b, p in joints.items()}       # the body's own joints (the game moves the skeleton's to them)
        nb = len(base.v)
        self.faces = [(f, ft) for f, ft, g in zip(base.f, base.ft, base.g) if g == "body"]
        self.face_ids = [i for i, g in enumerate(base.g) if g == "body"]
        used = np.zeros(nb, dtype=bool)
        for f, _ in self.faces:
            used[f] = True
        self.used = used
        self._simplify_face()
        self._storybook_face()
        if self.sex == "m":
            self._flatten_chest()
        W = base.w

        def wsum(names, sides=("Left", "Right")):
            cols = [base.bone_i[P + s + n] for s in sides for n in names]
            return W[:, cols].sum(1)

        self.w_arm_l, self.w_arm_r = wsum(ARM_BONES, ("Left",)), wsum(ARM_BONES, ("Right",))
        self.w_leg_l, self.w_leg_r = wsum(LEG_BONES, ("Left",)), wsum(LEG_BONES, ("Right",))
        self.w_foot_l = wsum(["Foot", "ToeBase"], ("Left",))
        self.w_head = W[:, base.bone_i[P + "Head"]]
        self.w_neck = W[:, base.bone_i[P + "Neck"]]
        tris, tri_face = [], []
        for fi, (f, _) in zip(self.face_ids, self.faces):
            tris.append((f[0], f[1], f[2]))
            tri_face.append(fi)
            if len(f) == 4:
                tris.append((f[0], f[2], f[3]))
                tri_face.append(fi)
        self.tris, self.tri_face = np.array(tris), np.array(tri_face)

        def edges(mask):
            keep = mask[self.tris].all(1)
            t = self.tris[keep]
            e = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
            return np.unique(np.sort(e, axis=1), axis=0)

        v = self.v
        trunk = used & (self.w_arm_l + self.w_arm_r < 0.5) & (self.w_head < 0.6)
        sh = rest[P + "LeftArm"]
        self.armhole = lambda z: np.clip(sh[0] - 0.006 + 0.42 * (z - sh[2]), sh[0] - 0.045, sh[0] + 0.004)   # x of the armhole seam
        inboard = lambda p: (np.abs(p[:, 0]) < self.armhole(p[:, 2])) | (p[:, 2] < sh[2] - 0.10)     # (the arms only cross the trunk's slices up there)
        self.torso = Tube(v, edges(used & (self.w_head < 0.6)), "z", 0.74, 1.58, step=0.005, na=96, smooth_c=2.4, smooth_a=1.6, clip=inboard)
        self.arm = Tube(v, edges(used & (self.w_arm_l > 0.4)), "x", 0.10, 0.76, step=0.01, na=48, smooth_c=1.5)
        self.leg = Tube(v, edges(used & (self.w_leg_l > 0.5) & (v[:, 0] > 0.004)), "z", 0.06, 1.00, step=0.01, na=64, smooth_c=1.5)
        def toe_box(c, q):                               # a boot's toe stands taller than the toes in it
            lo, hi = q[:, 0].min(), q[:, 0].max()
            mid, hw = (lo + hi) / 2, (hi - lo) / 2
            return np.array([[mid - hw * 0.55, 0.050], [mid + hw * 0.55, 0.050], [lo, 0.0], [hi, 0.0]])
        self.foot = Tube(v, edges(used & (self.w_foot_l > 0.45)), "-y", -0.115, 0.215, step=0.006, na=48, smooth_c=1.2, floor=0.0, extra=toe_box)
        self.torso_d = self.torso.draped(0.04, hi=sh[2] - 0.09)      # as loose cloth hangs on them
        self.arm_d = self.arm.draped(0.04, lo=0.24)
        self.leg_d = self.leg.draped(0.05, hi=0.78)
        head = used & (self.w_head > 0.5)
        hkeep = head[self.tris].all(1)
        ht = self.tris[hkeep]
        hv = v[head]
        self.head_top = float(hv[:, 2].max())
        self.ear_x = float(hv[:, 0].max())
        eye_l = v[base.groups["helper-l-eye"]].mean(0)
        self.eye = eye_l if eye_l[0] > 0 else v[base.groups["helper-r-eye"]].mean(0)
        mid = hv[np.abs(hv[:, 0]) < 0.004]
        self.nose_tip = mid[np.argmin(mid[:, 1])]
        self.chin_z = float(mid[mid[:, 1] < self.nose_tip[1] + 0.045][:, 2].min())      # the bottom of the chin, not the throat
        back_y = float(hv[:, 1].max())
        front_y = float(mid[mid[:, 2] > self.eye[2] + 0.02][:, 1].min())
        self.head_c = np.array([0.0, (back_y + front_y) / 2.0, self.eye[2] + 0.012])
        # hats and hair go by the skull: leave the ears out of it
        above = hv[(hv[:, 2] > self.eye[2] + 0.040) & (hv[:, 2] < self.eye[2] + 0.050)]
        skull_x = float(np.abs(above[:, 0]).max())
        ear = head & (np.abs(v[:, 0]) > skull_x - 0.003) & (v[:, 2] < self.eye[2] + 0.035) & (v[:, 2] > self.eye[2] - 0.075)
        self.ear_top = float(v[ear][:, 2].max()) if ear.any() else self.eye[2] + 0.02
        self.head = HeadField(v, ht[~ear[ht].any(1)], self.head_c)
        lips = np.unique(np.concatenate([base.f[i] for i in face_set("lips")]))
        self.mouth = np.array([float(np.abs(v[lips, 0]).max()), float(v[lips, 1].min()), float(v[lips, 2].mean())])   # half width, front, height
        self.k = (self.eye[2] - self.chin_z) / 0.118     # face size against a 118 mm eye-to-chin
        # where hair grows, per direction from the head's centre (1 inside the hairline)
        H = self.head
        aa = np.arange(H.na) / H.na
        zz = np.array([H._pt(aa, np.full(H.na, lat))[:, 2] for lat in H.lats])
        self.scalp = ss(-0.004, 0.004, zz - self.hairline(aa)[None, :])
        self.into_hair = np.clip((zz - self.hairline(aa)[None, :]) / 0.045, 0.0, 1.0)      # 0 at the hairline, 1 well up it
        # skin weights are looked up from the nearest body vertices
        self._kd = {}
        self._sets = {"all": used & (self.w_head < 0.99), "head": head,
                      "trunk": trunk, "arm": used & (self.w_arm_l > 0.2),
                      "leg": used & (self.w_leg_l > 0.3) & (v[:, 0] > 0.0) | (used & (W[:, base.bone_i[P + "Hips"]] > 0.3) & (v[:, 0] > 0.0)),
                      "foot": used & (self.w_foot_l + W[:, base.bone_i[P + "LeftLeg"]] > 0.5)}

    def _flatten_chest(self, amount=0.85, steps=80):
        """A man's chest as it reads under a shirt at this size: MakeHuman's pectorals
        (a shelf with a crease under it and pointed nipples) relaxed toward the smooth
        surface between the collar bones and the belly."""
        b, v = self.base, self.v
        sh = self.rest[P + "LeftArm"]
        arm = sum(b.w[:, b.bone_i[P + s + n]] for s in ("Left", "Right") for n in ARM_BONES)
        z, ax = v[:, 2], np.abs(v[:, 0])
        w = (self.used * ss(sh[2] - 0.30, sh[2] - 0.22, z) * ss(sh[2] - 0.015, sh[2] - 0.06, z)
             * ss(sh[0] - 0.005, sh[0] - 0.05, ax) * ss(sh[1] - 0.01, sh[1] - 0.05, v[:, 1]) * ss(0.5, 0.2, arm))
        idx = np.nonzero(w > 0)[0]
        e = np.array([(f[k], f[(k + 1) % len(f)]) for f, _ in self.faces for k in range(len(f))])
        e = np.concatenate([e, e[:, ::-1]])
        cnt = np.maximum(np.bincount(e[:, 0], minlength=len(v)), 1)[:, None]
        q = v.copy()
        for _ in range(steps):
            acc = np.zeros_like(q)
            np.add.at(acc, e[:, 0], q[e[:, 1]])
            q[idx] = q[idx] + (acc[idx] / cnt[idx] - q[idx]) * w[idx, None]
        v[idx] += (q[idx] - v[idx]) * amount
        self.v_soft[idx] += (q[idx] - self.v_soft[idx]) * amount

    # The hairline: height above the eyes (in face sizes) against how far round from the
    # front (0 the middle of the forehead, 0.25 the ear, 0.5 the nape).
    def _simplify_face(self):
        """A simpler face, to suit the game's painted look: the fine modelling of the
        face (creases, lids, lips, nostrils) is smoothed down to its big shapes, and
        v_soft, smoothed further, gives the skin its shading normals."""
        steps, soft_steps = (3, 3) if self.old else SOFT[self.sex]          # (an old face keeps its lines)
        base, v = self.base, self.v
        eye = v[base.groups["helper-l-eye"]].mean(0)
        ex, ey, ez = abs(eye[0]), eye[1], eye[2]
        e = set()
        for f, _ in self.faces:
            for i in range(len(f)):
                a, b = f[i], f[(i + 1) % len(f)]
                e.add((min(a, b), max(a, b)))
        E = np.array(sorted(e))
        deg = np.zeros(len(v))
        np.add.at(deg, E[:, 0], 1.0)
        np.add.at(deg, E[:, 1], 1.0)
        on_body = deg > 0                                           # (the helper vertices are in no body face)
        deg = np.maximum(deg, 1.0)[:, None]
        x, y, z = np.abs(v[:, 0]), v[:, 1], v[:, 2]
        w = on_body * (base.w[:, base.bone_i[P + "Head"]] > 0.5) * ss(ez - 0.150, ez - 0.120, z) * ss(ez + 0.070, ez + 0.045, z) * ss(ey + 0.080, ey + 0.050, y)
        near_eye = ss(0.017, 0.032, np.hypot(x - ex, z - ez))       # (the lids and their folds stay)
        lips = np.unique(np.concatenate([base.f[i] for i in face_set("lips")]))
        mw, mz = float(np.abs(v[lips, 0]).max()), float(v[lips, 2].mean())
        near_lips = ss(0.5, 1.6, np.hypot(x / (mw + 0.004), (z - mz) / 0.012))
        w_pos = (w * (0.06 + 0.94 * near_eye) * (0.3 + 0.7 * near_lips))[:, None]     # (the lids stay put round the eyeballs, the lips stay closed)

        def smooth(p, k, wt):
            avg = np.zeros_like(p)
            np.add.at(avg, E[:, 0], p[E[:, 1]])
            np.add.at(avg, E[:, 1], p[E[:, 0]])
            return p + k * wt * (avg / deg - p)

        p = v.copy()
        for _ in range(steps):                                      # (Taubin: smooths without shrinking)
            p = smooth(smooth(p, 0.60, w_pos), -0.62, w_pos)
        p[:, 2] += 0.0032 * w * gs(x, mw, 0.011) * gs(z, mz, 0.010)      # the corners of the mouth, up a touch: a friendlier rest
        p[:, 2] = mz + (p[:, 2] - mz) * (1.0 - 0.7 * w * gs(z, mz, 0.004) * ss(mw + 0.004, mw - 0.004, x))   # lips pressed shut
        self.v = p
        q = p.copy()
        for _ in range(soft_steps):
            q = smooth(q, 0.5, (w * (0.25 + 0.75 * near_eye))[:, None])
        self.v_soft = q

    def _storybook_face(self):
        """Features that hold up on the storybook body's bigger head (AnglerStyle): the
        eyes grown about their middles (lids, sockets and eyeballs together), a slimmer
        jaw, and the corners of the mouth up a touch more. Everything worn on the head
        is measured after this, so hair, beards and hats still fit."""
        base = self.base
        f = self.sex == "f"
        grow, slim, smile = (0.05, 0.0, 0.0024) if f else (0.07, 0.0, 0.0052) if self.old else (0.16, 0.03, 0.0032)
        head = ss(0.3, 0.7, base.w[:, base.bone_i[P + "Head"]])
        for n in ("l-eye", "r-eye", "l-eyelashes-1", "l-eyelashes-2", "r-eyelashes-1", "r-eyelashes-2"):    # (these carry no weights)
            head[np.asarray(base.groups["helper-" + n])] = 1.0
        eye = np.abs(self.v[base.groups["helper-l-eye"]].mean(0)) * np.array([1.0, 0.0, 0.0]) + self.v[base.groups["helper-l-eye"]].mean(0) * np.array([0.0, 1.0, 1.0])
        lips = np.unique(np.concatenate([base.f[i] for i in face_set("lips")]))
        mw, mz = float(np.abs(self.v[lips, 0]).max()), float(self.v[lips, 2].mean())
        for name in ("v", "v_soft"):
            v = getattr(self, name).copy()
            for side in (1.0, -1.0):
                c = eye * np.array([side, 1.0, 1.0])
                d = v - c
                r = np.hypot(d[:, 0], d[:, 2])
                w = head * ss(0.036, 0.013, r) * ss(0.05, 0.02, np.abs(d[:, 1]))
                v += d * np.array([1.0, 0.75, 1.0]) * (grow * w)[:, None]
            z = v[:, 2]
            v[:, 0] *= 1.0 - slim * head * ss(eye[2] - 0.030, mz - 0.010, z)
            v[:, 2] += smile * head * gs(np.abs(v[:, 0]), mw, 0.011) * gs(z, mz, 0.010) * ss(eye[1] + 0.05, eye[1], v[:, 1])
            setattr(self, name, v)

    HAIRLINE = [(0.0, 0.068), (0.07, 0.071), (0.10, 0.066), (0.14, 0.050), (0.165, 0.012), (0.185, -0.012), (0.205, -0.012), (0.218, 0.016),
                (0.25, 0.025), (0.29, 0.014), (0.31, -0.020), (0.35, -0.048), (0.5, -0.054)]

    # a woman's: a rounder arch, no corners, and only a wisp in front of the ear
    HAIRLINE_F = [(0.0, 0.077), (0.03, 0.075), (0.060, 0.068), (0.090, 0.055), (0.120, 0.038), (0.150, 0.022), (0.172, 0.012), (0.188, 0.000), (0.205, 0.000), (0.218, 0.016),
                  (0.25, 0.025), (0.29, 0.014), (0.31, -0.020), (0.35, -0.040), (0.5, -0.046)]

    def hairline(self, a):
        d = np.abs(wrap(np.asarray(a, dtype=np.float64) - FRONT))
        xs, ys = zip(*(self.HAIRLINE_F if self.sex == "f" else self.HAIRLINE))
        low = (0.003 if self.sex == "f" else 0.004) * ss(0.165, 0.12, d)      # (a lower brow line than life: the big head has forehead to spare)
        return self.eye[2] + (np.interp(d, xs, ys) - low) * self.k

    def weights(self, pts, src="all", k=4):
        """Skin weights for points near the body: those of the nearest vertices of a set."""
        if src not in self._kd:
            idx = np.nonzero(self._sets[src])[0]
            kd = KDTree(len(idx))
            for n, i in enumerate(idx):
                kd.insert(Vector(self.v[i]), n)
            kd.balance()
            self._kd[src] = (kd, idx)
        kd, idx = self._kd[src]
        W = self.base.w
        out = np.zeros((len(pts), W.shape[1]))
        for n, p in enumerate(pts):
            near = kd.find_n(Vector(p), k)
            ws = np.array([1.0 / (d + 0.004) for _, _, d in near])
            ws /= ws.sum()
            for (co, j, d), x in zip(near, ws):
                out[n] += x * W[idx[j]]
        return out


# ---------------------------------------------------------------- mesh builder

class Part:
    """One mesh: sheets of points with texture coordinates and skin weights."""

    def __init__(self, name, B, mat=None):
        self.name, self.B = name, B
        self.mat = mat
        self.v, self.w, self.f, self.fuv = [], [], [], []
        self.custom_normals = None
        self.uv2 = None                                   # per vertex, for the game's shader (see under())

    def bone(self, name, x=1.0):
        w = np.zeros(len(self.B.base.bones))
        w[self.B.base.bone_i[P + name]] = x
        return w

    def add(self, pts, w):
        """Adds points; w is a source name for Body.weights, a (n, bones) array, or a
        {bone: weight} dict for all of them. Returns their indices."""
        pts = np.asarray(pts, dtype=np.float64).reshape(-1, 3)
        if isinstance(w, str):
            w = self.B.weights(pts, w)
        elif isinstance(w, dict):
            row = sum(self.bone(b, x) for b, x in w.items())
            w = np.broadcast_to(row / row.sum(), (len(pts), len(row)))
        elif callable(w):
            w = np.array([w(p) for p in pts])
        i0 = len(self.v)
        self.v.extend(pts)
        self.w.extend(np.asarray(w))
        return np.arange(i0, i0 + len(pts))

    def sheet(self, pts, uv, w, loop=False, flip=False):
        """A grid of quads through pts (rows, cols, 3). uv is (rows, cols, 2), or with one
        more column when the sheet loops round (the seam's far side)."""
        pts = np.asarray(pts, dtype=np.float64)
        rows, cols = pts.shape[:2]
        ids = self.add(pts, w).reshape(rows, cols)
        uv = np.asarray(uv, dtype=np.float64)
        for j in range(rows - 1):
            for i in range(cols if loop else cols - 1):
                k = (i + 1) % cols
                q = [ids[j, i], ids[j, k], ids[j + 1, k], ids[j + 1, i]]
                t = [uv[j, i], uv[j, i + 1], uv[j + 1, i + 1], uv[j + 1, i]]
                if flip:
                    q, t = q[::-1], t[::-1]
                self.f.append(tuple(int(x) for x in q))
                self.fuv.append([tuple(x) for x in t])
        return ids

    def fan(self, ring_ids, centre, uv, w, flip=False):
        """Closes a ring of vertices with a point in the middle."""
        c = int(self.add([centre], w)[0])
        n = len(ring_ids)
        for i in range(n):
            tri = [int(ring_ids[i]), int(ring_ids[(i + 1) % n]), c]
            if flip:
                tri = tri[::-1]
            self.f.append(tuple(tri))
            self.fuv.append([tuple(uv)] * 3)

    def mirror(self, v0=0, f0=0):
        """Adds the right-hand twin of everything from vertex v0 / face f0 on."""
        v1, f1 = len(self.v), len(self.f)
        off = v1 - v0
        names = self.B.base.bones
        perm = np.array([self.B.base.bone_i[_swap(b)] if ("Left" in b or "Right" in b) else i for i, b in enumerate(names)])
        for i in range(v0, v1):
            p = self.v[i]
            self.v.append(np.array([-p[0], p[1], p[2]]))
            w = np.zeros(len(names))
            w[perm] = self.w[i]
            self.w.append(w)
        for i in range(f0, f1):
            self.f.append(tuple(reversed([k + off for k in self.f[i]])))
            self.fuv.append(list(reversed(self.fuv[i])))

    def build(self, arm, coll):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([tuple(p) for p in self.v], [], self.f)
        if self.mat is not None:
            me.materials.append(self.mat)
        uvl = me.uv_layers.new(name="UVMap")
        flat = np.array([c for uvs in self.fuv for c in uvs], dtype=np.float32)
        uvl.data.foreach_set("uv", flat.ravel())
        if self.uv2 is not None:
            l2 = me.uv_layers.new(name="UV2")
            l2.data.foreach_set("uv", np.asarray(self.uv2, dtype=np.float32)[[v for f in self.f for v in f]].ravel())
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.update()
        if self.custom_normals is not None:
            me.normals_split_custom_set_from_vertices([tuple(n) for n in self.custom_normals])
        ob = bpy.data.objects.new(self.name, me)
        coll.objects.link(ob)
        if arm is not None:
            W = np.asarray(self.w)
            W = np.where(W < 0.02, 0.0, W)
            # the game skins with four bones a vertex
            if W.shape[1] > 4:
                cut = np.sort(W, axis=1)[:, -4][:, None]
                W = np.where(W >= cut, W, 0.0)
            W = W / np.maximum(W.sum(1, keepdims=True), 1e-9)
            for bi, bone in enumerate(self.B.base.bones):
                col = W[:, bi]
                idx = np.nonzero(col > 0)[0]
                if len(idx) == 0:
                    continue
                g = ob.vertex_groups.new(name=bone)
                for i in idx:
                    g.add([int(i)], float(col[i]), "REPLACE")
            ob.parent = arm
            ob.matrix_parent_inverse = arm.matrix_world.inverted()
            mod = ob.modifiers.new("Armature", "ARMATURE")
            mod.object = arm
        return ob


MATS, TEXES = {}, {}


def material(name, tex=None, rough=0.9):
    """A material named for the game (it finds tex/<texture>.png by this name). `tex`
    may be a Tex (kept, and saved once at the end) so previews in Blender show it."""
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    MATS[name] = mat
    if tex is not None:
        TEXES[tex.name] = tex
        mat["tex"] = tex.name
    return mat


def texture(name, n=1024, base=NEUTRAL):
    """The texture `name`, made once: the six bodies share their textures, so only the
    first body built paints (and `fresh` says whether this is that time)."""
    if name in TEXES:
        return TEXES[name], False
    return Tex(name, n, base), True


class Null:
    """Stands in for a Strip when the texture is already painted: takes any paint call."""

    def __init__(self, strip):
        self._s = strip

    def uv(self, a, c):
        return self._s.uv(a, c)

    def __getattr__(self, name):
        if name in ("c0", "c1", "girth", "A", "C", "loop", "px"):
            return getattr(self._s, name)
        return lambda *a, **k: 0.0


def strips(t, fresh, *specs):
    """Strips of a texture in order; paint calls do nothing when it is not fresh."""
    out = []
    for kw in specs:
        s = t.strip(**kw) if fresh else None
        if s is None:
            s = Null(t._strips[len(out)])
        out.append(s)
    if fresh:
        t._strips = list(out)
    return out


# ---------------------------------------------------------------- skin

SKIN_N = 2048
_REGIONS = {}        # part -> indices into Body.faces, worked out once on the first body
_RASTER = {}


def _regions(B):
    """Which body faces go in which skin part. The game shows a part only where no
    clothing covers it, so each is cut where a garment's edge can hide the join."""
    if _REGIONS:
        return _REGIONS
    b = B.base
    W = b.w
    col = lambda n: W[:, b.bone_i[P + n]]
    hand = sum(col(s + n) for s in ("Left", "Right") for n in ARM_BONES[2:])
    fore = col("LeftForeArm") + col("RightForeArm")
    upper = col("LeftArm") + col("RightArm")
    leg = B.w_leg_l + B.w_leg_r
    foot = sum(col(s + n) for s in ("Left", "Right") for n in ("Foot", "ToeBase"))
    headneck = B.w_head + B.w_neck
    out = {k: [] for k in ("Head", "Torso", "Arms", "Forearms", "Hands", "Legs")}
    for i, (f, _) in enumerate(B.faces):
        c = B.v[f].mean(0)
        m = lambda x: float(x[f].mean())
        if m(hand) > 0.5:
            out["Hands"].append(i)
        elif m(fore) > 0.5 or (m(fore) + m(hand) > 0.5):
            out["Forearms"].append(i)
        elif m(upper) + m(fore) > 0.5 and abs(c[0]) > B.rest[P + "LeftArm"][0] + 0.04:
            out["Arms"].append(i)                # (the shoulder inboard of that stays with the torso, under a sleeve)
        elif m(headneck) > 0.35 or (c[2] > 1.375 and abs(c[0]) < 0.115):
            out["Head"].append(i)            # with the neck and the yoke of the chest an open collar shows
        elif m(foot) > 0.5 or (m(leg) > 0.5 and c[2] < 0.13):
            pass                             # feet: always in boots
        elif m(leg) > 0.5 and c[2] < 0.64:          # (up to a little inside the shorts)
            out["Legs"].append(i)
        elif c[2] > 0.93:
            out["Torso"].append(i)
    _REGIONS.update(out)
    return _REGIONS


def _vertex_normals(v, faces):
    n = np.zeros_like(v)
    for f, _ in faces:
        p = v[f]
        fn = np.cross(p[1] - p[0], p[2] - p[0]) if len(f) == 3 else np.cross(p[2] - p[0], p[3] - p[1])
        n[f] += fn
    ln = np.linalg.norm(n, axis=1, keepdims=True)
    return n / np.where(ln > 0, ln, 1.0)


def raster(B, n=SKIN_N):
    """For every texel of the skin's UV map: its position on (this) body, whether any
    face covers it, and which face (its index in the base mesh). Lets paint be placed
    by where it is on the body."""
    if n in _RASTER:
        return _RASTER[n]
    pos = np.zeros((n, n, 3))
    hit = np.zeros((n, n), dtype=bool)
    fid = np.full((n, n), -1, dtype=np.int32)
    B.corner, B.share = np.zeros((n, n, 3), dtype=np.int32), np.zeros((n, n, 3), dtype=np.float32)      # each texel's triangle, and its place in it
    vt = B.base.vt
    for fi, (f, ft) in zip(B.face_ids, B.faces):
        for tri in ((0, 1, 2), (0, 2, 3)) if len(f) == 4 else ((0, 1, 2),):
            uv = vt[[ft[k] for k in tri]] * n
            p = B.v[[f[k] for k in tri]]
            x0, x1 = int(max(0, math.floor(uv[:, 0].min() - 1))), int(min(n - 1, math.ceil(uv[:, 0].max() + 1)))
            y0, y1 = int(max(0, math.floor(uv[:, 1].min() - 1))), int(min(n - 1, math.ceil(uv[:, 1].max() + 1)))
            if x1 < x0 or y1 < y0:
                continue
            X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            d = (uv[1, 1] - uv[2, 1]) * (uv[0, 0] - uv[2, 0]) + (uv[2, 0] - uv[1, 0]) * (uv[0, 1] - uv[2, 1])
            if abs(d) < 1e-12:
                continue
            l0 = ((uv[1, 1] - uv[2, 1]) * (X - uv[2, 0]) + (uv[2, 0] - uv[1, 0]) * (Y - uv[2, 1])) / d
            l1 = ((uv[2, 1] - uv[0, 1]) * (X - uv[2, 0]) + (uv[0, 0] - uv[2, 0]) * (Y - uv[2, 1])) / d
            l2 = 1.0 - l0 - l1
            e = -0.6 / max(abs(d) ** 0.5, 1.0)                 # a little past the edges, so seams don't show
            inside = (l0 >= e) & (l1 >= e) & (l2 >= e)
            if not inside.any():
                continue
            q = l0[..., None] * p[0] + l1[..., None] * p[1] + l2[..., None] * p[2]
            sub_p, sub_h, sub_f = pos[y0:y1 + 1, x0:x1 + 1], hit[y0:y1 + 1, x0:x1 + 1], fid[y0:y1 + 1, x0:x1 + 1]
            sub_p[inside] = q[inside]
            sub_h[inside] = True
            sub_f[inside] = fi
            B.corner[y0:y1 + 1, x0:x1 + 1][inside] = [f[k] for k in tri]
            B.share[y0:y1 + 1, x0:x1 + 1][inside] = np.stack([l0, l1, l2], -1)[inside]
    _RASTER[n] = (pos, hit, fid)
    return pos, hit, fid


def hollows(B, steps):
    """How far each vertex sits below (+) or above (-) the skin around it, in metres:
    `steps` rounds of smoothing say how wide "around" is."""
    e = np.array([(f[k], f[(k + 1) % len(f)]) for f, _ in B.faces for k in range(len(f))])
    e = np.concatenate([e, e[:, ::-1]])
    cnt = np.maximum(np.bincount(e[:, 0], minlength=len(B.v)), 1)[:, None]
    q = B.v.copy()
    for _ in range(steps):
        acc = np.stack([np.bincount(e[:, 0], weights=q[e[:, 1], i], minlength=len(q)) for i in range(3)], 1)
        q = np.where(cnt > 0, acc / cnt, q)
    d = ((q - B.v) * _vertex_normals(B.v, B.faces)).sum(1)
    return (d[B.corner] * B.share).sum(-1)


def noise(n, sigma, seed, size=None):
    """Even blotches about `sigma` texels across, from -1 to 1 or so."""
    step = 1
    while step * 5 <= sigma:                       # (worked out small and blown up: it's smooth anyway)
        step *= 2
    m = n // step
    a = blur2(np.random.default_rng(seed).random((m, m)), sigma / step)
    a = (a - a.mean()) / max(a.std(), 1e-9)
    return a if step == 1 else blur2(np.repeat(np.repeat(a, step, 0), step, 1), step * 0.6)


def lash_lines(B):
    """The rims of the lids, (x, z) from the inner corner out, for the left eye: the upper,
    then the lower. Taken from the roots of MakeHuman's eyelashes."""
    out = []
    for g in ("1", "2"):
        ids = B.base.groups["helper-l-eyelashes-" + g]
        q = B.v[ids]
        root = q[q[:, 1] > np.median(q[:, 1])]                      # (lashes grow forward: the back half is the roots)
        out.append(root)
    if out[0][:, 2].mean() < out[1][:, 2].mean():
        out = out[::-1]
    lines = []
    for q in out:
        x = np.abs(q[:, 0])
        xs = np.linspace(x.min(), x.max(), 14)
        zs = np.array([np.average(q[:, 2], weights=np.exp(-0.5 * ((x - c) / 0.0016) ** 2) + 1e-9) for c in xs])
        lines.append((xs, zs))
    return lines


def mouth_line(B):
    """Where the lips meet: (x, height, how far back the skin just above it is), from the
    middle of the mouth out to its corner."""
    mw, _, mz = B.mouth
    xs = np.linspace(0.0, mw, 15)
    zs = np.linspace(-0.0065, 0.0095, 65) * B.k + mz
    seam, skin = [], []
    for x in xs:
        y = np.array([B.head.front(x, z)[0][1] for z in zs])
        dip = y - np.interp(zs, [zs[0], zs[-1]], [y[0], y[-1]])     # (lips bulge forward: the seam is the deepest place between them)
        dip[(y > y.min() + 0.02) | (np.abs(zs - mz) > 0.0050 * B.k)] = -1.0      # (a line of sight right through a gap between them says nothing)
        near = mz if not seam else seam[-1]
        i = int(np.argmax(dip - ((zs - near) / (0.006 * B.k)) ** 2 * 0.003))
        seam.append(zs[i])
        solid = y < y.min() + 0.02
        skin.append(float(np.interp(zs[i] + 0.0035 * B.k, zs[solid], y[solid])))
    seam = np.array(seam)
    fit = np.polyfit(xs[:-3] ** 2, seam[:-3], 1)                    # one clean curve through them
    return xs, np.polyval(fit, np.minimum(xs, mw * 0.9) ** 2), np.array(skin)


def skin_texture(B):
    """The skin, one texture per sex: a light neutral tone the game tints, with the
    lips, nails, eyelids and the body's warmer and cooler places painted in."""
    name = "skin_old" if B.old else "skin_" + B.sex         # (the faces share one layout, so one weathered skin fits every owner)
    t, fresh = texture(name, SKIN_N, SKIN)
    mat = material("angler_%s_lin" % name, t, rough=0.75)
    if not fresh:
        return mat
    f = B.sex == "f"
    pos, hit, fid = raster(B)
    X, Y, Z = pos[..., 0], pos[..., 1], pos[..., 2]
    AX = np.abs(X)
    eye, tip = B.eye, B.nose_tip
    k = B.k
    rgb = t.a

    def tone(col, m):
        m = (m * hit)[..., None]
        rgb[:] = rgb * (1 - m) + np.array(col) * m

    def dark(m):
        rgb[:] = rgb * (1 - (m * hit))[..., None]

    face = ss(B.head_c[1], B.head_c[1] - 0.03, Y) * ss(B.chin_z - 0.01, B.chin_z + 0.005, Z)
    blush = (0.90, 0.55, 0.48)
    warm = (0.88, 0.60, 0.50)
    # cheeks, the end of the nose, ears, chin
    tone(blush, (0.10 if f else 0.11) * face * gs(AX, 0.046 * k, 0.020 * k) * gs(Z, tip[2] + 0.004 * k, 0.018 * k))
    tone(blush, 0.10 * face * gs(X, 0, 0.012 * k) * gs(Z, tip[2], 0.010 * k) * gs(Y, tip[1], 0.02))
    tone(warm, 0.10 * ss(B.ear_x - 0.022, B.ear_x - 0.004, AX) * gs(Z, eye[2] - 0.01, 0.04))
    # the hollows of the eyes, under the lower lip, under the jaw, the neck
    dark(0.06 * face * gs(AX, eye[0], 0.020 * k) * gs(Z, eye[2] + 0.004 * k, 0.012 * k))
    dark(0.03 * face * gs(AX, eye[0] - 0.012 * k, 0.010 * k) * gs(Z, eye[2] - 0.010 * k, 0.007 * k))
    dark(0.10 * ss(B.chin_z + 0.012, B.chin_z - 0.02, Z) * ss(B.chin_z - 0.14, B.chin_z - 0.03, Z) * ss(0.02, -0.06, Y - B.head_c[1]))
    # hands and joints run a little redder
    hand = ss(0.74, 0.80, AX)
    tone(warm, 0.10 * hand)
    tone(warm, 0.08 * gs(AX, 0.462, 0.03) * ss(1.40, 1.44, Z) * ss(0.06, 0.10, Y))            # elbows
    tone(warm, 0.08 * gs(Z, 0.525, 0.035) * ss(0.0, -0.05, Y) * ss(0.02, 0.05, AX))           # knees
    # lips and eyelids, by the faces MakeHuman marks as such
    mx, mline, mskin = mouth_line(B)
    mw = B.mouth[0]
    seam = np.interp(AX, mx, mline)
    u = np.clip(AX / mw, 0, 1)
    upper = (0.33 if f else 0.22) * mw * (1 - u ** 1.7) * (1 - 0.20 * gs(u, 0, 0.09) + 0.06 * gs(u, 0.24, 0.10))
    lower = (0.42 if f else 0.32) * mw * (1 - u ** 2.4)
    lips = face * ss(-0.0004, 0.0008, np.where(Z > seam, seam + upper - Z, Z - seam + lower)) * ss(mw, mw * 0.86, AX) * ss(0.030, 0.022, Y - B.mouth[1])
    tone((0.80, 0.42, 0.40) if f else (0.74, 0.48, 0.44), lips * (0.26 if f else 0.24))
    lids = blur2(np.isin(fid, face_set("eyelids")).astype(np.float64), 4.0) * gs(Z, eye[2] + 0.003 * k, 0.010 * k)
    # the rims of the lids, the fold over the upper one, a shadow under the lower
    (ux, uz), (dx, dz) = lash_lines(B)
    up, low = np.interp(AX, ux, uz), np.interp(AX, dx, dz)
    span = ss(ux[0] - 0.001, ux[0] + 0.003, AX) * ss(ux[-1] + 0.003, ux[-1] - 0.001, AX) * face * ss(0.03, 0.02, np.abs(Y - eye[1]))
    brown = (0.30, 0.19, 0.15)
    tone(brown, (0.62 if f else 0.50) * span * gs(Z, up + 0.0006, 0.0011 * k))
    tone(brown, 0.28 * span * gs(Z, low - 0.0005, 0.0009 * k))
    mid = np.clip((AX - ux[0]) / (ux[-1] - ux[0]), 0, 1)
    fold = up + (0.0040 + 0.0022 * np.sin(math.pi * mid ** 0.8)) * k
    tone((0.52, 0.32, 0.26), (0.42 if B.old else 0.34) * span * gs(Z, fold, 0.0010 * k))
    tone((0.98, 0.80, 0.68), 0.16 * span * gs(Z, (fold + up) / 2, 0.0012 * k))                 # light on the lid between them
    _complexion(B, tone, dark, face, X, Y, Z, lips, up, low, span, seam)
    # inside the mouth, where the lips don't quite shut
    dark((0.70 if f else 0.40) * face * ss(0.0030, 0.0055, Y - np.interp(AX, mx, mskin)) * gs(Z, seam, 0.003 * k) * ss(mw * 1.02, mw * 0.95, AX))
    if B.old:
        _weather(B, tone, dark, face, X, Y, Z, (ux, uz), (dx, dz))
    # fine variation, then spread the paint past the UV islands' edges
    rng = np.random.default_rng(2)
    rgb *= 1.0 + (blur2(rng.random((SKIN_N, SKIN_N)), 1.2) - 0.5)[..., None] * 0.06
    return mat


def _complexion(B, tone, dark, face, X, Y, Z, lips, up, low, span, seam):
    """What makes skin look like skin at the shop counter: colour that wanders, pores,
    shadow lying in the hollows and light on the ridges, a mouth with a line in it."""
    f, k, eye, tip = B.sex == "f", B.k, B.eye, B.nose_tip
    AX = np.abs(X)
    mw, _, mz = B.mouth
    n = X.shape[0]
    head = ss(B.chin_z - 0.09, B.chin_z - 0.01, Z)
    front = face * ss(-0.02, -0.06, Y - B.head_c[1])                        # (the neck and the ears have hollows enough of their own)
    ruddy, sallow, shade, light = (0.86, 0.47, 0.40), (0.88, 0.72, 0.55), (0.52, 0.29, 0.23), (1.0, 0.84, 0.72)
    # the three zones of a face: a yellower brow, a redder middle, a cooler jaw
    tone(sallow, 0.22 * face * ss(eye[2] + 0.020 * k, eye[2] + 0.045 * k, Z))
    tone(ruddy, (0.13 if f else 0.24) * face * gs(AX, 0.040 * k, 0.017 * k) * gs(Z, tip[2] + 0.007 * k, 0.015 * k))
    tone(ruddy, 0.22 * face * gs(X, 0, 0.012 * k) * gs(Z, tip[2] + 0.001 * k, 0.010 * k) * gs(Y, tip[1], 0.02))
    tone(ruddy, 0.12 * face * gs(X, 0, 0.018 * k) * gs(Z, B.chin_z + 0.014 * k, 0.010 * k))
    tone(ruddy, 0.22 * ss(B.ear_x - 0.022, B.ear_x - 0.006, AX) * gs(Z, eye[2] - 0.01, 0.04))
    if not f:                                                               # shaved this morning
        jaw = face * ss(tip[2] - 0.004 * k, tip[2] - 0.014 * k, Z + 0.35 * np.maximum(0.045 * k - AX, 0) * 0.0) * (1 - lips)
        tone((0.55, 0.47, 0.43), 0.20 * jaw * (0.8 + 0.2 * noise(n, 1.0, 21)).clip(0, 2))
    # light and shadow, from the shape itself: fine creases, then the big hollows
    fine, wide = hollows(B, 3), hollows(B, 40)
    calm = 1.0 - (0.75 if f else 0.3) * gs(AX, 0, 0.034 * k) * gs(Z, mz + 0.004 * k, 0.016 * k)      # (a shadow over the lip reads as a moustache)
    calm *= 1.0 - (0.8 if f else 0.55) * gs(AX, 0.019 * k, 0.011 * k) * gs(Z, eye[2] - 0.016 * k, 0.014 * k)   # (nor does it smudge down beside the nose)
    if not B.old:
        calm *= 1.0 - 0.85 * gs(AX, mw + 0.005 * k, 0.008 * k) * gs(Z, mz, 0.014 * k)
    tone(shade, 0.42 * calm * head * (0.15 + 0.85 * front) * ss(0.00012, 0.0011, fine))
    tone(light, 0.30 * head * (0.2 + 0.8 * front) * ss(0.00015, 0.0010, -fine))
    tone(shade, (0.12 if f else 0.25) * calm * front * ss(0.0004, 0.0060, wide))
    tone(light, 0.24 * front * ss(0.0010, 0.0080, -wide))
    # colour that wanders, pores, a few freckles
    warm, cool = noise(n, 26, 31), noise(n, 11, 32)
    tone(ruddy, 0.085 * np.clip(warm, 0, 2))
    tone(sallow, 0.085 * np.clip(-warm, 0, 2))
    tone(shade, 0.050 * np.clip(cool, 0, 2))
    tone(light, 0.060 * np.clip(-cool, 0, 2))
    pores = noise(n, 1.1, 33)
    tone(shade, 0.055 * head * np.clip(pores, 0, 2.5))
    tone(light, 0.045 * head * np.clip(-pores, 0, 2.5))
    rng = np.random.default_rng(34)
    at = np.nonzero(face > 0.05)
    fx, fz, left = X[at], Z[at], np.ones(len(at[0]))
    for _ in range(24 if f else 34):
        sx, sz = rng.normal(0, 0.030) * k, tip[2] + rng.normal(0.010, 0.011) * k
        left *= 1.0 - rng.uniform(0.10, 0.30) * gs(np.hypot(fx - sx, fz - sz), 0.0, rng.uniform(0.0005, 0.0010) * k)
    spots = np.zeros(X.shape)
    spots[at] = 1.0 - left
    tone((0.60, 0.37, 0.27), spots * face)
    # the mouth: the upper lip in its own shade, light on the lower, a dark line where they meet
    lip = (0.72, 0.30, 0.31) if f else (0.66, 0.39, 0.35)
    tone(lip, (0.40 if f else 0.34) * lips * ss(1.0, 0.72, AX / mw))
    tone((0.46, 0.20, 0.20), (0.10 if f else 0.22) * lips * ss(seam - 0.0003, seam + 0.0010, Z))
    tone((1.0, 0.72, 0.66), (0.30 if f else 0.16) * lips * gs(Z, seam - 0.0052 * k, 0.0018 * k) * gs(AX, 0, 0.013 * k))
    tone((0.30, 0.13, 0.12), (0.75 if f else 0.55) * face * gs(Z, seam, 0.0008 * k) * ss(mw + 0.003, mw - 0.004, AX) * ss(0.5, 0.0, Y - B.mouth[1]))
    tone(shade, (0.08 if f else 0.18) * face * gs(AX, mw + 0.002, 0.0026) * gs(Z, mz, 0.0032))
    # around the eyes: shade in the socket, a darker rim, light under the brow
    tone((0.56, 0.34, 0.30), (0.26 if f else 0.20) * face * gs(AX, eye[0], 0.017 * k) * gs(Z, eye[2] + 0.009 * k, 0.0055 * k))
    tone(shade, (0.06 if f else 0.13) * face * gs(AX, eye[0] - 0.015 * k, 0.006 * k) * gs(Z, eye[2] + 0.004 * k, 0.010 * k))
    tone((0.66, 0.42, 0.38), 0.24 * face * gs(AX, eye[0] - 0.004 * k, 0.012 * k) * gs(Z, eye[2] - 0.0105 * k, 0.0035 * k))
    tone((0.20, 0.12, 0.10), (0.62 if f else 0.34) * span * gs(Z, up + 0.0004, 0.0010 * k))


def _weather(B, tone, dark, face, X, Y, Z, upper, lower):
    """Years of sun and salt: ruddy cheeks and nose, crow's feet, bags, a furrowed brow,
    folds from the nose to the mouth, spots. Painted by where it is on the face."""
    k, eye, tip = B.k, B.eye, B.nose_tip
    AX = np.abs(X)
    mw, _, mz = B.mouth
    crease, ruddy = (0.44, 0.25, 0.20), (0.84, 0.40, 0.33)

    def groove(pts, w, amount, both=True):
        """A line through (x, z) points in face sizes from the eye's middle, thin at its ends."""
        x = AX if both else X
        best, along = np.full(X.shape, 9.0), np.zeros(X.shape)
        n = len(pts) - 1
        for i, ((x0, z0), (x1, z1)) in enumerate(zip(pts, pts[1:])):
            ex_, ez_ = x1 - x0, z1 - z0
            u = np.clip(((x - x0) * ex_ + (Z - z0) * ez_) / (ex_ * ex_ + ez_ * ez_), 0, 1)
            d = np.hypot(x - x0 - u * ex_, Z - z0 - u * ez_)
            along = np.where(d < best, (i + u) / n, along)
            best = np.minimum(best, d)
        taper = np.sin(math.pi * np.clip(along, 0.04, 0.96)) ** 0.5
        tone(crease, amount * face * taper * gs(best, 0.0, w * k))
        tone((0.98, 0.79, 0.67), 0.35 * amount * face * taper * gs(best, 0.0024 * k, w * k * 0.8))

    tone(ruddy, 0.30 * face * gs(AX, 0.040 * k, 0.017 * k) * gs(Z, tip[2] + 0.006 * k, 0.015 * k))
    tone(ruddy, 0.34 * face * gs(X, 0, 0.014 * k) * gs(Z, tip[2] + 0.002 * k, 0.012 * k) * gs(Y, tip[1], 0.022))
    tone(ruddy, 0.12 * face * gs(Z, eye[2] + 0.050 * k, 0.018 * k))
    ex, ez = float(upper[0][-1]), float(upper[1][-1])                       # the outer corner of the eye
    for dz0, dz1, L in ((0.002, 0.010, 0.017), (-0.001, 0.000, 0.019), (-0.004, -0.010, 0.017)):
        groove([(ex + 0.004 * k, ez + dz0 * k), (ex + (0.004 + L * 0.5) * k, ez + (dz0 + dz1) * 0.55 * k), (ex + (0.004 + L) * k, ez + dz1 * k)], 0.0009, 0.26)
    xs, zs = lower                                                          # bags under the eyes
    groove([(xs[1], zs[1] - 0.004 * k), (xs[5], zs[5] - 0.0085 * k), (xs[9], zs[9] - 0.0085 * k), (xs[-1], zs[-1] - 0.004 * k)], 0.0012, 0.42)
    dark(0.10 * face * gs(AX, eye[0] - 0.004 * k, 0.012 * k) * gs(Z, eye[2] - 0.014 * k, 0.005 * k))
    for h, w_, a in ((0.034, 0.030, 0.20), (0.043, 0.036, 0.24), (0.052, 0.032, 0.18)):       # the brow
        for s_ in (1.0, -1.0):
            groove([(s_ * -0.002 * k, eye[2] + (h - 0.001) * k), (s_ * w_ * 0.5 * k, eye[2] + (h + 0.002) * k), (s_ * w_ * k, eye[2] + (h - 0.002) * k)], 0.0010, a, both=False)
    groove([(0.0050 * k, eye[2] + 0.012 * k), (0.0062 * k, eye[2] + 0.020 * k), (0.0052 * k, eye[2] + 0.027 * k)], 0.0010, 0.40)      # between the brows
    nz = tip[2]
    groove([(0.0175 * k, nz + 0.004 * k), (mw * 0.92 + 0.004 * k, nz - 0.012 * k), (mw + 0.007 * k, mz + 0.001 * k), (mw + 0.006 * k, mz - 0.010 * k)], 0.0014, 0.36)   # nose to mouth
    rng = np.random.default_rng(11)
    for _ in range(26):                                                     # sun spots
        sx, sz, r_ = rng.uniform(-0.055, 0.055) * k, eye[2] + rng.uniform(-0.05, 0.065) * k, rng.uniform(0.0008, 0.0020) * k
        tone((0.62, 0.40, 0.29), rng.uniform(0.12, 0.30) * face * gs(np.hypot(X - sx, Z - sz), 0.0, r_))
    n = X.shape[0]
    blot = np.kron(blur2(rng.random((n // 8, n // 8)), 2.0), np.ones((8, 8)))
    blot = blur2((blot - blot.mean()) / max(blot.std(), 1e-6), 3.0)
    tone(ruddy, 0.09 * face * np.clip(blot, 0, 2))


def build_lashes(B):
    """Eyelashes, from MakeHuman's own: a thin dark fringe on the upper lid, less on the
    lower. Cut short on a man."""
    f = B.sex == "f"
    t, fresh = texture("lashes", 64, (0.13, 0.09, 0.08))
    p = Part("Body_Lashes", B, material("angler_lashes_soft", t))
    if fresh:
        v = (np.arange(64) + 0.5) / 64
        t.m[:] = (ss(1.0, 0.35, v)[:, None] * (0.72 + 0.28 * (np.arange(64) % 8 < 5)))
    length = {"1": 0.85, "2": 0.45} if f else {"1": 0.50, "2": 0.22}
    for s in ("l", "r"):
        gs_ = ["helper-%s-eyelashes-%s" % (s, n) for n in ("1", "2")]
        if B.v[B.base.groups[gs_[0]]][:, 2].mean() < B.v[B.base.groups[gs_[1]]][:, 2].mean():
            gs_ = gs_[::-1]
        eye = B.v[B.base.groups["helper-%s-eye" % s]].mean(0)
        for g, n in zip(gs_, ("1", "2")):
            ids = B.base.groups[g]
            q = B.v[ids]
            y0, y1 = q[:, 1].max(), q[:, 1].min()
            d = np.linalg.norm(q - eye, axis=1)
            u = (d - d.min()) / max(np.ptp(d), 1e-6)                 # 0 at the lid, 1 at the tips
            near = q[np.argmin(np.where(u[None, :] < 0.35, np.linalg.norm(q[:, None] - q[None], axis=2), 9.0), axis=1)]
            pts = near + (q - near) * length[n]
            at = {int(i): j for j, i in enumerate(p.add(pts, HEAD_W))}
            i0 = len(p.v) - len(pts)
            index = {int(v_): i0 + j for j, v_ in enumerate(ids)}
            for f_, g_ in zip(B.base.f, B.base.g):
                if g_ == g:
                    for quad in (f_, f_[::-1]):                       # (seen from both sides)
                        p.f.append(tuple(index[i] for i in quad))
                        p.fuv.append([((B.v[i][0] * 60.0) % 1.0, float(u[index[i] - i0]) * 0.96 + 0.02) for i in quad])
    return p


def build_skin(B, region):
    p = Part("Body_" + region, B, skin_texture(B))
    faces = [B.faces[i] for i in _regions(B)[region]]
    used = sorted(set(i for f, _ in faces for i in f))
    index = {v: n for n, v in enumerate(used)}
    p.v = [B.v[i] for i in used]
    p.w = [B.base.w[i] for i in used]
    if not hasattr(B, "normals"):
        B.normals = _vertex_normals(B.v_soft, B.faces)
    p.custom_normals = B.normals[used]
    vt = B.base.vt
    for f, ft in faces:
        p.f.append(tuple(index[i] for i in f))
        p.fuv.append([tuple(vt[k]) for k in ft])
    return p


def _mhclo(B, name):
    """A MakeHuman fitted asset (.mhclo + .obj): its vertices placed on this body."""
    folder = os.path.join(core.MH, "eyes")
    bind, scale = [], {}
    on = False
    for line in open(os.path.join(folder, name + ".mhclo")):
        q = line.split()
        if not q:
            continue
        if q[0] in ("x_scale", "y_scale", "z_scale"):
            scale[q[0][0]] = (int(q[1]), int(q[2]), float(q[3]))
        elif q[0] == "verts":
            on = True
        elif on and len(q) == 9:
            bind.append([float(x) for x in q])
        elif on and len(q) == 1:
            bind.append([float(q[0]), 0, 0, 1, 0, 0, 0, 0, 0])
    bind = np.array(bind)
    v = B.v
    # offsets are in MakeHuman's axes (x, up, front), scaled to this body
    s = {}
    for ax, (i, j, size) in scale.items():
        s[ax] = np.linalg.norm(v[i] - v[j]) / size
    idx = bind[:, :3].astype(int)
    pts = (v[idx] * bind[:, 3:6, None]).sum(1)
    pts += np.stack([bind[:, 6] * s["x"], -bind[:, 8] * s["z"], bind[:, 7] * s["y"]], axis=1)
    VT, F, FT = [], [], []
    for line in open(os.path.join(folder, name + ".obj")):
        q = line.split()
        if not q:
            continue
        if q[0] == "vt":
            VT.append((float(q[1]), float(q[2])))
        elif q[0] == "f":
            c = [x.split("/") for x in q[1:]]
            F.append([int(x[0]) - 1 for x in c])
            FT.append([int(x[1]) - 1 for x in c])
    return pts, VT, F, FT


def build_eyes(B):
    p = Part("Body_Eyes", B, material("angler_eyes", rough=0.25))
    pts, VT, F, FT = _mhclo(B, "high-poly")
    p.add(pts, {"Head": 1})
    for f, ft in zip(F, FT):
        uv = np.array([VT[k] for k in ft])
        if np.hypot(uv[:, 0] - 0.934, uv[:, 1] - 0.066).max() < 0.08:
            continue                                       # (the clear cornea shell: the game draws no glass)
        p.f.append(tuple(f))
        p.fuv.append([tuple(x) for x in uv])
    return p


# ---------------------------------------------------------------- cloth helpers

def cols(n, a0=0.0, a1=1.0):
    """n columns round a loop (or n + 1 across a0..a1 when it is not the whole way)."""
    if a0 == 0.0 and a1 == 1.0:
        return np.arange(n) / n
    return a0 + (a1 - a0) * np.arange(n + 1) / n


def wrap_sheet(p, tube, strip, rows, n, w, a0=0.0, a1=1.0, flip=False):
    """A sheet round (part of) a tube. Each row is (c, m), (c, m, loose),
    (c, m, loose, uv_c) or (c, m, loose, uv_c, scale): numbers, or arrays / functions of `a` for a row that is not
    level. uv_c is where the row sits on the strip when that differs from c (a hem
    rolled under still shows the cloth of its edge)."""
    A = cols(n, a0, a1)
    loop = a0 == 0.0 and a1 == 1.0
    val = lambda x: np.broadcast_to(np.asarray(x(A) if callable(x) else x, dtype=np.float64), A.shape)
    pts, uvs = [], []
    Auv = np.append(A, 1.0) if loop else A
    for row in rows:
        c, m = val(row[0]), val(row[1])
        loose = val(row[2]) if len(row) > 2 else np.zeros_like(A)
        cu = val(row[3]) if len(row) > 3 and row[3] is not None else c
        sc = val(row[4]) if len(row) > 4 else 1.0
        pts.append(tube.pt(A, c, m, loose, sc))
        uvs.append(strip.uv(Auv, np.append(cu, cu[0]) if loop else cu))
    ids = p.sheet(np.array(pts), np.array(uvs), w, loop=loop, flip=flip)
    return ids


def rolled(c, m, s, r=0.004, lip=0.012, loose=0.0):
    """Rows that finish an edge at c: the cloth (m outside the body) rounds over a hem
    r thick and tucks back under. s = +1 when the cloth lies on the low-c side."""
    out = []
    for phi in (0.0, 0.6, 1.2, 1.9, 2.5, math.pi):
        out.append((_add(c, s * r * math.sin(phi)), _add(m, -r * (1 - math.cos(phi))), loose, c))
    out.append((_add(c, -s * lip), _add(m, -2 * r - 0.003), loose, c))
    return out


def _add(x, d):
    if callable(x):
        return lambda A: np.asarray(x(A)) + d
    return np.asarray(x) + d


def band(c0, c1, m, rise, n=5, loose=0.0):
    """Rows for a raised band (rib collar, waistband, cuff) from c0 to c1: a rounded
    welt standing `rise` proud of m."""
    out = []
    for i in range(n + 1):
        t = i / n
        out.append((c0 + (c1 - c0) * t, m + rise * math.sin(math.pi * t) ** 0.6, loose))
    return out


def lerp_rows(c0, c1, n, m, loose=0.0, ease=False):
    """n + 1 evenly spaced rows from c0 to c1; m and loose may be functions of (t, A)."""
    out = []
    for i in range(n + 1):
        t = i / n
        tt = 1.0 - (1.0 - t) ** ease if ease else t
        cc = (lambda A, t=tt: _val(c0, A) + (_val(c1, A) - _val(c0, A)) * t)
        mm = (lambda A, t=tt: m(t, A)) if callable(m) else m
        ll = (lambda A, t=tt: loose(t, A)) if callable(loose) else loose
        out.append((cc, mm, ll))
    return out


def _val(x, A):
    return np.asarray(x(A) if callable(x) else x, dtype=np.float64)


# ---------------------------------------------------------------- tops

SHIRT_HEM = 0.955
NECK_BACK = 1.500          # where a crew collar sits at the nape


def neckline(drop=0.045, back=NECK_BACK, width=0.16):
    """Height of a neckline round the trunk: `back` at the nape, `drop` lower in front."""
    return lambda A: back - drop * gs(wrap(A - FRONT), 0.0, width)


def shirt_rows(hem, neck, m, hem_loose=0.0, n=60):
    """Rows up the trunk from a hem to a neckline, closer together over the shoulders
    (where the cloth lies nearly flat)."""
    return lerp_rows(hem, neck, n, m, lambda t, A: hem_loose * (1 - t) ** 2, ease=1.7)


def _sleeve(p, B, strip, end, m, loose_end=0.010, start=0.135, cuff=None, n=40):
    """A sleeve on the left arm from the armhole out to `end`; mirrored by the caller."""
    def loose(t, A):
        return loose_end * t * t
    rows = lerp_rows(start, end, max(4, int((end - start) / 0.014)), m, loose)
    if cuff is None:
        rows += [(r[0], r[1], loose_end, r[3]) for r in rolled(end, m, +1)]
    else:
        rows += cuff
    wrap_sheet(p, B.arm_d, strip, rows, n, "arm")


def build_tee(B, long=False):
    name = "longsleeve" if long else "tee"
    t, fresh = texture(name)
    body, sl, col = strips(t, fresh, dict(h=560, c0=0.93, c1=1.53, girth=1.0), dict(h=400, c0=0.10, c1=0.76, girth=0.34),
                           dict(h=48, c0=0.0, c1=0.03, girth=0.45))
    p = Part("Top_LongSleeve" if long else "Top_Tee", B, material("angler_" + name, t))
    m = 0.008
    neck = neckline()
    hem_loose = 0.006
    rows = list(reversed(rolled(SHIRT_HEM, m, -1, loose=hem_loose)))
    rows += shirt_rows(SHIRT_HEM, neck, m, hem_loose)[1:]
    wrap_sheet(p, B.torso_d, body, rows, 80, "trunk")
    # rib collar: a rounded band standing on the neckline, tucked in at the top
    crew = [(_add(neck, 0.018 * i / 5), m + 0.0035 * math.sin(math.pi * i / 5) ** 0.6, 0.0, 0.03 * i / 5) for i in range(6)]
    crew.append((_add(neck, 0.012), m - 0.008, 0.0, 0.03))
    wrap_sheet(p, B.torso_d, col, crew, 80, "trunk")
    v0, f0 = len(p.v), len(p.f)
    end = 0.705 if long else 0.335
    cuff = None
    if long:                                               # a snug rib cuff
        cuff = [(end + 0.004, m - 0.002, 0.0), (end + 0.012, m + 0.001, 0.0), (end + 0.040, m + 0.001, 0.0),
                (end + 0.046, m - 0.002, 0.0), (end + 0.040, m - 0.008, 0.0)]
    _sleeve(p, B, sl, end, m, loose_end=0.002 if long else 0.007, cuff=cuff)
    p.mirror(v0, f0)
    # --- paint
    body.shade(lambda A, C: 1.0 - 0.10 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))     # the flanks sit in shade
    body.seam(0.0, SHIRT_HEM + 0.016, 1.0, SHIRT_HEM + 0.016, k=0.86, stitch=True, off=-0.004)
    sl.seam(0.0, end - 0.018, 1.0, end - 0.018, k=0.86, stitch=True) if not long else None
    sl.folds(8 if long else 3, 0.08, seed=4, c0=0.25, c1=end - 0.03, slant=0.5)
    if long:
        sl.paint(sl.band(end + 0.008, end + 0.05), k=0.90)
        sl.shade(lambda A, C: 1.0 - 0.10 * ((np.floor(A * 90) % 2) * ss(end + 0.006, end + 0.010, C)))
    col.shade(lambda A, C: 0.93 - 0.08 * (np.floor(A * 150) % 2))
    if fresh:
        t.grain(0.05, 7)
    return p


def build_longsleeve(B):
    return build_tee(B, long=True)


# ---------------------------------------------------------------- pieces sewn on

def pillow(p, tube, strip, a, c, w, h, m, depth, wsrc, bevel=0.006, nu=6, nv=6):
    """A raised patch on a garment (a pocket, a flap, a buckle): w by h metres centred
    on (a, c), standing `depth` proud of the cloth at m, its edges rounded over `bevel`.
    It takes its colour from the same place on the garment's strip."""
    girth = tube.girth(c, m)

    def axis(n, size):
        b = min(bevel / size, 0.25)
        return np.concatenate([[0.0, b * 0.35, b * 0.7], np.linspace(b, 1 - b, n + 1), [1 - b * 0.7, 1 - b * 0.35, 1.0]])

    U, V = axis(nu, w), axis(nv, h)
    A = a + (U - 0.5) * w / girth
    C = c + (V - 0.5) * h
    d = np.minimum(np.minimum(U, 1 - U)[None, :] * w, np.minimum(V, 1 - V)[:, None] * h)
    prof = np.sin(np.clip(d / bevel, 0, 1) * math.pi / 2)
    AA, CC = np.meshgrid(A, C)
    pts = tube.pt(AA, CC, m - 0.002 + (depth + 0.002) * prof)
    p.sheet(pts, strip.uv(AA, CC), wsrc)


def stud(p, tube, strip, a, c, m, r, h, wsrc, n=10):
    """A button or rivet: a low dome of radius r on the cloth, coloured by the strip at its centre."""
    e = 0.002
    c0 = tube.pt(a, c, m)
    ta = tube.pt(a + e, c, m) - tube.pt(a - e, c, m)
    ta /= np.linalg.norm(ta)
    nr = tube.normal(a, c)
    tc = np.cross(nr, ta)
    uv = strip.uv(a, c)[()]
    ang = TAU * np.arange(n) / n
    ring = lambda rr, hh: c0 + nr * hh + rr * (np.cos(ang)[:, None] * ta + np.sin(ang)[:, None] * tc)
    pts = np.array([ring(r, -0.001), ring(r, h * 0.6), ring(r * 0.72, h)])
    ids = p.sheet(pts, np.broadcast_to(uv, (3, n + 1, 2)), wsrc, loop=True)
    p.fan(ids[-1], c0 + nr * h, uv, wsrc)


def shoulder_path(T, x, m, zf, zb, n=16, m_top=None):
    """Points over the left shoulder at side offset x: up the front of the trunk from
    height zf, over the top and down the back to zb (m outside the body at its ends,
    m_top over the shoulder)."""
    m_top = m if m_top is None else m_top
    m_end = m
    lo, hi = max(zf, zb), 1.57
    for _ in range(24):
        mid = (lo + hi) / 2
        if float(T.pt(0.0, mid, m_top)[0]) > x:
            lo = mid
        else:
            hi = mid
    ztop = lo - 0.0015
    out = []
    for i in range(n):
        m = m_end + (m_top - m_end) * float(ss(0.0, 0.55, i / (n - 1)))
        z = zf + (ztop - zf) * (1 - (1 - i / (n - 1)) ** 2)
        out.append(T.pt(T.find(z, x, 0.75, 1.0, 0, m), z, m))
    for i in range(n - 1, -1, -1):
        m = m_end + (m_top - m_end) * float(ss(0.0, 0.55, i / (n - 1)))
        z = zb + (ztop - zb) * (1 - (1 - i / (n - 1)) ** 2)
        out.append(T.pt(T.find(z, x, 0.25, 0.0, 0, m), z, m))
    return np.array(out)


def strap(p, B, strip, x, w, m, zf, zb, n=16, m_top=None):
    """A strap over the left shoulder, w wide, from the front at zf to the back at zb.
    Returns its centre line (for buckles). The strip's c is metres along it."""
    T = B.torso
    inner, outer = shoulder_path(T, x - w / 2, m, zf, zb, n, m_top), shoulder_path(T, x + w / 2, m, zf, zb, n, m_top)
    mid = (inner + outer) / 2
    d = np.gradient(mid, axis=0)
    nr = np.cross(outer - inner, d)
    nr /= np.linalg.norm(nr, axis=1, keepdims=True)
    lift = nr * 0.0025
    pts = np.stack([inner - lift * 0.6, inner + lift, mid + lift * 1.5, outer + lift, outer - lift * 0.6], axis=1)
    L = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(mid, axis=0), axis=1))])
    A = np.array([0.0, 0.08, 0.5, 0.92, 1.0])
    uv = strip.uv(A[None, :], L[:, None])
    p.sheet(pts, uv, "trunk")
    return mid, nr, (outer - inner) / np.linalg.norm(outer - inner, axis=1, keepdims=True), L


def plate(p, centre, ex, ey, nr, w, h, thick, strip, a, c, wsrc, bevel=0.002):
    """A small flat fitting (a buckle) at `centre`: w along ex, h along ey, standing
    `thick` along nr; coloured by the strip at (a, c)."""
    U = np.array([0.0, bevel / w, 1 - bevel / w, 1.0])
    V = np.array([0.0, bevel / h, 1 - bevel / h, 1.0])
    pts = np.zeros((4, 4, 3))
    for j, v in enumerate(V):
        for i, u in enumerate(U):
            edge = (i in (0, 3)) or (j in (0, 3))
            pts[j, i] = centre + ex * (u - 0.5) * w + ey * (v - 0.5) * h + nr * (0.0 if edge else thick)
    uv = strip.uv(a, c)[()]
    p.sheet(pts, np.broadcast_to(uv, (4, 4, 2)), wsrc)


def cut_edge(strip, cut, width=0.006, k=0.84):
    """Cuts `cut` (a 0..1 mask) out of a strip and darkens a binding along the new edge."""
    if isinstance(strip, Null):
        return
    px = max(1.0, width / strip.px)
    near = blur2(np.clip(cut, 0, 1), px * 0.6, loop_x=strip.loop)
    strip.paint(ss(0.02, 0.30, near) * (1 - cut), k=k)
    strip.paint(cut, cut=True)


def strip_points(strip, tube, m):
    """Where each texel of a strip sits on the body (h, w, 3)."""
    return tube.pt(strip.A, strip.C, m)


# ---------------------------------------------------------------- more tops

def spread(vals, hit, n=10):
    """Fills texels no face covers from their covered neighbours (n texels out), so
    the edges of the UV islands do not blend with nothing."""
    vals = [v.copy() for v in vals]
    hit = hit.copy()
    for _ in range(n):
        tot = np.zeros(hit.shape)
        acc = [np.zeros_like(v) for v in vals]
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            h = np.roll(hit, (dy, dx), (0, 1))
            tot += h
            for a, v in zip(acc, vals):
                a += np.roll(v, (dy, dx), (0, 1)) * (h[..., None] if v.ndim == 3 else h)
        new = (~hit) & (tot > 0)
        for a, v in zip(acc, vals):
            v[new] = a[new] / (tot[new][..., None] if v.ndim == 3 else tot[new])
        hit |= new
    return vals


def build_tank(B):
    """A rib-knit tank top. It is the trunk's own skin grown outward (so it moves with
    the body exactly and nothing pokes through), hanging straight where a body is
    hollow below the chest; the neck, armholes and hem are cut out of it by the
    texture, which is laid out like the skin's."""
    base, T = B.base, B.torso
    sz = B.rest[P + "LeftArm"][2]
    arm = B.w_arm_l + B.w_arm_r
    leg = B.w_leg_l + B.w_leg_r
    t, fresh = texture("tank", SKIN_N)
    p = Part("Top_Tank", B, material("angler_tank", t))
    kept_ids = []
    keep = [(f, ft) for f, ft in B.faces
            if arm[f].mean() < 0.97 and B.v[f][:, 0].__abs__().mean() < 0.26 and B.w_head[f].mean() < 0.25 and leg[f].mean() < 0.8 and B.v[f][:, 2].mean() > SHIRT_HEM - 0.05]
    used = sorted(set(i for f, _ in keep for i in f))
    index = {v: n for n, v in enumerate(used)}
    nr = _vertex_normals(B.v, B.faces)[used]
    v0 = B.v[used]
    # ironed: cloth does not follow every dimple
    nb = [[] for _ in used]
    for f, _ in keep:
        for k in range(len(f)):
            nb[index[f[k]]].append(index[f[(k + 1) % len(f)]])
            nb[index[f[(k + 1) % len(f)]]].append(index[f[k]])
    q = v0.copy()
    for _ in range(36):
        q = 0.5 * q + 0.5 * np.array([q[n].mean(0) if n else q[i] for i, n in enumerate(nb)])
    out = np.einsum("ij,ij->i", q - v0, nr)
    q = q + nr * np.maximum(0.0, 0.0015 - out)[:, None]            # never under the skin
    z = v0[:, 2]
    m = 0.0055
    fold = ss(0.04, 0.30, arm[used])                        # by the armpit the skin bunches when the arm comes down
    shell = q + nr * (m + 0.0045 * fold)[:, None]
    # below the chest it hangs on the trunk's convex outline
    cen = np.stack([np.interp(z, T.cs, T.cen[:, 0]), np.interp(z, T.cs, T.cen[:, 1])], 1)
    du, dv = shell[:, 0] - cen[:, 0], shell[:, 1] - cen[:, 1]
    r = np.hypot(du, dv)
    a = np.arctan2(dv, du) / TAU
    loose = 0.011 * ss(SHIRT_HEM + 0.11, SHIRT_HEM + 0.01, z)
    r2 = np.maximum(r, T.radius(a, z) + m) + loose
    k = ss(sz - 0.10, sz - 0.17, z)
    k = np.maximum(k, ss(sz - 0.035, sz - 0.10, z) * ss(0.135, 0.095, np.abs(v0[:, 0])) * (v0[:, 1] < cen[:, 1])) * (r > 1e-4)   # and across the chest
    scale = 1.0 + (r2 / np.maximum(r, 1e-4) - 1.0) * k
    shell[:, 0], shell[:, 1] = cen[:, 0] + du * scale, cen[:, 1] + dv * scale
    shell += nr * np.maximum(0.0, 0.004 + 0.0045 * fold - np.einsum("ij,ij->i", shell - v0, nr))[:, None]
    p.v = list(shell)
    p.w = [base.w[i] for i in used]
    vt = base.vt
    for f, ft in keep:
        p.f.append(tuple(index[i] for i in f))
        p.fuv.append([tuple(vt[k]) for k in ft])
    if fresh:
        pos, hit, fid = raster(B)
        X, Y, Z = np.abs(pos[..., 0]), pos[..., 1], pos[..., 2]
        cy = np.interp(Z, T.cs, T.cen[:, 1])
        front = ss(0.02, -0.02, Y - cy - 0.02)
        arm_x = 0.138 + 0.095 * ss(sz + 0.01, sz - 0.095, Z)                 # armholes: to a hand under the arm, wide straps
        cut = ss(-0.001, 0.001, X - arm_x) * ss(sz - 0.105, sz - 0.095, Z)
        zn = (sz + 0.070) + (-0.005 - 0.070) * front                          # the scoop: a hand below the pit of the neck in front, high at the back
        neck_w = 0.072 * np.sqrt(np.clip((Z - zn) / 0.05, 0.0, 1.0))
        cut = np.maximum(cut, ss(0.001, -0.001, X - neck_w) * (Z > zn))
        cut = np.maximum(cut, ss(0.001, -0.001, Z - SHIRT_HEM))
        kept_ids = [fi for fi, (f, ft) in zip(B.face_ids, B.faces)
                    if arm[f].mean() < 0.97 and np.abs(B.v[f][:, 0]).mean() < 0.26 and B.w_head[f].mean() < 0.25 and leg[f].mean() < 0.8 and B.v[f][:, 2].mean() > SHIRT_HEM - 0.05]
        cut = np.maximum(cut, ~np.isin(fid, kept_ids))                        # (the game also hides the skin wherever this texture is not cut)
        cut = np.where(hit, cut, 0.0)
        ang = np.arctan2(Y - cy, pos[..., 0]) / TAU
        rgb = t.a
        rgb *= (0.97 - 0.06 * (np.floor(ang * 150) % 2))[..., None]           # rib knit
        rgb *= (1.0 - 0.08 * (gs(wrap(ang), 0, 0.05) + gs(wrap(ang - 0.5), 0, 0.05)))[..., None]
        near = blur2(np.clip(cut, 0, 1), 5.0)
        rgb *= (1.0 - 0.18 * ss(0.02, 0.30, near) * (1 - cut))[..., None]     # binding along the cut edges
        rgb *= (1.0 - 0.14 * gs(Z, SHIRT_HEM + 0.014, 0.0012))[..., None]
        al = TINT * (1.0 - np.clip(cut, 0, 1))
        rgb2, al2 = spread([rgb, al], hit, 12)
        t.a[:] = rgb2
        t.m[:] = al2
        t.grain(0.04, 6)
    return p


def _collar(p, B, strip, neck, m, gap=0.010, stand=0.024, leaf=0.034, point=0.030, n=64):
    """A shirt collar: a stand up the neck from the neckline, folded over into a leaf
    that runs to points at the front. Open by `gap` (round the neck, 0..1) at the throat."""
    a0, a1 = FRONT + gap, FRONT + 1.0 - gap
    front = lambda A: ss(0.10, 0.0, np.abs(wrap(A - FRONT)))            # 1 at the points
    rows = [(neck, m + 0.001, 0.0, 0.000),
            (_add(neck, stand * 0.6), m + 0.002, 0.0, 0.012),
            (_add(neck, stand), m + 0.004, 0.0, 0.020),
            (_add(neck, stand + 0.004), m + 0.009, 0.0, 0.026),
            (_add(neck, stand - 0.002), m + 0.013, 0.0, 0.032),
            (lambda A: neck(A) + stand - leaf * 0.5 - point * 0.4 * front(A), lambda A: m + 0.016 + 0.004 * front(A), 0.0, 0.046),
            (lambda A: neck(A) + stand - leaf - point * front(A), lambda A: m + 0.017 + 0.010 * front(A), 0.0, 0.060)]
    wrap_sheet(p, B.torso_d, strip, rows, n, "trunk", a0=a0, a1=a1)


def build_flannel(B):
    """A flannel shirt: fold-over collar, button placket, two flapped chest pockets,
    a shirt-tail hem, and sleeves rolled to the elbow."""
    t, fresh = texture("flannel")
    body, sl, col = strips(t, fresh, dict(h=560, c0=0.90, c1=1.53, girth=1.0), dict(h=360, c0=0.10, c1=0.62, girth=0.36),
                           dict(h=96, c0=0.0, c1=0.06, girth=0.42))
    p = Part("Top_Flannel", B, material("angler_flannel", t))
    m = 0.011
    T = B.torso_d
    neck = neckline(drop=0.050)
    tail = lambda A: SHIRT_HEM - 0.012 - 0.022 * (gs(wrap(A - FRONT), 0, 0.13) + gs(wrap(A - 0.25), 0, 0.13))   # shirt tails
    rows = list(reversed(rolled(tail, m, -1, loose=0.007)))
    rows += shirt_rows(tail, neck, m, 0.007)[1:]
    wrap_sheet(p, T, body, rows, 80, "trunk")
    _collar(p, B, col, neck, m)
    buttons = [0.985, 1.075, 1.165, 1.255, 1.345]
    for bz in buttons:
        stud(p, T, body, FRONT, bz, m + 0.0015, 0.0058, 0.0022, "trunk")
    pocket_a, pocket_c = 0.092, 1.318
    for s in (-1, 1):
        a = FRONT + s * pocket_a
        pillow(p, T, body, a, pocket_c, 0.105, 0.118, m, 0.0035, "trunk", bevel=0.005)
        pillow(p, T, body, a, pocket_c + 0.042, 0.111, 0.040, m + 0.003, 0.0035, "trunk", bevel=0.004)
        stud(p, T, body, a, pocket_c + 0.034, m + 0.0065, 0.0050, 0.002, "trunk")
    # sleeves, rolled: the cuff is three turns of cloth
    v0, f0 = len(p.v), len(p.f)
    end = 0.500
    roll = [(end - 0.004, m + 0.002, 0.0), (end, m + 0.010, 0.0), (end + 0.014, m + 0.013, 0.0), (end + 0.034, m + 0.013, 0.0),
            (end + 0.046, m + 0.011, 0.0), (end + 0.050, m + 0.004, 0.0), (end + 0.044, m - 0.004, 0.0)]
    _sleeve(p, B, sl, end, m, loose_end=0.004, cuff=roll)
    p.mirror(v0, f0)
    # --- paint
    body.plaid(0.062)
    sl.plaid(0.062)
    col.plaid(0.062)
    body.shade(lambda A, C: 1.0 - 0.12 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))
    body.paint(body.rect(FRONT - 0.017, FRONT + 0.017, 0.90, 1.53), k=0.90)                 # button placket
    for s in (-1, 1):
        body.seam(FRONT + s * 0.017, 0.90, FRONT + s * 0.017, 1.53, k=0.62, stitch=True, off=-s * 0.004)
    for bz in buttons:
        body.paint(body.disc(FRONT, bz, 0.0085), col=CREAM, fixed=True)
        body.paint(body.disc(FRONT, bz, 0.0022), col=mul(CREAM, 0.6), fixed=True)
    for s in (-1, 1):
        a = FRONT + s * pocket_a
        body.paint(body.box(a, pocket_c + 0.034, 0.016, 0.016, r=0.008), col=CREAM, fixed=True)
        w = 0.105 / 2 / body.girth
        body.paint(body.poly([(a - w, pocket_c + 0.022), (a - w, pocket_c - 0.059), (a + w, pocket_c - 0.059), (a + w, pocket_c + 0.022)],
                             0.0012, 0.0006, dash=(0.0035, 0.002)), k=0.72)
        body.paint(body.rect(a - w * 1.08, a + w * 1.08, pocket_c + 0.020, pocket_c + 0.024), k=0.6)   # under the flap
    body.seam(0.02, 1.415, 0.48, 1.415, k=0.62, stitch=True, off=-0.004)                     # back yoke
    body.paint(body.line(0.25, 1.20, 0.25, 1.415, 0.003), k=0.75)                            # box pleat
    sl.shade(lambda A, C: 1.0 - 0.14 * gs(wrap(A - 0.25), 0, 0.12))
    sl.paint(sl.band(end - 0.002, 0.62), col=(0.97, 0.95, 0.93), k=0.42)                     # the paler inside, turned out
    for c in (end + 0.016, end + 0.032):
        sl.paint(sl.line(0.0, c, 1.0, c, 0.0016), k=0.74)
    sl.folds(8, 0.09, seed=4, c0=0.30, c1=end - 0.02, slant=0.6)
    col.shade(lambda A, C: 1.0 - 0.10 * ss(0.030, 0.020, C))
    col.paint(col.line(0.0, 0.056, 1.0, 0.056, 0.0012, 0.0006, dash=(0.0035, 0.002)), k=0.75)
    if fresh:
        t.weave(0.035, 3)
        t.grain(0.06, 5)
    return p


# ---------------------------------------------------------------- vest and jacket

def build_vest(B):
    """A fishing vest: short, zipped, cut away at the arms and neck, hung with pockets."""
    t, fresh = texture("vest")
    body, = strips(t, fresh, dict(h=1000, c0=1.00, c1=1.53, girth=1.06))
    p = Part("Vest_Fishing", B, material("angler_vest", t))
    m = 0.026
    T = B.torso_d
    hem = 1.035
    rows = list(reversed(rolled(hem, m, -1, loose=0.006)))
    rows += shirt_rows(hem, 1.525, m, 0.006, n=60)[1:]
    wrap_sheet(p, T, body, rows, 96, "trunk")
    # pockets: two rows a side, each with a flap, and one big one across the back
    pockets = []
    for s in (-1, 1):
        pockets += [(FRONT + s * 0.058, 1.105, 0.088, 0.105, 0.009), (FRONT + s * 0.150, 1.110, 0.074, 0.095, 0.008),
                    (FRONT + s * 0.062, 1.262, 0.078, 0.078, 0.007)]
    for a, c, w, h, d in pockets:
        pillow(p, T, body, a, c, w, h, m, d, "trunk", bevel=0.006)
        pillow(p, T, body, a, c + h * 0.34, w + 0.006, h * 0.36, m + d * 0.75, 0.004, "trunk", bevel=0.004)
        stud(p, T, body, a, c + h * 0.24, m + d * 0.75 + 0.004, 0.0048, 0.002, "trunk")
    pillow(p, T, body, 0.25, 1.17, 0.26, 0.19, m, 0.006, "trunk", bevel=0.008, nu=12)
    stud(p, T, body, 0.25, 1.40, m + 0.001, 0.011, 0.003, "trunk")                           # D-ring patch
    if fresh:
        Pt = strip_points(body, T, m)
        X, Y, Z = np.abs(Pt[..., 0]), Pt[..., 1], Pt[..., 2]
        sz = B.rest[P + "LeftArm"][2]
        cy = np.interp(Z, B.torso.cs, B.torso.cen[:, 1])
        front = Y < cy
        arm_x = 0.118 + 0.12 * ss(sz - 0.04, sz - 0.165, Z)
        cut = ss(-0.001, 0.001, X - arm_x) * ss(sz - 0.175, sz - 0.165, Z)
        vee = np.where(front, np.clip((Z - (sz - 0.150)) * 0.52, 0.0, 0.074), 0.074 * np.sqrt(np.clip((Z - (sz + 0.012)) / 0.03, 0, 1)))
        cut = np.maximum(cut, ss(0.001, -0.001, X - vee) * (Z > np.where(front, sz - 0.150, sz + 0.012)))
        body.shade(lambda A, C: 1.0 - 0.12 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))
        body.paint(body.line(FRONT, hem, FRONT, 1.53, 0.007), k=0.78)                         # zip
        body.paint(body.line(FRONT, hem, FRONT, 1.53, 0.0032), col=DARK, fixed=True)
        body.paint(body.line(FRONT, hem, FRONT, 1.53, 0.0032, dash=(0.0015, 0.0015)), col=STEEL, k=0.5, fixed=True)
        for a, c, w, h, d in pockets:
            wa = w / 2 / body.girth
            body.paint(body.box(a, c, w, h, r=0.004), k=0.95)
            body.paint(body.box(a, c + h * 0.34, w + 0.006, h * 0.36, r=0.003), k=0.93)
            body.paint(body.line(a - wa, c + h * 0.16, a + wa, c + h * 0.16, 0.0025), k=0.62)  # the flap's shadow
            body.paint(body.disc(a, c + h * 0.24, 0.006), col=DARK, fixed=True)
        body.paint(body.box(0.25, 1.17, 0.26, 0.19, r=0.006), k=0.94)
        body.paint(body.line(0.25 - 0.11, 1.245, 0.25 + 0.11, 1.245, 0.0045), k=0.7)          # its zip
        body.paint(body.disc(0.25, 1.40, 0.0125), col=STEEL, fixed=True)
        body.paint(body.disc(0.25, 1.40, 0.0065), col=mul(NEUTRAL, 0.7), fixed=False)
        fa = FRONT + 0.088                                                                   # fleece fly patch, left chest
        body.paint(body.box(fa, 1.336, 0.058, 0.036, r=0.008), col=(0.90, 0.87, 0.78), fixed=True)
        rng = np.random.default_rng(4)
        body.paint(body.box(fa, 1.336, 0.058, 0.036, r=0.008) * (rng.random(body.A.shape) < 0.35), k=0.86)
        body.seam(0.0, hem + 0.016, 1.0, hem + 0.016, k=0.8, stitch=True, off=-0.004)
        body.seam(0.0, 1.03, 0.0, 1.30, k=0.8)
        body.seam(0.5, 1.03, 0.5, 1.30, k=0.8)
        cut_edge(body, cut, 0.009, 0.72)
        t.weave(0.03, 3)
        t.grain(0.05, 12)
    return p


def build_jacket(B):
    """A rain jacket: hip length, a stand collar, a storm flap over the zip, flapped
    hand pockets and elastic cuffs."""
    t, fresh = texture("jacket")
    body, sl, col = strips(t, fresh, dict(h=560, c0=0.84, c1=1.53, girth=1.12), dict(h=360, c0=0.10, c1=0.78, girth=0.42),
                           dict(h=96, c0=0.0, c1=0.09, girth=0.50))
    p = Part("Jacket_Rain", B, material("angler_jacket", t, rough=0.6))
    m = 0.038
    T = B.torso_d
    hem = 0.875
    neck = neckline(drop=0.030, back=1.495)
    flap = lambda A: 0.004 * ss(0.022, 0.016, np.abs(wrap(A - FRONT - 0.006)))              # storm flap stands proud
    rows = [(hem + 0.012, m - 0.010, 0.0, hem), (hem + 0.002, m - 0.004, 0.006, hem), (hem, m, 0.010, hem), (hem + 0.022, m + 0.001, 0.012), (hem + 0.030, m - 0.002, 0.008)]
    rows += [(r[0], (lambda A, f=r[1]: _val(f, A) + flap(A)), r[2]) for r in shirt_rows(hem + 0.03, neck, m, 0.008)[1:]]
    wrap_sheet(p, T, body, rows, 96, "trunk")
    # stand collar, open a little at the throat
    wrap_sheet(p, T, col, [(neck, m + 0.001, 0.0, 0.0), (_add(neck, 0.030), m - 0.004, 0.0, 0.030), (_add(neck, 0.058), m - 0.008, 0.0, 0.058),
                           (_add(neck, 0.064), m - 0.011, 0.0, 0.066), (_add(neck, 0.060), m - 0.015, 0.0, 0.072), (_add(neck, 0.020), m - 0.016, 0.0, 0.09)],
               72, "trunk", a0=FRONT + 0.006, a1=FRONT + 0.994)
    for s in (-1, 1):
        pillow(p, T, body, FRONT + s * 0.125, 1.010, 0.135, 0.046, m, 0.005, "trunk", bevel=0.005)      # pocket flaps
    v0, f0 = len(p.v), len(p.f)
    end = 0.690
    am = 0.024
    cuff = [(end + 0.006, am - 0.006, 0.0), (end + 0.012, am - 0.010, 0.0), (end + 0.030, am - 0.010, 0.0), (end + 0.036, am - 0.008, 0.0),
            (end + 0.040, am - 0.012, 0.0), (end + 0.030, am - 0.018, 0.0)]
    _sleeve(p, B, sl, end, am, loose_end=0.010, cuff=cuff)
    p.mirror(v0, f0)
    # --- paint
    body.shade(lambda A, C: 1.0 - 0.12 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))
    body.seam(FRONT - 0.016, hem, FRONT - 0.016, 1.53, k=0.6, stitch=True, off=-0.004)       # storm flap edge
    for bz in (0.93, 1.06, 1.19, 1.32, 1.43):
        body.paint(body.disc(FRONT - 0.004, bz, 0.0055), col=DARK, fixed=True)               # snaps
        body.paint(body.disc(FRONT - 0.004, bz, 0.003), col=STEEL, fixed=True)
    body.seam(0.0, hem + 0.026, 1.0, hem + 0.026, k=0.78, stitch=True)                       # drawcord hem
    body.seam(0.02, 1.395, 0.48, 1.395, k=0.74, stitch=True, off=-0.004)                     # yokes
    body.seam(0.52, 1.395, 0.98, 1.395, k=0.74, stitch=True, off=-0.004)
    for s in (-1, 1):
        a = FRONT + s * 0.125
        wa = 0.135 / 2 / body.girth
        body.paint(body.box(a, 1.010, 0.135, 0.046, r=0.004), k=0.95)
        body.paint(body.line(a - wa, 0.985, a + wa, 0.985, 0.003), k=0.6)
        body.paint(body.disc(a, 0.998, 0.005), col=DARK, fixed=True)
    body.seam(0.0, hem, 0.0, 1.33, k=0.8)
    body.seam(0.5, hem, 0.5, 1.33, k=0.8)
    body.folds(8, 0.06, seed=13, c0=0.95, c1=1.30, length=0.10, width=0.014)
    sl.shade(lambda A, C: 1.0 - 0.14 * gs(wrap(A - 0.25), 0, 0.12))
    sl.paint(sl.band(end + 0.008, 0.78), k=0.80)                                             # elastic cuff
    sl.shade(lambda A, C: 1.0 - 0.10 * ((np.floor(A * 70) % 2) * ss(end + 0.008, end + 0.012, C)))
    sl.folds(12, 0.08, seed=14, c0=0.28, c1=end - 0.02, slant=0.5, length=0.08, width=0.012)
    sl.seam(0.25, 0.10, 0.25, end, k=0.8)
    col.shade(lambda A, C: 1.0 - 0.25 * ss(0.062, 0.070, C))                                  # the lining shows inside
    col.paint(col.line(0.0, 0.052, 1.0, 0.052, 0.0012, 0.0006, dash=(0.0035, 0.002)), k=0.75)
    if fresh:
        t.grain(0.035, 13)
    return p


# ---------------------------------------------------------------- bottoms

WAIST = 1.005
CROTCH = 0.845


def _seat(p, B, strip, m, top_rows, n=80, tube=None):
    """The seat of a pair of trousers: round the hips from the crotch up to top_rows,
    closed underneath."""
    low = m - 0.008                                         # the legs' tops lie over the seat's lower edge
    under = [(CROTCH - 0.012, low, -0.085), (CROTCH - 0.008, low, -0.045), (CROTCH - 0.002, low, -0.016)]
    rows = under + lerp_rows(CROTCH + 0.008, WAIST - 0.034, 12, lambda t, A: low + (m - low) * ss(0.25, 0.60, t))[:-1] + top_rows
    ids = wrap_sheet(p, tube or B.torso, strip, rows, n, "trunk")
    c = p.v[ids[0, 0]] * 0
    for i in ids[0]:
        c = c + p.v[i] / len(ids[0])
    p.fan(ids[0], c, strip.uv(0.5, CROTCH)[()], {"Hips": 1}, flip=True)


def _legs(p, B, strip, z0, m, loose=0.004, top=0.945, n=48, hem=None, seat_m=None):
    v0, f0 = len(p.v), len(p.f)
    rows = list(reversed(rolled(z0, m, -1, loose=loose))) if hem is None else hem
    k = max(6, int((top - z0) / 0.016))
    sm = m if seat_m is None else seat_m                    # meets the seat's margin at the hip, then tucks up inside it
    zt = lambda t: z0 + (top - z0) * t
    rows += lerp_rows(z0, top, k, lambda t, A: m + (sm - m) * ss(0.70, 0.86, zt(t)) - 0.007 * ss(0.895, 0.925, zt(t)),
                      lambda t, A: loose * (1 - ss(0.0, 0.62, t)))[1:]
    wrap_sheet(p, B.leg_d, strip, rows, n, "leg")
    p.mirror(v0, f0)


def build_pants(B, shorts=False):
    name = "shorts" if shorts else "pants"
    t, fresh = texture(name)
    seat, leg = strips(t, fresh, dict(h=256, c0=0.80, c1=1.03, girth=1.0), dict(h=768, c0=0.07, c1=0.95, girth=0.55))
    p = Part("Bottom_Shorts" if shorts else "Bottom_Pants", B, material("angler_" + name, t))
    m = 0.007
    top = [(WAIST - 0.034, m), (WAIST - 0.032, m + 0.002), (WAIST - 0.002, m + 0.002)] + rolled(WAIST, m + 0.002, +1, r=0.002, lip=0.01)
    _seat(p, B, seat, m, top)
    z0 = 0.555 if shorts else 0.095
    _legs(p, B, leg, z0, 0.012 if shorts else 0.011, loose=0.012 if shorts else 0.016, seat_m=m)
    # --- paint
    seat.shade(lambda A, C: 1.0 - 0.10 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))
    seat.paint(seat.band(WAIST - 0.033, WAIST + 0.01), k=0.90)                    # waistband
    seat.seam(0.0, WAIST - 0.033, 1.0, WAIST - 0.033, k=0.7, stitch=True, off=0.005)
    for a in (FRONT - 0.09, FRONT + 0.09, 0.25 - 0.07, 0.25 + 0.07, 0.02, 0.48):        # belt loops
        seat.paint(seat.box(a, WAIST - 0.016, 0.011, 0.044, r=0.002), k=0.80)
    seat.seam(FRONT, CROTCH, FRONT, WAIST - 0.034, k=0.7, stitch=True, off=0.012)                # fly
    seat.paint(seat.disc(FRONT, WAIST - 0.016, 0.0075), col=BRASS, fixed=True)
    seat.paint(seat.disc(FRONT, WAIST - 0.016, 0.0045), k=0.86)
    seat.seam(0.25, CROTCH, 0.25, WAIST - 0.034, k=0.7)
    for s in (-1, 1):
        pts = [(FRONT + s * (0.055 + 0.085 * (i / 8) ** 1.6), WAIST - 0.036 - 0.075 * (i / 8)) for i in range(9)]   # front pockets
        seat.paint(seat.poly(pts, 0.0018), k=0.66)
        seat.paint(seat.poly([(a + s * 0.004, c - 0.003) for a, c in pts], 0.0011, 0.0006, dash=(0.0035, 0.002)), k=0.80)
        a = 0.25 + s * 0.085                                                               # back pockets
        box = [(a - 0.055, 0.945), (a + 0.055, 0.945), (a + 0.055, 0.875), (a, 0.855), (a - 0.055, 0.875), (a - 0.055, 0.945)]
        seat.paint(seat.poly(box, 0.0018), k=0.66)
        seat.paint(seat.poly([(a - 0.049, 0.939), (a + 0.049, 0.939)], 0.0011, 0.0006, dash=(0.0035, 0.002)), k=0.80)
    leg.shade(lambda A, C: 1.0 - 0.13 * gs(wrap(A - 0.5), 0, 0.09))                        # between the legs
    leg.seam(0.0, z0, 0.0, 0.95, k=0.72, stitch=True)
    leg.seam(0.5, z0, 0.5, 0.95, k=0.75)
    leg.seam(0.0, z0 + 0.022, 1.0, z0 + 0.022, k=0.82, stitch=True, off=-0.004)             # hem
    if shorts:
        for s in (0.0,):                                                                   # cargo pocket on the outside
            leg.paint(leg.box(s, 0.675, 0.13, 0.13, r=0.008), k=0.93)
            leg.paint(np.abs(leg.box(s, 0.675, 0.13, 0.13, r=0.008) - 0.5) < 0.3, k=0.70)
            leg.paint(leg.box(s, 0.722, 0.136, 0.042, r=0.006), k=0.90)
            leg.paint(np.abs(leg.box(s, 0.722, 0.136, 0.042, r=0.006) - 0.5) < 0.3, k=0.68)
            leg.paint(leg.disc(s, 0.712, 0.005), col=DARK, fixed=True)
    else:
        leg.folds(16, 0.10, seed=5, c0=0.11, c1=0.30, slant=0.25, length=0.09)             # stacked at the boot
        leg.folds(10, 0.08, seed=6, c0=0.46, c1=0.60, slant=0.3)                           # behind the knee
        leg.folds(6, 0.07, seed=8, c0=0.80, c1=0.90, slant=0.8)
    if fresh:
        t.weave(0.05)
        t.grain(0.06, 15)
    return p


def build_shorts(B):
    return build_pants(B, shorts=True)


def build_boots(B):
    """Leather hiking boots: a rounded toe box with a little toe spring, a rubber sole
    with a heel, and a laced shaft with a padded collar."""
    t, fresh = texture("boots", 512, BOOT)
    foot, shaft, sole = strips(t, fresh, dict(h=256, c0=-0.115, c1=0.215, girth=0.30), dict(h=192, c0=0.04, c1=0.30, girth=0.36),
                               dict(h=64, c0=-0.115, c1=0.215, girth=0.30))
    p = Part("Feet_Boots", B, material("angler_boots", t, rough=0.7))
    m = 0.010
    T = B.foot
    c0, c1 = -0.101, 0.207
    N = 36

    def rows(mm):
        out = []
        for i in range(N + 1):
            end = min(i, N - i) / N * (c1 - c0)
            sc = math.sqrt(max(0.0, 1.0 - (1.0 - min(end / 0.032, 1.0)) ** 2))
            out.append((c0 + (c1 - c0) * i / N, mm, 0.0, None, max(sc, 0.22)))
        return out

    ids = wrap_sheet(p, T, foot, rows(m), 40, "foot")
    for edge, flip in ((ids[0], True), (ids[-1], False)):
        c = sum(p.v[i] for i in edge) / len(edge)
        p.fan(edge, c, foot.uv(0.5, c0 if flip else c1)[()], "foot", flip=flip)
    # the sole: the same outline a little wider, pressed into a slab, thicker at the heel
    ids = wrap_sheet(p, T, sole, rows(m + 0.005), 40, "foot")
    for j, row in enumerate(ids):
        c = c0 + (c1 - c0) * j / N
        h = 0.016 + 0.012 * float(ss(-0.012, -0.022, c))
        zmin = min(p.v[i][2] for i in row)
        for i in row:
            q = p.v[i].copy()
            q[2] = min(max(q[2] - zmin, 0.0), h) if q[2] - zmin < h * 1.6 else h
            p.v[i] = q
    for edge, flip in ((ids[0], True), (ids[-1], False)):
        c = sum(p.v[i] for i in edge) / len(edge)
        p.fan(edge, c, sole.uv(0.5, c0 if flip else c1)[()], "foot", flip=flip)
    # the shaft, round the ankle up to a padded collar
    top = 0.258
    L = B.leg
    shaft_rows = [(0.040, m, -0.012)] + lerp_rows(0.058, top, 14, lambda t, A: m + 0.002 + 0.003 * ss(0.6, 1.0, t))
    shaft_rows += [(top + 0.006, m + 0.010), (top + 0.014, m + 0.011), (top + 0.021, m + 0.007), (top + 0.022, m), (top + 0.012, m - 0.012)]
    wrap_sheet(p, L, shaft, shaft_rows, 40, "foot")
    p.mirror()
    # --- paint
    lace = (0.80, 0.74, 0.60)
    foot.shade(lambda A, C: 1.0 + 0.10 * gs(wrap(A - 0.25), 0, 0.06) - 0.12 * gs(wrap(A - 0.75), 0, 0.18))
    foot.paint(foot.band(0.128, 0.215), col=mul(BOOT, 0.78))                                # toe cap
    foot.seam(0.0, 0.128, 1.0, 0.128, k=0.62, stitch=True, off=-0.005)
    foot.paint(foot.band(-0.115, -0.050), k=0.86)                                           # heel counter
    foot.seam(0.0, -0.050, 1.0, -0.050, k=0.66, stitch=True)
    foot.paint(foot.box(0.25, 0.060, 0.052, 0.13, r=0.02), k=0.80)                          # the tongue
    for i in range(5):
        c = 0.010 + i * 0.022
        foot.paint(foot.line(0.25 - 0.085, c, 0.25 + 0.085, c + 0.010, 0.0028), col=lace)
        foot.paint(foot.line(0.25 + 0.085, c, 0.25 - 0.085, c + 0.010, 0.0028), col=mul(lace, 0.9))
        for s in (-1, 1):
            foot.paint(foot.disc(0.25 + s * 0.09, c + (0.010 if s > 0 else 0.0), 0.0036), col=STEEL, fixed=True)
    sole.paint(1.0, col=(0.14, 0.12, 0.11))
    sole.shade(lambda A, C: 1.0 + 0.5 * (np.floor(C / 0.010) % 2) * ss(0.25, 0.75, np.abs(wrap(A - 0.25)) * 4))
    shaft.shade(lambda A, C: 1.0 - 0.08 * (gs(wrap(A), 0, 0.06) + gs(wrap(A - 0.5), 0, 0.06)))
    shaft.paint(shaft.band(top + 0.002, top + 0.04), col=mul(BOOT, 0.66))                   # padded collar
    shaft.paint(shaft.box(FRONT, 0.16, 0.05, 0.24, r=0.02), k=0.80)
    for i in range(6):
        c = 0.070 + i * 0.031
        shaft.paint(shaft.line(FRONT - 0.075, c, FRONT + 0.075, c + 0.014, 0.0028), col=lace)
        shaft.paint(shaft.line(FRONT + 0.075, c, FRONT - 0.075, c + 0.014, 0.0028), col=mul(lace, 0.9))
        for s in (-1, 1):
            shaft.paint(shaft.disc(FRONT + s * 0.08, c + (0.014 if s > 0 else 0.0), 0.0038), col=STEEL, fixed=True)
    for s in (-1, 1):
        shaft.seam(FRONT + s * 0.105, 0.05, FRONT + s * 0.105, top, k=0.7, stitch=True, off=s * 0.004)
    shaft.seam(0.25, 0.05, 0.25, top, k=0.75)
    if fresh:
        t.grain(0.07, 11)
    return p


# ---------------------------------------------------------------- waders and overalls

def build_bib(B, overalls=False):
    """Chest waders, or the same cut in denim: bib overalls. Legs, seat and a bib held
    up by two straps with buckles; the waders add a wading belt and a zipped chest pocket."""
    name = "overalls" if overalls else "waders"
    t, fresh = texture(name)
    seat, leg, st = strips(t, fresh, dict(h=420, c0=0.80, c1=1.38, girth=1.06), dict(h=480, c0=0.07, c1=0.95, girth=0.60),
                           dict(h=100, c0=0.0, c1=0.62, girth=0.04))
    p = Part("Bottom_Overalls" if overalls else "Bottom_Waders", B, material("angler_" + name, t, rough=0.9 if overalls else 0.7))
    T = B.torso_d
    m = 0.021 if overalls else 0.025
    sx, sw = 0.082, 0.034                                   # the straps: side offset and width
    if overalls:
        # the bib is a panel on the chest; the sides drop to the hips and the back rises to where the straps meet
        def top(A):
            f, b = np.abs(wrap(A - FRONT)), np.abs(wrap(A - 0.25))
            return 1.085 + 0.235 * ss(0.125, 0.085, f) + 0.165 * ss(0.150, 0.060, b)
    else:
        top = lambda A: 1.315 - 0.03 * ss(0.10, 0.20, np.abs(wrap(A - FRONT))) + 0.012 * gs(wrap(A - 0.25), 0, 0.10)
    rim = rolled(top, m, +1, r=0.005, lip=0.02)
    _seat(p, B, seat, m, lerp_rows(WAIST, top, 22, m)[1:] + rim[1:], tube=T)
    if not overalls:                                        # wading belt
        bz = 1.075
        wrap_sheet(p, T, seat, [(bz - 0.021, m + 0.0005), (bz - 0.019, m + 0.005), (bz, m + 0.006), (bz + 0.019, m + 0.005), (bz + 0.021, m + 0.0005)],
                   80, "trunk")
        pillow(p, T, seat, FRONT, bz, 0.052, 0.046, m + 0.005, 0.005, "trunk", bevel=0.004)
        pillow(p, T, seat, FRONT, 1.205, 0.150, 0.125, m, 0.006, "trunk", bevel=0.007)        # chest pocket
    else:
        pillow(p, T, seat, FRONT, 1.235, 0.125, 0.105, m, 0.0035, "trunk", bevel=0.005)
        for s in (-1, 1):
            stud(p, T, seat, FRONT + s * 0.178, 1.045, m + 0.001, 0.0075, 0.003, "trunk")
    z0 = 0.095 if overalls else 0.170
    lm = 0.013 if overalls else 0.018
    hem = None
    if not overalls:                                        # gravel guards gathered over the boot tops
        hem = [(z0 - 0.012, lm + 0.004, 0.0), (z0 - 0.010, lm + 0.013, 0.0), (z0 + 0.012, lm + 0.014, 0.0), (z0 + 0.034, lm + 0.013, 0.004),
               (z0 + 0.040, lm + 0.006, 0.010)]
    _legs(p, B, leg, z0, lm, loose=0.016 if overalls else 0.022, hem=hem, seat_m=m)
    # straps and buckles
    v0, f0 = len(p.v), len(p.f)
    zf = float(top(np.array([FRONT + 0.07]))[0]) - 0.035
    zb = float(top(np.array([0.25 - 0.06]))[0]) - 0.035
    mid, nr, ex, L = strap(p, B, st, sx, sw, m + 0.004, zf, zb, m_top=0.024)
    for k in (2, len(mid) - 3):
        ey = np.cross(nr[k], ex[k])
        plate(p, mid[k] + nr[k] * 0.003, ex[k], ey, nr[k], sw + 0.010, 0.036, 0.004, st, 0.5, 0.60, "trunk")
    p.mirror(v0, f0)
    # --- paint
    metal = BRASS if overalls else STEEL
    trim = mul(NEUTRAL, 0.60)
    stitch = STITCH if overalls else True
    seat.shade(lambda A, C: 1.0 - 0.12 * (gs(wrap(A), 0, 0.05) + gs(wrap(A - 0.5), 0, 0.05)))
    seat.seam(0.0, 0.80, 0.0, 1.38, k=0.70, stitch=stitch)
    seat.seam(0.5, 0.80, 0.5, 1.38, k=0.70, stitch=stitch)
    seat.seam(0.25, 0.80, 0.25, 1.38, k=0.76)
    seat.seam(FRONT, 0.80, FRONT, 1.13, k=0.74, stitch=stitch, off=0.006)
    if overalls:
        seat.paint(seat.box(FRONT, 1.235, 0.125, 0.105, r=0.004), k=0.95)
        wa = 0.125 / 2 / seat.girth
        for d in (0.004, 0.009):
            seat.paint(seat.poly([(FRONT - wa + d / seat.girth, 1.283), (FRONT - wa + d / seat.girth, 1.187 + d), (FRONT + wa - d / seat.girth, 1.187 + d),
                                  (FRONT + wa - d / seat.girth, 1.283)], 0.0011, 0.0006, dash=(0.0035, 0.002)), col=STITCH, fixed=True)
        seat.paint(seat.line(FRONT - 0.012, 1.20, FRONT - 0.012, 1.283, 0.0014), k=0.7)       # pencil slot
        for s in (-1, 1):
            seat.paint(seat.disc(FRONT + s * 0.178, 1.045, 0.0095), col=BRASS, fixed=True)
            pts = [(FRONT + s * (0.060 + 0.090 * (i / 8) ** 1.5), 1.00 - 0.085 * (i / 8)) for i in range(9)]   # hip pockets
            seat.paint(seat.poly(pts, 0.0018), k=0.66)
            seat.paint(seat.poly([(a + s * 0.005, c - 0.003) for a, c in pts], 0.0011, 0.0006, dash=(0.0035, 0.002)), col=STITCH, fixed=True)
            a = 0.25 + s * 0.085                                                               # back pockets
            box = [(a - 0.058, 0.975), (a + 0.058, 0.975), (a + 0.058, 0.895), (a, 0.872), (a - 0.058, 0.895), (a - 0.058, 0.975)]
            seat.paint(seat.poly(box, 0.0018), k=0.66)
            seat.paint(seat.poly([(x, c - 0.005 if c > 0.9 else c + 0.004) for x, c in box], 0.0011, 0.0006, dash=(0.0035, 0.002)), col=STITCH, fixed=True)
        seat.seam(0.0, WAIST + 0.012, 1.0, WAIST + 0.012, k=0.75, stitch=STITCH, off=0.005)   # waist seam
    else:
        bz = 1.075
        seat.paint(seat.band(bz - 0.022, bz + 0.022), col=(0.16, 0.17, 0.15), fixed=True)     # belt webbing
        seat.shade(lambda A, C: 1.0 - 0.18 * (np.floor(C / 0.0025) % 2) * seat.band(bz - 0.020, bz + 0.020))
        seat.paint(seat.box(FRONT, bz, 0.052, 0.046, r=0.004), col=(0.10, 0.10, 0.10), fixed=True)
        seat.paint(seat.box(FRONT, bz, 0.020, 0.030, r=0.003), col=(0.22, 0.22, 0.22), fixed=True)
        seat.paint(seat.box(FRONT, 1.205, 0.150, 0.125, r=0.006), col=trim, k=0.5)
        seat.paint(seat.line(FRONT - 0.062, 1.243, FRONT + 0.062, 1.243, 0.005), k=0.6)       # pocket zip
        seat.paint(seat.line(FRONT - 0.062, 1.243, FRONT + 0.062, 1.243, 0.0022, dash=(0.0015, 0.0015)), col=STEEL, fixed=True)
        seat.paint(seat.band(1.275, 1.38), col=trim, k=0.55)                                  # the top band
        seat.folds(10, 0.07, seed=21, c0=0.86, c1=1.02, slant=0.9, length=0.09, width=0.012)
    leg.shade(lambda A, C: 1.0 - 0.14 * gs(wrap(A - 0.5), 0, 0.09))
    leg.seam(0.0, 0.07, 0.0, 0.95, k=0.72, stitch=stitch)
    leg.seam(0.5, 0.07, 0.5, 0.95, k=0.75)
    if overalls:
        leg.seam(0.0, z0 + 0.030, 1.0, z0 + 0.030, k=0.7, stitch=STITCH, off=-0.004)          # turned-up cuff
        leg.paint(leg.band(0.07, z0 + 0.030), k=1.10)
        for a in (0.085, 0.125):                                                              # hammer loop
            leg.paint(leg.line(a, 0.70, a, 0.83, 0.0025), k=0.7)
        leg.folds(14, 0.10, seed=5, c0=0.12, c1=0.30, slant=0.25, length=0.09)
        leg.folds(8, 0.08, seed=6, c0=0.46, c1=0.60, slant=0.3)
    else:
        leg.paint(leg.box(FRONT, 0.515, 0.150, 0.240, r=0.03), col=trim, k=0.45)              # knee patches
        leg.paint(np.abs(leg.box(FRONT, 0.515, 0.150, 0.240, r=0.03, soft=0.004) - 0.5) < 0.35, k=0.72)
        leg.paint(leg.band(0.07, z0 + 0.040), col=trim, k=0.6)                                # gravel guard
        leg.folds(14, 0.09, seed=5, c0=0.22, c1=0.40, slant=0.25, length=0.10, width=0.013)
        leg.folds(10, 0.08, seed=6, c0=0.44, c1=0.62, slant=0.3, length=0.09, width=0.013)
        leg.folds(8, 0.07, seed=8, c0=0.74, c1=0.90, slant=0.8, width=0.013)
    st.paint(1.0, col=None if overalls else trim, k=0.92 if overalls else None)
    st.shade(lambda A, C: 1.0 - 0.10 * (np.floor(C / 0.003) % 2) * (0.0 if overalls else 1.0))
    if overalls:
        for a in (0.12, 0.88):
            st.paint(st.line(a, 0.0, a, 0.58, 0.0011, 0.0006, dash=(0.0035, 0.002)), col=STITCH, fixed=True)
    st.paint(st.band(0.585, 0.62), col=metal, fixed=True)                                     # (the buckles' colour)
    if fresh:
        if overalls:
            t.weave(0.06)
            t.grain(0.08, 9)
        else:
            t.grain(0.045, 9)
    return p


def build_waders(B):
    return build_bib(B)


def build_overalls(B):
    return build_bib(B, overalls=True)


# ---------------------------------------------------------------- on the head

HEAD_W = {"Head": 1}


def head_sheet(p, H, strip, lat_e, rows, n, a0=0.0, a1=1.0, flip=False, w=HEAD_W):
    """A sheet over the skull. lat_e(A) is the latitude of its edge round the head; each
    row is (t, m, uv_c): t = 0 on that edge, 1 at the crown (below 0 hangs under the
    edge); m metres off the scalp; t and m may be functions of A."""
    A = cols(n, a0, a1)
    loop = a0 == 0.0 and a1 == 1.0
    le = _val(lat_e, A)
    Auv = np.append(A, 1.0) if loop else A
    pts, uvs = [], []
    for t, m, cu in rows:
        t = np.broadcast_to(_val(t, A), A.shape)
        m = np.broadcast_to(_val(m, A), A.shape)
        pts.append(H.pt(A, le + (math.pi / 2 - le) * t, m))
        uvs.append(strip.uv(Auv, np.full(Auv.shape, cu)))
    return p.sheet(np.array(pts), np.array(uvs), w, loop=loop, flip=flip)


def free_loft(p, path, ra, rb, strip, w, n=12, ref=(1.0, 0.0, 0.0), ends=(True, True)):
    """A tube through `path` (points), radii ra (along `ref`) and rb per point."""
    path = np.asarray(path, dtype=np.float64)
    d = np.gradient(path, axis=0)
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    L = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    ang = TAU * np.arange(n) / n
    pts, uvs = [], []
    for i, c in enumerate(path):
        u = np.array(ref) - np.dot(ref, d[i]) * d[i]
        u /= np.linalg.norm(u)
        v = np.cross(d[i], u)
        pts.append(c + ra[i] * np.cos(ang)[:, None] * u + rb[i] * np.sin(ang)[:, None] * v)
        uvs.append(strip.uv(np.append(ang / TAU, 1.0), np.full(n + 1, strip.c0 + (strip.c1 - strip.c0) * L[i] / L[-1])))
    ids = p.sheet(np.array(pts), np.array(uvs), w, loop=True)
    if ends[0]:
        p.fan(ids[0], path[0], strip.uv(0.5, strip.c0)[()], w, flip=True)
    if ends[1]:
        p.fan(ids[-1], path[-1], strip.uv(0.5, strip.c1)[()], w)
    return ids


def strands(strip, seed=7, lo=0.74, hi=1.16, fine=1.0):
    """Hair: streaks running along the strip's length, in clumps, with a soft sheen."""
    if isinstance(strip, Null):
        return
    rng = np.random.default_rng(seed)
    h, w = strip.h, strip.w
    base = rng.random((max(2, h // 48), w))
    base = blur1(np.kron(base, np.ones((48, 1)))[:h] if base.shape[0] * 48 >= h else np.resize(base, (h, w)), 18.0, 0)
    fine_n = blur1(base, 0.6 * fine, 1, loop=strip.loop)
    clump = blur1(base, 9.0, 1, loop=strip.loop)
    k = lo + (hi - lo) * np.clip(0.5 + (fine_n - 0.5) * 2.2 + (clump - 0.5) * 2.5, 0, 1)
    strip.tex.a[strip.sl] *= k[..., None]


def hair_w(B):
    """Hair on the head moves with it; hair that hangs to the shoulders follows the neck and back."""
    hz = B.rest[P + "Head"][2]
    bi = B.base.bone_i

    def w(pt):
        out = np.zeros(len(B.base.bones))
        z = pt[2]
        if z >= hz - 0.01:
            out[bi[P + "Head"]] = 1.0
        elif z >= hz - 0.09:
            t = (hz - 0.01 - z) / 0.08
            out[bi[P + "Head"]], out[bi[P + "Neck"]] = 1.0 - t, t
        else:
            t = min(1.0, (hz - 0.09 - z) / 0.08)
            out[bi[P + "Neck"]], out[bi[P + "Spine2"]] = 1.0 - t, t
        return out
    return w


def hat_line(B, A):
    """The lowest any hat's edge comes, as a height round the head. The "_Hat" hair
    meshes (worn under any hat) lie flat above it."""
    return B.eye[2] + (0.005 + 0.017 * np.cos(TAU * (A - FRONT))) * B.k


def _hair(p, B, strip, m_top=0.009, m_side=0.009, z_wide=None, length=None, flare=0.0, n=96, n_cap=30, n_hang=0, fringe=0.0, hat=False, swept=0.0, over_ears=0.0):
    """A head of hair: a cap over the scalp from the crown down to height z_wide, then
    (with `length`, a function of A giving metres) a curtain hanging from there.
    Returns (t_cap, lat_w) for painting the hairline."""
    H = B.head
    A = cols(n)
    z_wide = B.eye[2] - 0.075 * B.k if z_wide is None else z_wide
    lat_w = H.at_height(A, z_wide, m_side)
    if length is not None:                                          # (across the brow it stops just under the hairline: further down the eye sockets make it jag)
        lat_w = np.maximum(lat_w, H.at_height(A, B.eye[2] + 0.046 * B.k, m_side) - 0.6 * ss(0.10, 0.17, np.abs(wrap(A - FRONT))))
    S = lambda lat: H.sample(B.scalp, A, lat)
    rows, uvs = [], []
    total = n_cap + n_hang
    Auv = np.append(A, 1.0)
    for i in range(n_cap + 1):
        t = i / n_cap
        lat = math.pi / 2 - (math.pi / 2 - lat_w) * t
        thick = ss(0.25, 0.85, S(lat))                              # thin at the hairline
        if length is not None:                                      # (but not where it hangs on down over the ears)
            thick = np.maximum(thick, ss(0.34, 0.27, np.abs(wrap(A - 0.25))))
        m = (m_top + (m_side - m_top) * ss(0.25, 0.75, t)) * (0.25 + 0.75 * thick) + 0.0015
        if swept:                                                   # combed back: it lifts off the scalp gradually
            m = m * (1.0 - swept) + swept * (0.0012 + m * np.sin(0.5 * math.pi * H.sample(B.into_hair, A, lat)))
        if length is None and m_side > 0.002:                                            # (behind the ear, where the ear itself was left out of the skull, it lies in)
            behind = 0.25 - np.abs(wrap(A - 0.25))                  # round from the ear toward the nape
            m = m - 0.010 * gs(behind, 0.045, 0.040) * ss(B.ear_top + 0.004, B.ear_top - 0.022, H.pt(A, lat, 0.0)[:, 2])
        if over_ears:
            by_ear = np.minimum(np.abs(wrap(A)), np.abs(wrap(A - 0.5)))
            m = m + over_ears * gs(by_ear, 0.0, 0.045) * ss(B.ear_top + 0.085, B.ear_top - 0.005, H.pt(A, lat, 0.0)[:, 2])
        if hat:                                                     # pressed flat where a hat sits
            press = ss(-0.022, -0.004, H.pt(A, lat, 0.0)[:, 2] - hat_line(B, A))
            m = m + (np.minimum(m, 0.0042) - m) * press
        else:
            m = m + fringe * gs(wrap(A - FRONT), 0.0, 0.10) * gs(t, 0.62, 0.22)
        rows.append(H.pt(A, lat, m))
        uvs.append(strip.uv(Auv, np.full(n + 1, i / total)))
    if n_hang:
        Lh = _val(length, A)
        rim = rows[-1]
        # at the sides it stops short of the shoulders (it would stick out along them)
        side = ss(0.07, 0.13, np.abs(wrap(A - 0.25)))
        Lh = Lh * (1 - side) + np.minimum(Lh, np.maximum(rim[:, 2] - (B.rest[P + "Neck"][2] + 0.035), 0.02)) * side
        c = np.array([B.head_c[0], B.head_c[1]])
        T = B.torso
        for k in range(1, n_hang + 1):
            t = k / n_hang
            q = rim.copy()
            q[:, 2] = rim[:, 2] - Lh * t
            out = (rim[:, :2] - c) * (1.0 + flare * t - 0.10 * ss(0.75, 1.0, t))[..., None]     # the ends turn in
            if hat and over_ears:                                   # (pressed flat above, it still has the ears to clear)
                out = out * (1.0 + 0.27 * gs(np.minimum(np.abs(wrap(A)), np.abs(wrap(A - 0.5))), 0.0, 0.055) * ss(0.0, 0.10, t))[..., None]
            q[:, :2] = c + out
            # keep clear of the neck, shoulders and whatever is worn on them
            zz = np.clip(q[:, 2], T.cs[0], T.cs[-1])
            tc = np.stack([np.interp(zz, T.cs, T.cen[:, 0]), np.interp(zz, T.cs, T.cen[:, 1])], axis=1)
            dxy = q[:, :2] - tc
            r = np.linalg.norm(dxy, axis=1)
            ang = (np.arctan2(dxy[:, 1], dxy[:, 0]) / TAU) % 1.0
            need = T.radius(ang, zz) + 0.012 + 0.036 * ss(B.rest[P + "Neck"][2] + 0.05, B.rest[P + "Neck"][2] - 0.01, zz)
            push = np.maximum(r, need) / np.maximum(r, 1e-6)
            q[:, :2] = tc + dxy * np.where(q[:, 2] < T.cs[-1], push, 1.0)[..., None]
            rows.append(q)
            uvs.append(strip.uv(Auv, np.full(n + 1, (n_cap + k) / total)))
    if n_hang:                                                      # eased where it goes over the ears, so the curtain hangs on without a step
        R = np.array(rows)
        w = (ss(0.40, 0.60, np.arange(len(R)) / n_cap)[:, None] * ss(0.345, 0.30, np.abs(wrap(A - 0.25)))[None, :])[..., None]
        w[-1] = 0.0
        for _ in range(14):
            near = (np.roll(R, 1, 1) + np.roll(R, -1, 1)) / 4 + (np.concatenate([R[:1], R[:-1]]) + np.concatenate([R[1:], R[-1:]])) / 4
            R = R + (near - R) * w
        rows = list(R)
    p.sheet(np.array(rows), np.array(uvs), hair_w(B) if n_hang else HEAD_W, loop=True, flip=True)
    return n_cap / total, lat_w


def _hairline(B, strip, t_cap, lat_w, covers=0.0, seed=3, ragged=0.03):
    """Cuts the cap to where hair grows, with a wispy edge. covers: how far round from the
    back (0..0.5) the hair also hides skin below its hairline (hair worn over the ears)."""
    if isinstance(strip, Null):
        return
    H = B.head
    A = strip.A
    t = strip.C                                            # 0 at the crown .. 1 at the tips
    lw = np.interp(A[0] % 1.0, np.append(cols(len(lat_w)), 1.0), np.append(lat_w, lat_w[0]))[None, :]
    lat = math.pi / 2 - (math.pi / 2 - lw) * np.clip(t / t_cap, 0, 1)
    S = H.sample(B.scalp, A, lat)
    rng = np.random.default_rng(seed)
    wisp = blur1(rng.random((1, strip.w)), 1.6, 1, loop=True) - 0.5
    S = S + wisp * 6.0 * ragged
    keep = ss(0.42, 0.50, S)
    if covers > 0:
        behind = ss(0.5 - covers - 0.015, 0.5 - covers + 0.015, 0.5 - np.abs(wrap(A - 0.25)) * 1.0)
        behind = ss(covers + 0.02, covers - 0.02, np.abs(wrap(A - 0.25)))
        keep = np.maximum(keep, behind * np.ones_like(S))
        S = np.maximum(S, behind)                          # (no hairline showing there)
        hang = (t > t_cap) * (1 - behind)
        keep = keep * (1 - hang)
    tips = ss(1.0, 1.0 - 0.10, t + wisp * 0.30 * (t_cap < 1.0))  # ragged ends
    strip.paint(1 - keep * (tips if t_cap < 1.0 else 1.0), cut=True)
    strip.shade(1.0 - 0.22 * ss(0.50, 0.75, S) * 0 - 0.18 * (1 - ss(0.45, 0.80, S)) * (t <= t_cap))    # thinner, so darker, at the hairline


def _hair_part(B, name, n=1024, hat=False):
    tex = "hair_" + name.lower() + ("_f" if B.sex == "f" else "")   # (a woman's hairline is her own, and it's cut into the texture)
    t, fresh = texture(tex, n, HAIR_GREY)
    return t, fresh, Part("Hair_" + name + ("_Hat" if hat else ""), B, material("angler_%s_cut" % tex, t, rough=0.6))


def build_hair_short(B, hat=False):
    t, fresh, p = _hair_part(B, "Short", 512, hat=hat)
    s, = strips(t, fresh, dict(h=512, c0=0.0, c1=1.0, girth=0.60))
    tc, lw = _hair(p, B, s, m_top=0.011, m_side=0.006, z_wide=B.eye[2] - 0.095 * B.k, fringe=0.004, hat=hat)
    strands(s, 7)
    s.shade(lambda A, C: 1.0 + 0.10 * gs(C, 0.30, 0.12))
    _hairline(B, s, tc, lw, seed=3)
    return p


def build_hair_buzz(B, hat=False):
    """Clipped close: a thin shell on the scalp, painted as a fine see-through nap (material
    "_soft", like stubble) that thins out to the hairline."""
    t, fresh = texture("hair_buzz", 1024, HAIR_GREY)
    s, = strips(t, fresh, dict(h=1024, c0=0.0, c1=1.0, girth=0.60))
    p = Part("Hair_Buzz" + ("_Hat" if hat else ""), B, material("angler_hair_buzz_soft", t))
    tc, lw = _hair(p, B, s, m_top=0.0022, m_side=0.0008, z_wide=B.eye[2] - 0.095 * B.k, hat=hat)
    if fresh:
        lat = math.pi / 2 - (math.pi / 2 - np.interp(s.A[0] % 1.0, np.append(cols(len(lw)), 1.0), np.append(lw, lw[0]))[None, :]) * np.clip(s.C / tc, 0, 1)
        rng = np.random.default_rng(12)
        grain = rng.random((s.h, s.w))
        S = B.head.sample(B.scalp, s.A, lat) + (blur2(grain, 2.0) - 0.5) * 0.5
        full = ss(0.40, 0.62, S)
        t.m[s.sl] = np.clip(full * (0.62 + 0.20 * ss(0.55, 0.95, S) + 0.26 * (grain - 0.5)), 0.0, 1.0)
        t.a[s.sl] *= (0.66 + 0.26 * blur2(rng.random((s.h, s.w)), 0.7))[..., None]
    return p


def build_hair_medium(B, hat=False):
    """Over the ears and collar, with a fringe swept across the forehead."""
    t, fresh, p = _hair_part(B, "Medium", hat=hat)
    s, = strips(t, fresh, dict(h=1024, c0=0.0, c1=1.0, girth=0.62))
    cover = 0.335
    L = lambda A: (0.050 + 0.045 * ss(0.30, 0.0, np.abs(wrap(A - 0.25)))) * ss(cover + 0.03, cover - 0.03, np.abs(wrap(A - 0.25))) \
        * (1.0 + 0.10 * np.sin(A * TAU * 9.0))
    tc, lw = _hair(p, B, s, m_top=0.012, m_side=0.020, z_wide=B.eye[2] + 0.010, length=L, flare=0.06, n_cap=26, n_hang=10, fringe=0.008, hat=hat, over_ears=0.012)
    strands(s, 8, 0.70, 1.18)
    s.shade(lambda A, C: 1.0 + 0.10 * gs(C, 0.22, 0.10))
    _hairline(B, s, tc, lw, covers=cover, seed=4, ragged=0.03)
    return p


def build_hair_long(B, hat=False):
    """Down past the shoulders at the back, tucked behind the ears."""
    t, fresh, p = _hair_part(B, "Long", hat=hat)
    s, = strips(t, fresh, dict(h=1024, c0=0.0, c1=1.0, girth=0.62))
    cover = 0.355
    L = lambda A: (0.115 + 0.110 * ss(0.26, 0.06, np.abs(wrap(A - 0.25)))) * ss(cover + 0.03, cover - 0.03, np.abs(wrap(A - 0.25))) \
        * (1.0 + 0.04 * np.sin(A * TAU * 11.0))
    tc, lw = _hair(p, B, s, m_top=0.014, m_side=0.017, z_wide=B.eye[2] + 0.010, length=L, flare=0.10, n_cap=24, n_hang=18, hat=hat, swept=0.7, over_ears=0.014)
    strands(s, 9, 0.70, 1.18)
    s.shade(lambda A, C: 1.0 + 0.10 * gs(C, 0.14, 0.07))
    part = gs(wrap(s.A - FRONT - 0.035), 0.0, 0.0035) if fresh else 0.0
    s.shade(lambda A, C: 1.0 - 0.45 * part * ss(0.0, 0.02, C))
    _hairline(B, s, tc, lw, covers=cover, seed=5, ragged=0.02)
    return p


def _tail_anchor(B, lat=0.50, hat=False):
    H = B.head
    if hat:                                                         # below the hat
        lat = float(H.at_height(np.array([0.25]), hat_line(B, np.array([0.25])) - 0.030 * B.k, 0.0)[0])
    return H.pt(np.array([0.25]), np.array([lat]), 0.004)[0]


def build_hair_ponytail(B, hat=False):
    t, fresh, p = _hair_part(B, "Ponytail", hat=hat)
    s, tail = strips(t, fresh, dict(h=640, c0=0.0, c1=1.0, girth=0.60), dict(h=384, c0=0.0, c1=1.0, girth=0.16))
    tc, lw = _hair(p, B, s, m_top=0.016, m_side=0.005, z_wide=B.eye[2] - 0.095 * B.k, hat=hat, swept=1.0)
    a = _tail_anchor(B, 0.42, hat)
    path = [a + np.array(d) for d in ((0, -0.012, 0.004), (0, 0.016, 0.004), (0, 0.040, -0.014), (0, 0.054, -0.050), (0, 0.058, -0.100),
                                      (0, 0.054, -0.150), (0, 0.048, -0.185), (0, 0.044, -0.205))]
    ra = [0.016, 0.019, 0.025, 0.029, 0.028, 0.023, 0.014, 0.004]
    free_loft(p, path, ra, [r * 0.85 for r in ra], tail, hair_w(B), n=16)
    strands(s, 10)
    strands(tail, 12, 0.70, 1.18)
    s.shade(lambda A, C: 0.90 + 0.24 * gs(C, 0.42, 0.10))
    tail.paint(tail.band(0.085, 0.135), col=DARK, fixed=True)                       # the tie
    _hairline(B, s, tc, lw, seed=3, ragged=0.05)
    return p


def build_hair_bun(B, hat=False):
    t, fresh, p = _hair_part(B, "Bun", hat=hat)
    s, bun = strips(t, fresh, dict(h=640, c0=0.0, c1=1.0, girth=0.60), dict(h=384, c0=0.0, c1=1.0, girth=0.22))
    tc, lw = _hair(p, B, s, m_top=0.015, m_side=0.005, z_wide=B.eye[2] - 0.095 * B.k, hat=hat, swept=1.0)
    a = _tail_anchor(B, 0.62, hat)
    r = 0.040
    out = (a - B.head_c) / np.linalg.norm(a - B.head_c)
    c = a + out * r * 0.55
    us = np.linspace(-1.0, 1.0, 11)
    path = [c + out * u * r * 0.85 for u in us]
    ra = [max(math.sqrt(max(0.0, 1.0 - u * u)) * r, 0.004) for u in us]
    free_loft(p, path, ra, ra, bun, HEAD_W, n=18, ref=(1.0, 0.0, 0.0))
    strands(s, 11)
    strands(bun, 13, 0.70, 1.18)
    bun.shade(lambda A, C: 1.0 - 0.20 * gs(C, 0.08, 0.05))
    s.shade(lambda A, C: 0.90 + 0.24 * gs(C, 0.42, 0.10))
    _hairline(B, s, tc, lw, seed=3, ragged=0.05)
    return p


# ---------------------------------------------------------------- brows and facial hair

def build_brows(B):
    """Eyebrows: a strip over each brow ridge, in the hair's colour."""
    f = B.sex == "f"
    t, fresh = texture("brows_" + B.sex, 256, HAIR_GREY)
    s, = strips(t, fresh, dict(h=64, c0=0.0, c1=1.0, girth=1.0, loop=False, w=256, x0=0))
    p = Part("Body_Brows", B, material("angler_brows_%s_soft" % B.sex, t))
    H, k = B.head, B.k
    x0, x1 = 0.006 * k, (0.055 if f else 0.060) * k
    zb = B.eye[2] + (0.0260 if f else 0.0230) * k
    tilt = 0.013 if B.old else 0.005 if f else 0.009             # (level brows: with their inner ends up everyone looked worried)
    us, vs = np.linspace(0, 1, 13), np.linspace(0, 1, 5)
    for side in (1.0, -1.0):                                   # (each laid on its own side: the face is not quite even, and a mirrored one sank into the skin)
        pts = np.zeros((5, 13, 3))
        uv = np.zeros((5, 13, 2))
        for j, v in enumerate(vs):
            for i, u in enumerate(us):
                q, nr = H.front(side * (x0 + (x1 - x0) * u), zb + ((v - 0.5) * (0.029 if B.old else 0.024) + tilt * (u - 0.45)) * k)
                pts[j, i] = q + nr * 0.0014
                uv[j, i] = s.uv(u, v)
        p.sheet(pts, uv, HEAD_W, flip=side < 0)
    if fresh:
        U, V = s.A, s.C
        arch = 0.44 + (0.20 if f else 0.10) * np.sin(math.pi * np.clip(U * 1.1, 0, 1) ** 0.9) - (0.06 if f else 0.02) * U
        th = (0.19 if f else 0.30) * (1.0 - 0.60 * U ** 1.5) * (0.45 + 0.55 * ss(0.0, 0.22, U))
        d = np.abs(V - arch) / np.maximum(th, 1e-3)
        rng = np.random.default_rng(5)
        hairs = blur1(rng.random((64, 256)), 0.7, 0)
        hairs = 0.55 + 0.45 * np.roll(hairs, 3, axis=1)
        al = ss(1.0, 0.35, d) * ss(1.0, 0.90, U) * ss(0.0, 0.10, U) * hairs
        t.m[s.sl] = np.clip(al * (0.95 if f else 0.90), 0, 1)
        t.a[s.sl] *= (0.42 + 0.28 * rng.random((64, 256)))[..., None]
    return p


BEARD_LAT = (-1.22, 0.30)


def _beard(B, name, shape, thick, soft=False, seed=3):
    """Facial hair: one sheet over the lower face, cut to shape by its texture. soft:
    stubble, a fine see-through shadow (material "_soft") rather than a cut-out."""
    n = 512
    t, fresh = texture("beard_" + shape, n, HAIR_GREY)
    s, = strips(t, fresh, dict(h=n, c0=BEARD_LAT[0], c1=BEARD_LAT[1], girth=0.30, loop=False, w=n, x0=0))
    p = Part("Beard_" + name, B, material("angler_beard_%s_%s" % (shape, "soft" if soft else "cut"), t))
    H, k = B.head, B.k
    a0, a1 = 0.515, 0.985
    A = np.linspace(a0, a1, 49)
    LAT = np.linspace(BEARD_LAT[0], BEARD_LAT[1], 41)
    AA, LL = np.meshgrid(A, LAT)
    eye, tip = B.eye, B.nose_tip
    mw, my, mz = B.mouth
    cz = B.chin_z

    def burns(a, Z):
        """The sideburns, in front of the ears: their front edge carries on down from the
        hairline (HAIRLINE), so beard and hair are one, and widens into the cheek."""
        d = np.abs(wrap(a - FRONT))
        h = (Z - eye[2]) / k
        fore = np.interp(h, [-0.075, -0.055, -0.035, -0.018, 0.0, 0.015], [0.118, 0.140, 0.158, 0.170, 0.172, 0.168])
        return ss(fore - 0.004, fore + 0.004, d) * ss(0.216, 0.208, d) * ss(0.014, 0.008, h) * ss(cz - 0.004, cz + 0.004, Z)

    def zones(Pt, a):
        """How much beard at each point (0..1, soft-edged) and its height."""
        X, Z = np.abs(Pt[..., 0]), Pt[..., 2]
        nz = tip[2] - 0.011 * k                                   # under the nose
        ear = B.ear_x - 0.016
        lips = ss(1.0, 0.78, np.hypot(X / (mw + 0.002), (Z - mz) / (0.0095 * k)))
        u = np.clip(X / ear, 0, 1)
        cheek = mz + 0.014 * k + u ** 3.0 * (eye[2] - 0.046 * k - mz)          # the top edge of a full beard
        full = ss(0.004, -0.004, Z - cheek) * ss(-0.005, 0.005, Z - (cz - 0.035))
        full = np.maximum(full * ss(0.216, 0.208, np.abs(wrap(a - FRONT))), burns(a, Z)) * (1.0 - ss(0.019 * k, 0.012 * k, X) * ss(nz - 0.001, nz + 0.003, Z))     # (not up the nose)
        um = X / (mw + 0.012)
        lo = mz + 0.006 * k
        zc = (lo + nz) / 2 - 0.014 * k * um ** 2                  # drooping to the corners of the mouth
        stache = ss(1.0, 0.65, np.abs(Z - zc) / ((nz - lo) * 0.76 * (1.0 - 0.34 * um ** 2))) * ss(1.0, 0.85, um)
        top, bot = mz - 0.010 * k, cz - 0.022
        chin = ss(1.0, 0.75, np.hypot(X / (mw + 0.006), (Z - (top + bot) / 2) / ((top - bot) / 2)))
        chin = chin * ss(0.100, 0.085, np.abs(wrap(a - FRONT)))      # (no tufts round along the jaw)
        bars_in = 0.0 if B.old else 0.006 * ss(mz, cz, Z)
        bars = ss(1.0, 0.6, np.abs(X - mw - 0.0045 + bars_in) / 0.0075) * ss(bot + 0.01, top - 0.004, Z) * ss(mz + 0.010 * k, mz + 0.002 * k, Z)
        # a horseshoe: a bushy moustache hanging over the upper lip, and a bar down each side to the jaw
        zb_ = (mz + nz) / 2 + 0.0012 * k - 0.006 * k * um ** 2
        bush = ss(1.0, 0.72, np.abs(Z - zb_) / ((nz - mz) * 0.62)) * ss(mw + 0.017, mw + 0.013, X)
        legs = ss(1.0, 0.72, np.abs(X - mw - 0.0035 - 0.003 * ss(mz, cz, Z) + bars_in) / 0.0092) * ss(cz - 0.008, cz + 0.002, Z) * ss(mz + 0.010 * k, mz + 0.002 * k, Z)
        if shape == "full":                                       # its moustache fills in from the nose down over the upper lip
            over = ss(mw + 0.016, mw + 0.010, X) * ss(0.0045 * k, 0.0015 * k, Z - nz + 0.012 * k * ss(0.5 * mw, mw + 0.012, X)) * ss(mz - 0.002 * k, mz + 0.001 * k, Z)
            return np.maximum(full * (1.0 - lips), over) * (1.0 - lips * ss(mz + 0.0025 * k, mz - 0.0005 * k, Z)), Z
        if shape == "horseshoe":
            return np.maximum(bush, legs) * (1.0 - lips * ss(mz + 0.004 * k, mz, Z)), Z
        return {"full": full, "stubble": full, "moustache": stache,
                "goatee": np.maximum(np.maximum(stache, chin), bars)}[shape] * (1.0 - lips), Z

    P0 = H.pt(AA, LL, 0.0)
    cover, Zg = zones(P0, AA)
    cover = blur2(cover, 1.0)
    low = ss(mz + 0.012 * k, cz, Zg)                               # fuller toward the chin
    if shape == "horseshoe":
        low = np.full_like(low, 0.75)
    m = 0.0009 if soft else 0.0015 + thick * cover * (0.45 + 0.55 * low)
    if shape == "full":                                            # thin at its edges, and at the top as close as the hair it goes in under
        up = ss(eye[2] - 0.002 * k, eye[2] - 0.050 * k, Zg)
        m = 0.0010 + (0.0008 + thick * blur2(cover, 2.2) ** 1.5 * (0.30 + 0.70 * low)) * up
        lip = ss(mw + 0.018, mw + 0.006, np.abs(P0[..., 0])) * gs(Zg, mz + 0.006 * k, 0.007 * k)
        m = np.maximum(m, 0.0075 * lip * ss(0.05, 0.45, cover))   # (the lip stands out: the moustache has to stand clear of it)
    p.sheet(H.pt(AA, LL, m), s.uv((AA - a0) / (a1 - a0), LL), HEAD_W)
    if shape == "full":
        # Seen from the middle of the head the nose hides the lip right under it, so the
        # sheet has a gap there. This patch, laid on from the front, fills it. It is
        # coloured with the solid hair of the chin below, and its sides go in under the sheet.
        half, nz = 0.0150 * k, tip[2] - 0.011 * k
        X, V = np.meshgrid(np.linspace(-half, half, 13), np.linspace(0.0, 1.0, 9))
        Z = mz + 0.0022 * k + V * (nz + 0.0030 * k - mz - 0.0022 * k)
        # how far out the lip stands in each column, as one smooth curve that clears all of it
        # (sampled between the gap of the mouth and the underside of the nose)
        out = np.array([min(H.front(x, mz + h * (nz - mz))[0][1] for h in (0.25, 0.35, 0.45, 0.55, 0.65)) for x in X[0]])
        curve = np.polyval(np.polyfit(X[0], out, 2), X[0])
        curve = curve - max(float((curve - out).max()), 0.0)
        Y = curve[None, :] - (0.0020 + 0.0030 * ss(1.0, 0.45, np.abs(X) / half)) * k * ss(1.25, 0.55, V)
        l0, l1 = (float(H.at_height(FRONT, z)) for z in (cz + 0.004 * k, mz - 0.016 * k))
        a = FRONT + X / (TAU * 0.095 * k)
        p.sheet(np.stack([X, Y, Z], axis=-1), s.uv((a - a0) / (a1 - a0), l0 + (l1 - l0) * V), HEAD_W)
    if fresh:
        Pt = H.pt(a0 + s.A * (a1 - a0), s.C, 0.0)
        cov, Zt = zones(Pt, a0 + s.A * (a1 - a0))
        rng = np.random.default_rng(seed)
        if soft:
            cov = blur2(cov, 5.0) * ss(eye[2] + 0.004 * k, eye[2] - 0.045 * k, Zt)     # (fading out up the sideburns)
            grain = rng.random(cov.shape)
            t.m[s.sl] = np.clip(cov * (0.05 + 0.34 * grain ** 2.2), 0.0, 1.0)
            t.a[s.sl] *= (0.50 + 0.20 * rng.random((n, n)))[..., None]
        else:
            wisp = blur2(rng.random((n, n)), 1.2) - 0.5           # hairs end raggedly
            edge = blur2(cov, 2.0) + wisp * 0.9
            if shape == "full":                                    # clipped shorter toward the top: skin shows between the hairs
                short = ss(eye[2] - 0.034 * k, eye[2] + 0.012 * k, Zt)
                edge = edge - short * (0.10 + 0.9 * blur2(rng.random((n, n)), 0.8))
            t.m[s.sl] = ss(0.40, 0.50, edge) * FIXED
            strands(s, seed, 0.66, 1.16)
            s.shade(1.0 - 0.25 * ss(0.75, 0.45, blur2(cov, 6.0)))
    return p


def build_beard_full(B):
    return _beard(B, "Full", "full", 0.011)


def build_beard_stubble(B):
    return _beard(B, "Stubble", "stubble", 0.0, soft=True)


def build_beard_moustache(B):
    return _beard(B, "Moustache", "moustache", 0.004)


def build_beard_horseshoe(B):
    return _beard(B, "Horseshoe", "horseshoe", 0.012, seed=9)


def build_beard_goatee(B):
    return _beard(B, "Goatee", "goatee", 0.007)


# ---------------------------------------------------------------- hats

def _edge(B, front, back, turn=0.0, m=0.015):
    """Latitude of a hat's edge round the head: `front` metres above the eyes at the
    hat's front, `back` at its back. turn = 0.5 wears it backwards."""
    z = lambda A: B.eye[2] + (front + back) / 2 * B.k + (front - back) / 2 * B.k * np.cos(TAU * (A - FRONT - turn))
    return lambda A: B.head.at_height(A, z(A), m)


def _crown(p, B, strip, lat_e, m, height, rows=18, n=72, bump=None, hem=0.004):
    """A hat's crown from its edge to the top, the edge rolled under. bump(A, t) adds to m."""
    H = B.head
    out = [(-0.035, m - hem * 2.5, 0.0), (-0.004, m - hem * 2, 0.0), (-0.010, m - hem * 0.6, 0.0), (-0.006, m, 0.0)]
    for i in range(rows):
        t = i / rows
        mm = (lambda A, t=t: m + bump(A, t)) if bump else m
        out.append((t, mm, t * height))
    ids = head_sheet(p, H, strip, lat_e, out, n)
    top = H.pt(np.array([0.0]), np.array([math.pi / 2]), m + (float(np.ravel(bump(np.array([FRONT]), 1.0))[0]) if bump else 0.0))[0]
    p.fan(ids[-1], top, strip.uv(0.5, height)[()], HEAD_W)
    return top


FISH = [(-0.021, 0.000), (-0.012, 0.0075), (0.000, 0.0095), (0.011, 0.0060), (0.017, 0.0015), (0.026, 0.0085), (0.0245, 0.000),
        (0.026, -0.0085), (0.017, -0.0015), (0.011, -0.0060), (0.000, -0.0095), (-0.012, -0.0075)]


def _fish(strip, a, c, col, size=1.0):
    """The cap's badge: a little bass, pointing left."""
    X, Y = strip.da(a) / size, (strip.C - c) / size
    inside = np.zeros(X.shape, dtype=bool)
    pts = FISH
    for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1]):
        cond = ((y0 > Y) != (y1 > Y)) & (X < (x1 - x0) * (Y - y0) / (y1 - y0 + 1e-12) + x0)
        inside ^= cond
    strip.paint(blur2(inside.astype(np.float64), 0.8), col=col, fixed=True)
    strip.paint(strip.disc(a - 0.013 * size / strip.girth, c + 0.003 * size, 0.0016 * size), col=(0.95, 0.95, 0.9), fixed=True)
    strip.paint(strip.line(a - 0.004 * size / strip.girth, c - 0.002 * size, a + 0.012 * size / strip.girth, c - 0.001 * size, 0.0016 * size), col=(0.62, 0.72, 0.52), fixed=True)


def _dome(B, A, lat_e, m, turn, rows, high):
    """A ball cap's crown as rings of points from its edge up: rising nearly straight off
    the edge (most of all in front, where the panels are stiff), then rolling over to a
    button a finger above the head. It fits the skull at the edge and stands clear above."""
    H, k = B.head, B.k
    E = H.pt(A, lat_e(A), m)
    d = np.abs(wrap(A - FRONT - turn))
    front = ss(0.20, 0.05, d)
    F = np.array([math.cos(TAU * (FRONT + turn)), math.sin(TAU * (FRONT + turn))])
    top = np.array([B.head_c[0] + F[0] * 0.004, B.head_c[1] + F[1] * 0.004, B.head_top + (0.017 + high) * k])
    p_out, p_up = 0.66 - 0.24 * front, 0.92 - 0.06 * front
    out = []
    for i in range(rows):
        th = i / rows * math.pi / 2
        out_k, up_k = math.cos(th) ** p_out, math.sin(th) ** p_up if i else 0.0 * A
        q = np.empty_like(E)
        q[:, :2] = top[:2] + (E[:, :2] - top[:2]) * out_k[:, None]
        q[:, 2] = E[:, 2] + (top[2] - E[:, 2]) * up_k
        r = q - H.c                                              # never inside the head, or the hair pressed under it
        ln = np.linalg.norm(r, axis=1)
        lat = np.arcsin(np.clip(r[:, 2] / ln, -1, 1))
        a = (np.arctan2(r[:, 1], r[:, 0]) / TAU) % 1.0
        q = H.c + r * (np.maximum(ln, H.radius(a, lat) + 0.0075) / ln)[:, None]
        out.append(q)
    return E, out, top


CAP_TOP = 0.16                       # the crown strip's length, edge to button


def build_cap(B, trucker=False, turn=0.0):
    """A baseball cap: six panels fitted close round the head and stiff in front, and a
    curved peak. trucker: a taller foam front, mesh behind, a snap strap and a flatter
    peak. turn: worn backwards (0.5) or sideways. The cloth is laid on the cap's own
    round, so its badge, seams and strap turn with it. The badge is the game's to pick
    (AnglerLook.BADGES, drawn in tex/badges.png on the front panels)."""
    name = "trucker" if trucker else "cap"
    t, fresh = texture(name)
    crown, brim = strips(t, fresh, dict(h=640, c0=-0.01, c1=0.17, girth=0.60), dict(h=384, c0=0.0, c1=1.0, girth=0.20))
    p = Part("Hat_" + name.capitalize() + {0.0: "", 0.5: "Back"}.get(turn, "Side"), B, material("angler_" + name, t))
    H, k = B.head, B.k
    n = 72
    L = cols(n)                                                             # round the cap, its front at FRONT
    A = L + turn                                                            # round the head
    m = 0.0085
    if turn == 0.5:
        lat_e = _edge(B, 0.040, 0.004, 0.0, m)
    elif turn == 0.0:
        lat_e = _edge(B, 0.047, 0.000, 0.0, m)
    else:
        lat_e = _edge(B, 0.046, 0.006, 0.0, m)
    E, rings, top = _dome(B, A, lat_e, m, turn, 18, 0.007 if trucker else 0.0)
    out = np.stack([np.cos(TAU * A), np.sin(TAU * A), 0 * A], axis=1)
    under = [E - out * 0.004 + np.array([0, 0, 0.010]), E - out * 0.0035, E - out * 0.0015 - np.array([0, 0, 0.0016])]     # the sweatband, turned in
    pts = np.array(under + rings)
    cu = [-0.010, -0.007, -0.003] + [CAP_TOP * i / len(rings) for i in range(len(rings))]
    Auv = np.append(L, 1.0)
    ids = p.sheet(pts, np.array([crown.uv(Auv, np.full(n + 1, c)) for c in cu]), HEAD_W, loop=True)
    p.fan(ids[-1], top, crown.uv(0.02, 0.165)[()], HEAD_W)
    ang = TAU * np.arange(10) / 10                                         # the button on top
    ring = lambda r, h: top + np.array([0, 0, h]) + r * np.stack([np.cos(ang), np.sin(ang), 0 * ang], axis=1)
    ids = p.sheet(np.array([ring(0.0085, -0.002), ring(0.0085, 0.0025), ring(0.005, 0.0045)]),
                  np.broadcast_to(crown.uv(0.02, 0.165)[()], (3, 11, 2)), HEAD_W, loop=True)
    p.fan(ids[-1], top + np.array([0, 0, 0.0045]), crown.uv(0.02, 0.165)[()], HEAD_W)
    # the peak: a board out from the front of the edge, bent down at its sides
    af = FRONT + turn
    F = np.array([math.cos(TAU * af), math.sin(TAU * af), 0.0])
    half = 0.168
    length, arch, tilt = (0.070 * k, 0.012, 0.16) if trucker else (0.068 * k, 0.021, 0.24)
    US = np.linspace(-1.0, 1.0, 29)
    VS = [0.0, 0.12, 0.3, 0.5, 0.7, 0.86, 0.95, 1.0]
    rows = []
    for u in US:
        a = af + u * half
        e = H.pt(np.array([a]), lat_e(np.array([a])), m - 0.001)[0]
        reach = length * (1.0 - abs(u) ** 2.6) ** 0.62

        def at(v, under_):
            q = e + F * reach * v
            q[2] -= tilt * reach * v + arch * u * u * ss(0.0, 1.0, v) - 0.004 * math.sin(math.pi * v) * (1 - u * u) + (0.0035 if under_ else 0.0)
            return q
        rows.append([at(v, True) for v in VS] + [at(1.0, False) + F * 0.0012 + np.array([0, 0, -0.0017])] + [at(v, False) for v in reversed(VS)])
    cu = [0.5 + 0.5 * v for v in VS] + [1.0] + [0.5 * v for v in reversed(VS)]    # strip: top 0..0.5, underside 0.5..1
    uv = np.array([[brim.uv((u + 1) / 2, c) for c in cu] for u in US])
    p.sheet(np.array(rows), uv, HEAD_W)
    if trucker:                                                             # the snap strap across the opening at the back
        s_ = np.linspace(-0.066, 0.066, 11)
        Ls = FRONT + 0.5 + s_
        lo = lat_e(Ls + turn)
        z = np.array([0, 0, 1.0])
        e = H.pt(Ls + turn, lo, m - 0.0015)
        p.sheet(np.array([e + z * h for h in (0.001, 0.010)]), np.array([crown.uv(Ls % 1.0, np.full(11, c)) for c in (-0.008, -0.002)]), HEAD_W)
    if fresh:
        d = np.abs(wrap(crown.A - FRONT))
        if trucker:
            foam = ss(0.170, 0.166, d) * ss(0.0, 0.003, crown.C)
            holes = np.hypot((crown.da(0.0) % 0.0052) - 0.0026, (crown.C % 0.0052) - 0.0026)
            crown.paint((1 - foam) * crown.band(0.008, 0.150) * ss(0.0019, 0.0012, holes), k=0.45)      # the mesh
            crown.paint(foam, col=CREAM, fixed=True)
            for s_ in (0.168, -0.168):
                crown.seam(FRONT + s_, 0.0, FRONT + s_, CAP_TOP, k=0.55, w=0.0022)
        for i in range(6):
            a = FRONT + i / 6.0
            if trucker and i in (1, 5):
                continue
            crown.seam(a, 0.0, a, 0.17, k=0.66, w=0.0018, stitch=True)
            if not trucker:
                crown.paint(crown.disc(a + 1 / 12.0, 0.108, 0.0030), k=0.45)        # eyelets
                crown.paint(crown.disc(a + 1 / 12.0, 0.108, 0.0013), k=0.35)
        crown.paint(crown.band(-0.01, -0.001), k=0.62)                       # the sweatband
        crown.paint(crown.line(0.0, 0.006, 1.0, 0.006, 0.0012, 0.0006), k=0.74)
        if trucker:
            r_ = np.hypot(crown.da(FRONT + 0.5) / 0.037, crown.C / 0.036)
            crown.paint(ss(1.30, 1.0, r_), k=0.75)
            strap = crown.band(-0.01, -0.0005) * (np.abs(crown.da(FRONT + 0.5)) < 0.046)
            crown.paint(ss(1.0, 0.94, r_) * (crown.C > -0.0005), cut=True)
            crown.paint(strap, col=DARK, fixed=True)
        crown.paint(crown.disc(0.02, 0.165, 0.012), k=0.86)
        brim.paint(brim.band(0.5, 1.0), k=0.60)                              # the underside
        for c in (0.07, 0.14, 0.21, 0.28, 0.35, 0.42):
            brim.paint(brim.line(0.0, c, 1.0, c, 0.0016, 0.0008), k=0.80)
        t.weave(0.03, 3)
        t.grain(0.05, 3)
    return p


def _worn(trucker, turn):
    return lambda B: build_cap(B, trucker, turn)


CAPS = {"Cap": _worn(False, 0.0), "CapBack": _worn(False, 0.5), "CapSide": _worn(False, 0.19),
        "Trucker": _worn(True, 0.0), "TruckerBack": _worn(True, 0.5), "TruckerSide": _worn(True, 0.19)}


def _brim_all_round(p, B, strip, lat_e, m, width, drop, n=72, wave=0.0, thick=0.004):
    """A brim the whole way round a hat's edge, sloping down by `drop` (radians)."""
    H = B.head
    A = cols(n)
    e = H.pt(A, lat_e(A), m - 0.002)
    out = np.stack([np.cos(TAU * A), np.sin(TAU * A), 0 * A], axis=1)
    VS = [0.0, 0.2, 0.45, 0.7, 0.9, 1.0]

    def at(v, under):
        q = e + out * (width * v * math.cos(drop))[..., None] if np.ndim(width) else e + out * (width * v * math.cos(drop))
        q = q.copy()
        q[:, 2] -= width * v * math.sin(drop) + wave * np.sin(TAU * A * 3 + 0.6) * v * v + (thick if under else 0.0)
        return q
    rows = [at(v, True) for v in VS] + [at(1.0, False) + out * 0.002 + np.array([0, 0, -thick / 2])] + [at(v, False) for v in reversed(VS)]
    cu = [0.5 + 0.5 * v for v in VS] + [1.0] + [0.5 * v for v in reversed(VS)]
    Auv = np.append(A, 1.0)
    uv = np.array([strip.uv(Auv, np.full(n + 1, c)) for c in cu])
    p.sheet(np.array(rows), uv, HEAD_W, loop=True, flip=True)


def build_bucket(B):
    """A fisherman's bucket hat: a soft crown with a band and a stitched brim all round."""
    t, fresh = texture("bucket")
    crown, brim = strips(t, fresh, dict(h=600, c0=-0.01, c1=0.17, girth=0.63), dict(h=424, c0=0.0, c1=1.0, girth=0.80))
    p = Part("Hat_Bucket", B, material("angler_bucket", t))
    m = 0.016
    lat_e = _edge(B, 0.046, 0.026, 0.0, m)
    bump = lambda A, t: 0.008 * math.sin(math.pi * min(t * 1.25, 1.0)) ** 0.5 - 0.002 * ss(0.8, 1.0, t)      # squarer shoulders, flat top
    _crown(p, B, crown, lat_e, m, 0.16, bump=bump)
    _brim_all_round(p, B, brim, lat_e, m, 0.068 * B.k, math.radians(34), wave=0.004)
    if fresh:
        crown.shade(lambda A, C: 1.0 - 0.07 * (gs(wrap(A), 0, 0.06) + gs(wrap(A - 0.5), 0, 0.06)))
        crown.paint(crown.band(-0.01, 0.030), k=0.74)                        # the band
        crown.seam(0.0, 0.030, 1.0, 0.030, k=0.6, stitch=True)
        crown.seam(0.0, 0.112, 1.0, 0.112, k=0.78, stitch=True)                # where the top is sewn on
        for a in (0.0, 0.5):
            crown.seam(a, 0.03, a, 0.112, k=0.8)
            for da in (-0.035, 0.035):                                        # brass vents
                crown.paint(crown.disc(a + da, 0.080, 0.0042), col=BRASS, fixed=True)
                crown.paint(crown.disc(a + da, 0.080, 0.0020), col=DARK, fixed=True)
        brim.paint(brim.band(0.5, 1.0), k=0.70)
        for c in (0.08, 0.16, 0.24, 0.32, 0.40, 0.47):
            brim.paint(brim.line(0.0, c, 1.0, c, 0.0012, 0.0006, dash=(0.006, 0.004)), k=0.80)
        t.weave(0.035, 3)
        t.grain(0.05, 4)
    return p


def build_beanie(B):
    """A thick rib-knit beanie with a turned-up cuff, pulled down over the tops of the ears."""
    t, fresh = texture("beanie")
    knit, = strips(t, fresh, dict(h=1000, c0=-0.02, c1=0.20, girth=0.64))
    p = Part("Hat_Beanie", B, material("angler_beanie", t))
    H = B.head
    m = 0.016
    lat_e = _edge(B, 0.030, -0.012, 0.0, m)
    ears = lambda A: 0.012 * (gs(wrap(A), 0, 0.07) + gs(wrap(A - 0.5), 0, 0.07))      # room for the ears under it
    cuff_t = 0.30
    rows = [(-0.02, m - 0.010, 0.0), (-0.012, lambda A: m + ears(A), 0.0), (-0.004, lambda A: m + 0.008 + ears(A), 0.004)]
    for i in range(7):
        t_ = cuff_t * i / 6
        rows.append((t_, (lambda A, t_=t_: m + 0.009 + ears(A) * (1 - t_ / cuff_t * 0.6)), 0.006 + 0.055 * i / 6))
    rows += [(cuff_t + 0.012, lambda A: m + 0.008 + ears(A) * 0.4, 0.064), (cuff_t + 0.018, lambda A: m + 0.002 + ears(A) * 0.3, 0.068)]
    for i in range(1, 15):
        t_ = cuff_t + 0.018 + (1.0 - cuff_t - 0.018) * i / 15
        rows.append((t_, (lambda A, t_=t_: m + 0.002 + ears(A) * 0.3 * (1 - ss(cuff_t, 0.6, t_)) + 0.010 * ss(0.55, 1.0, t_)), 0.068 + 0.12 * i / 15))
    ids = head_sheet(p, H, knit, lat_e, rows, 80)
    top = H.pt(np.array([0.0]), np.array([math.pi / 2]), m + 0.014)[0]
    p.fan(ids[-1], top, knit.uv(0.5, 0.19)[()], HEAD_W)
    if fresh:
        ribs = 0.5 + 0.5 * np.cos(knit.A * TAU * 64)
        knit.shade(0.80 + 0.22 * ribs)
        knit.shade(lambda A, C: 1.0 - 0.05 * (np.floor(C / 0.0022) % 2))       # rows of stitches
        knit.paint(knit.band(-0.02, 0.064), k=1.05)                           # the cuff catches the light
        knit.paint(knit.band(0.062, 0.070), k=0.62)                           # and shades the knit above it
        knit.paint(knit.box(FRONT, 0.034, 0.040, 0.022, r=0.002), col=(0.20, 0.20, 0.20), fixed=True)   # label
        knit.paint(knit.box(FRONT, 0.034, 0.032, 0.014, r=0.002), col=(0.86, 0.83, 0.76), fixed=True)
        _fish(knit, FRONT, 0.034, (0.20, 0.36, 0.24), 0.55)
        knit.shade(lambda A, C: 1.0 - 0.15 * ss(0.16, 0.20, C))               # gathers at the crown
        t.grain(0.06, 5)
    return p


# ---------------------------------------------------------------- scene

def collection(name):
    coll = bpy.data.collections.get(name)
    if coll is None:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    for ob in list(coll.objects):
        me = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        if me and me.users == 0:
            bpy.data.meshes.remove(me)
    return coll


def find_rig():
    arm = next((o for o in bpy.data.objects if o.type == "ARMATURE" and o.get("angler_rig")), None)
    if arm is None:
        arm, _ = core.ybot_rest(YBOT)
        arm["angler_rig"] = True
        arm.name = "Armature"
    bpy.context.view_layer.update()
    return arm, {b.name: tuple(arm.matrix_world @ b.head_local) for b in arm.data.bones}


def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_animations=False,
                              export_yup=True, export_image_format="NONE", export_skins=True)


def save_joints(key, B):
    """Adds this body's joints to joints.json, in the game's frame (y up, facing +z):
    the game moves the animation skeleton's joints there (AnglerModel._fit_skeleton)."""
    path = os.path.join(OUT, "joints.json")
    data = json.load(open(path)) if os.path.exists(path) else {}
    data[key] = {b.replace(":", "_"): [round(float(p[0]), 5), round(float(p[2]), 5), round(float(-p[1]), 5)] for b, p in sorted(B.rest.items())}
    with open(path, "w") as fh:
        json.dump(data, fh, indent=1, sort_keys=True)
        fh.write("\n")


def eye_texture(src, dst):
    """The eye: a drawn iris (fibres, a lighter ring round the pupil, a dark rim, the lid's
    shadow across the top) in a grey the game tints (alpha 0.6), in an off-white that
    dulls and reddens toward the corners. Laid out as MakeHuman's own, two eyes to the sheet."""
    img = bpy.data.images.load(src, check_existing=False)
    w, h = img.size
    X, Y = np.meshgrid(np.arange(w) + 0.5, np.arange(h) + 0.5)
    rgb, al = np.ones((h, w, 3)) * np.array([0.62, 0.52, 0.47]), np.ones((h, w))
    rng = np.random.default_rng(8)
    for cx, cy in ((722.0, h - 304.0), (297.0, h - 726.0)):
        dx, dy = X - cx, Y - cy
        r, an = np.hypot(dx, dy), (np.arctan2(dy, dx) / TAU) % 1.0
        on = r < 292.0
        white = np.array([0.84, 0.81, 0.77])[None, None] * (1.0 - 0.30 * ss(150.0, 285.0, r) - 0.16 * ss(20.0, 170.0, dy))[..., None]
        white = white * (1 - 0.5 * ss(170.0, 285.0, r)[..., None]) + np.array([0.70, 0.42, 0.37]) * 0.5 * ss(170.0, 285.0, r)[..., None]
        R = 138.0
        u = r / R
        fib = np.zeros_like(r)
        for m, amp, inner in ((512, 0.55, 0.0), (190, 0.45, 0.3)):
            line = blur1(rng.random((1, m)), 0.8, 1, loop=True)[0]
            line = (line - line.mean()) / line.std()
            fib += amp * np.interp((an * m + 3.0 * np.sin(u * 5.0) * inner) % m, np.arange(m + 1), np.append(line, line[0]))
        iris = 0.62 + 0.13 * fib * ss(0.32, 0.55, u)
        iris += 0.30 * gs(u, 0.47, 0.08)                                    # the ring round the pupil
        iris *= 1.0 - 0.72 * ss(0.78, 0.98, u)                              # the dark rim
        iris *= 1.0 - 0.42 * ss(-0.1, 0.75, dy / R) + 0.0                   # under the upper lid
        iris *= 1.0 + 0.45 * gs(np.hypot(dx - 0.18 * R, dy + 0.52 * R) / R, 0.0, 0.34)      # light gathers low down
        iris *= 1.0 - 0.97 * ss(0.37, 0.32, u)                              # the pupil
        k = ss(1.02, 0.97, u)[..., None]
        out = white * (1 - k) + np.clip(iris, 0.015, 1.0)[..., None] * k
        rgb[on] = out[on]
        al = np.where(on & (u < 1.0), 0.6, al)
    out = bpy.data.images.new("eyes", w, h, alpha=True)
    out.alpha_mode = "CHANNEL_PACKED"
    out.pixels.foreach_set(np.concatenate([np.clip(rgb, 0, 1), al[..., None]], -1).astype(np.float32).ravel())
    out.filepath_raw = dst
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(img)
    bpy.data.images.remove(out)


ORDER = ["m_normal", "m_thin", "m_heavy", "f_normal", "f_thin", "f_heavy"]     # m_normal first: it paints the textures


def main(keys=None, do_export=True, parts=None):
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    arm, rest = find_rig()
    base = core.Base()
    keys = [k for k in ORDER if not keys or k in keys]
    if "m_normal" not in keys:
        keys = ["m_normal"] + keys                        # (still built, for the paint; not exported)
    built = {}
    for key in keys:
        B = Body(base, key, rest)
        coll = collection("Angler_" + key)
        _RASTER.clear()
        obs = [f(B).build(arm, coll) for f in (parts or PARTS)]
        built[key] = (B, obs)
        if do_export:
            os.makedirs(OUT, exist_ok=True)
            export([arm] + obs, os.path.join(OUT, "angler_%s.glb" % key))
            save_joints(key, B)
            for o in obs:                                 # frees the plain names for the next body
                o.name = "%s.%s" % (o.name, key)
        coll.hide_viewport = key != keys[0]
    if do_export:
        for t in TEXES.values():
            t.save(os.path.join(OUT, "tex"))
        eye_texture(os.path.join(core.MH, "eyes", "brown_eye.png"), os.path.join(OUT, "tex", "eyes.png"))
    return arm, built


def under(build):
    """A top that can be worn under something: its second UV set tells the game's shader
    which of it to drop there (u: 1 at the neck, which a closed jacket still shows;
    v: half its height, so a bib can hide the tails it would otherwise poke through)."""
    def f(B):
        p = build(B)
        v = np.array(p.v)
        sz = B.rest[P + "LeftArm"][2]
        neck = ss(0.125, 0.105, np.abs(v[:, 0])) * ss(sz - 0.03, sz - 0.01, v[:, 2])
        p.uv2 = np.stack([neck, v[:, 2] * 0.5], 1)
        return p
    return f


PARTS = [
    lambda B: build_skin(B, "Head"), lambda B: build_skin(B, "Torso"), lambda B: build_skin(B, "Arms"),
    lambda B: build_skin(B, "Forearms"), lambda B: build_skin(B, "Hands"), lambda B: build_skin(B, "Legs"), build_eyes, build_brows, build_lashes,
    build_hair_buzz, build_hair_short, build_hair_medium, build_hair_long, build_hair_ponytail, build_hair_bun,
    lambda B: build_hair_buzz(B, True), lambda B: build_hair_short(B, True), lambda B: build_hair_medium(B, True), lambda B: build_hair_long(B, True),
    lambda B: build_hair_ponytail(B, True), lambda B: build_hair_bun(B, True),
    build_beard_stubble, build_beard_moustache, build_beard_horseshoe, build_beard_goatee, build_beard_full,
    CAPS["Cap"], CAPS["CapBack"], CAPS["CapSide"], CAPS["Trucker"], CAPS["TruckerBack"], CAPS["TruckerSide"], build_bucket, build_beanie,
    under(build_tank), under(build_tee), under(build_longsleeve), under(build_flannel),
    build_vest, build_jacket,
    build_pants, build_shorts, build_waders, build_overalls,
    build_boots,
]

# An owner's file holds only a head: his face, and the hair, beard and hat he wears. The
# game hangs it on the body of his build (AnglerModel).
OWNER_HEADS = {
    "bruce": ("m_normal", [lambda B: build_hair_short(B), lambda B: build_hair_short(B, True), build_beard_goatee, CAPS["Cap"]]),
    "harry": ("m_thin", [lambda B: build_hair_medium(B), lambda B: build_hair_medium(B, True), build_beard_horseshoe, CAPS["Cap"]]),
    "ralph": ("m_normal", [lambda B: build_hair_buzz(B), build_beard_goatee]),
}


def main_owners(names=None):
    arm, rest = find_rig()
    base = core.Base()
    build_all = [build_hair_buzz, build_hair_short, build_hair_medium, build_beard_horseshoe, build_beard_goatee, CAPS["Cap"]]
    B0 = Body(base, "m_normal", rest)                      # the shared textures are painted off the usual body, as in main()
    coll = collection("Owner_paint")
    for f in build_all:
        f(B0).build(arm, coll)
    for o in list(coll.objects):
        o.name += ".paint"
    for name in names or OWNER_HEADS:
        key, extra = OWNER_HEADS[name]
        B = Body(base, key, rest, name)
        _RASTER.clear()
        coll = collection("Owner_" + name)
        obs = [f(B).build(arm, coll) for f in [lambda B: build_skin(B, "Head"), build_eyes, build_brows, build_lashes] + extra]
        for o in obs:
            o.name = o.name.split(".")[0]
        export([arm] + obs, os.path.join(OUT, "face_%s.glb" % name))
        for o in obs:
            o.name = "%s.%s" % (o.name, name)
    for n in ("skin_old", "beard_horseshoe", "hair_buzz"):
        TEXES[n].save(os.path.join(OUT, "tex"))


if __name__ == "__main__" or globals().get("RUN", False):
    _args = [a for a in sys.argv[1:] if a in ORDER]
    if "owners" in sys.argv[1:]:
        main_owners([a for a in sys.argv[1:] if a in OWNER_HEADS])
    else:
        main(_args or None, globals().get("EXPORT", True))
