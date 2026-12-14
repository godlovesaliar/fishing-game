"""Builds the Mass Bass angler in Blender and exports it for the game.

Run inside Blender (Scripting tab, or exec() it). It imports Mixamo's Y Bot for its
skeleton, builds a realistically proportioned low-poly figure around that skeleton
with hand-set bone weights and small painted textures (plaid, seams, pockets, folds,
a face, a cap logo), and exports:

    assets/models/angler/angler.glb   every part, skinned to the Mixamo bones
    assets/models/angler/rod.glb      the spinning rod (grip at the origin, tip at +Y 2.0)

Each part is its own mesh named <Slot>_<Variant> (Head_Male, Hair_Bun, Top_Flannel,
Bottom_Waders, Hat_Beanie, Beard_Goatee, ...) with its own texture, so the game can
swap one slot at a time (the Create an Angler screen, scripts/ui/angler_editor.gd).
The game keeps using the Y Bot's skeleton and re-binds these meshes to it, which is
why every Mixamo animation keeps working (see scripts/iso/angler_model.gd).

Body types are shape keys. Every part is built once per body in BODIES (the same
code with a different torso, limb and head shape, so the vertices line up) and the
other bodies are stored as shape keys on the m_normal mesh: m_thin, m_heavy,
f_normal, f_thin, f_heavy. The game sets one of them to 1 on every part, so clothes
always fit the body under them.

Colours: textures are painted in light neutral tones and the game multiplies them by
the colour picked in the editor. A texture's alpha says where that applies: 1 takes
the colour, 0.5 keeps its own (buttons, buckles, the cap logo, eyes). Materials whose
name ends in "_cut" (beards, stubble) use alpha as a cut-out instead and take the
hair colour everywhere.

To add a variant: write another build_<thing>() that returns a Part, add it to
PARTS at the bottom, add it to scripts/iso/angler_look.gd, and run the script again.
"""
import bpy, bmesh, math, os
import numpy as np
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "angler")
YBOT = os.path.join(ROOT, "assets", "animations", "_Basic Locomotion Pack", "Y Bot.fbx")
P = "mixamorig:"
SHARP = math.radians(50)      # edges creased harder than this stay crisp
Z = (0, 0, 1)

SKIN = (0.87, 0.67, 0.54)
HAIR = (0.29, 0.19, 0.12)
RED = (0.72, 0.19, 0.16)
OLIVE = (0.40, 0.44, 0.29)
TRIM = (0.26, 0.30, 0.20)
BOOT = (0.31, 0.24, 0.17)
CAP = (0.74, 0.18, 0.15)
CREAM = (0.92, 0.89, 0.80)
STEEL = (0.62, 0.62, 0.60)


# Alpha of paint that keeps its own colour. Not 0: Godot's importer repaints fully
# transparent pixels ("fix alpha border"), which would wipe the buttons and buckles.
FIXED = 0.5


def mul(c, k):
    return tuple(min(1.0, v * k) for v in c)


# ---------------------------------------------------------------- materials

def _lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def material(name, rgb=(1, 1, 1), rough=0.9, image=None):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except Exception:
        pass
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    col = (_lin(rgb[0]), _lin(rgb[1]), _lin(rgb[2]), 1.0)
    bsdf.inputs["Base Color"].default_value = col
    bsdf.inputs["Roughness"].default_value = rough
    mat.diffuse_color = col
    for n in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
        nt.nodes.remove(n)
    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        tex.interpolation = "Closest"
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        # the alpha rides along so the exporter keeps it: the game reads it as the
        # outfit-colour mask (or, for "_cut" materials, as a cut-out)
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    return mat


# ---------------------------------------------------------------- texture painting

class Tex:
    """A small square texture painted in code. Each loft owns a Strip of it."""

    def __init__(self, name, n, base):
        self.name, self.n = name, n
        self.a = np.empty((n, n, 3), dtype=np.float64)
        self.a[:] = base
        self.m = np.ones((n, n), dtype=np.float64)    # alpha: 1 takes the outfit colour, FIXED keeps its own

    def strip(self, x0, y0, w, h):
        return Strip(self, x0, y0, w, h)

    def noise(self, amount, seed=1):
        rng = np.random.default_rng(seed)
        self.a *= 1.0 + (rng.random((self.n, self.n, 1)) - 0.5) * amount

    def image(self):
        img = bpy.data.images.get(self.name)
        if img is not None and img.size[0] != self.n:
            bpy.data.images.remove(img)
            img = None
        if img is None:
            img = bpy.data.images.new(self.name, self.n, self.n, alpha=True)
        px = np.ones((self.n, self.n, 4), dtype=np.float32)
        px[..., :3] = np.clip(self.a, 0.0, 1.0)
        px[..., 3] = np.clip(self.m, 0.0, 1.0)
        img.pixels.foreach_set(px.ravel())
        img.update()
        img.pack()
        return img


class Strip:
    """A rectangle of a texture wrapped around one loft: `a` runs 0..1 around it,
    `c` is the position along its axis in metres (the same numbers the rings use)."""

    def __init__(self, tex, x0, y0, w, h):
        self.tex, self.x0, self.y0, self.w, self.h = tex, x0, y0, w, h
        self.keys, self.ts = [0.0, 1.0], [0.0, 1.0]

    def t(self, c):
        return float(np.interp(c, self.keys, self.ts))

    def X(self, a):
        return self.x0 + a * self.w

    def Y(self, c):
        return self.y0 + self.t(c) * self.h

    def uv(self, a, c):
        n = self.tex.n
        return ((self.x0 + 0.25 + a * (self.w - 0.5)) / n, (self.y0 + 0.5 + self.t(c) * (self.h - 1)) / n)

    def _clip(self, xa, xb, ya, yb):
        xa, xb = max(xa, self.x0), min(xb, self.x0 + self.w)
        ya, yb = max(ya, self.y0), min(yb, self.y0 + self.h)
        return (slice(ya, max(ya, yb)), slice(xa, max(xa, xb)))

    def _reg(self, a0, a1, c0, c1):
        c0 = self.keys[0] if c0 is None else c0
        c1 = self.keys[-1] if c1 is None else c1
        xa, xb = sorted((int(round(self.X(a0))), int(round(self.X(a1)))))
        ya, yb = sorted((int(round(self.Y(c0))), int(round(self.Y(c1)))))
        return self._clip(xa, max(xb, xa + 1), ya, max(yb, ya + 1))

    def _put(self, s, col, k, fixed=None):
        """fixed: True keeps this colour in game, False lets the outfit colour tint it."""
        reg = self.tex.a[s]
        if col is not None and k is not None:
            reg[:] = reg * (1.0 - k) + np.array(col) * k
        elif col is not None:
            reg[:] = col
        else:
            reg *= k
        if fixed is not None:
            self.tex.m[s] = FIXED if fixed else 1.0

    def fill(self, col=None, a0=0.0, a1=1.0, c0=None, c1=None, k=None, fixed=None):
        """col alone paints, k alone multiplies, both blend toward col by k."""
        self._put(self._reg(a0, a1, c0, c1), col, k, fixed)

    def px(self, a, c, dx, dy, w, h, col=None, k=None, fixed=None):
        x, y = int(round(self.X(a))) + dx, int(round(self.Y(c))) + dy
        self._put(self._clip(x, x + w, y, y + h), col, k, fixed)

    def hline(self, c, a0=0.0, a1=1.0, col=None, k=None, w=1, fixed=None):
        xa, xb = sorted((int(round(self.X(a0))), int(round(self.X(a1)))))
        y = int(round(self.Y(c)))
        self._put(self._clip(xa, xb, y, y + w), col, k, fixed)

    def vline(self, a, c0=None, c1=None, col=None, k=None, w=1, fixed=None):
        c0 = self.keys[0] if c0 is None else c0
        c1 = self.keys[-1] if c1 is None else c1
        x = int(round(self.X(a))) - w // 2
        ya, yb = sorted((int(round(self.Y(c0))), int(round(self.Y(c1)))))
        self._put(self._clip(x, x + w, ya, yb), col, k, fixed)

    def outline(self, a0, a1, c0, c1, k=0.6):
        self.hline(c0, a0, a1, k=k)
        self.hline(c1, a0, a1, k=k)
        self.vline(a0, c0, c1, k=k)
        self.vline(a1, c0, c1, k=k)

    def _grids(self):
        xs = np.arange(self.x0, self.x0 + self.w) + 0.5
        ys = np.arange(self.y0, self.y0 + self.h) + 0.5
        return xs[None, :], ys[:, None]

    def shade(self, fn):
        """Multiplies by fn(a, c), both numpy grids."""
        xs, ys = self._grids()
        A = (xs - self.x0) / self.w
        C = np.interp((ys - self.y0) / self.h, self.ts, self.keys)
        k = np.broadcast_to(fn(A, C), (self.h, self.w))
        self.tex.a[self.y0:self.y0 + self.h, self.x0:self.x0 + self.w] *= k[..., None]

    def stroke(self, a0, c0, a1, c1, k=0.75, w=1.6):
        """A soft dark crease from (a0, c0) to (a1, c1)."""
        xs, ys = self._grids()
        p0 = np.array([self.X(a0), self.Y(c0)])
        p1 = np.array([self.X(a1), self.Y(c1)])
        d = p1 - p0
        L = max(float(d @ d), 1e-6)
        u = np.clip(((xs - p0[0]) * d[0] + (ys - p0[1]) * d[1]) / L, 0.0, 1.0)
        dist = np.hypot(xs - (p0[0] + u * d[0]), ys - (p0[1] + u * d[1]))
        m = np.clip(1.0 - dist / w, 0.0, 1.0)
        self.tex.a[self.y0:self.y0 + self.h, self.x0:self.x0 + self.w] *= (1.0 - (1.0 - k) * m)[..., None]

    def plaid(self, cell, base, dark=0.58):
        xs, ys = self._grids()
        X = np.floor(xs - self.x0).astype(int) % cell
        Y = np.floor(ys - self.y0).astype(int) % cell
        k = np.where(X < cell * 0.45, dark, 1.0) * np.where(Y < cell * 0.45, dark, 1.0)
        img = np.array(base)[None, None, :] * k[..., None]
        thread = (X == int(cell * 0.72)) | (Y == int(cell * 0.72))
        img = np.where(np.broadcast_to(thread, k.shape)[..., None], np.minimum(1.0, img * 1.22 + 0.05), img)
        self.tex.a[self.y0:self.y0 + self.h, self.x0:self.x0 + self.w] = img

    def bitmap(self, a, c, rows, pal, fixed=None):
        """Pixel art, centred on (a, c). rows run top to bottom; '.' is clear."""
        x0 = int(round(self.X(a))) - len(rows[0]) // 2
        y0 = int(round(self.Y(c))) + len(rows) // 2
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in pal:
                    self._put(self._clip(x0 + i, x0 + i + 1, y0 - j, y0 - j + 1), pal[ch], None, fixed)


# ---------------------------------------------------------------- mesh builder

def _swap(name):
    if "Left" in name:
        return name.replace("Left", "Right")
    return name.replace("Right", "Left")


def R(c, ra, rb=None, w=None, **kw):
    """One cross-section of a loft: centre, two radii, bone weights."""
    d = {"c": c, "ra": ra, "rb": ra if rb is None else rb, "w": w or {}}
    d.update(kw)
    return d


class Part:
    def __init__(self, name, mats=None):
        self.name, self.mats = name, mats or []
        self.v, self.w, self.f, self.fm, self.fuv = [], [], [], [], []

    def _add(self, p, w):
        self.v.append(Vector(p))
        self.w.append(dict(w))
        return len(self.v) - 1

    def _face(self, idx, mat, uv=None):
        self.f.append(tuple(idx))
        self.fm.append(mat)
        self.fuv.append(uv or [(0.0, 0.0)] * len(idx))

    def _mirror(self, v0, f0):
        v1, f1 = len(self.v), len(self.f)
        off = v1 - v0
        for i in range(v0, v1):
            p = self.v[i]
            self._add((-p.x, p.y, p.z), {_swap(k): x for k, x in self.w[i].items()})
        for i in range(f0, f1):
            self._face(tuple(reversed([k + off for k in self.f[i]])), self.fm[i], list(reversed(self.fuv[i])))

    def loft(self, rings, n=8, axis=None, ref=(1, 0, 0), mat=0, caps=(True, True), e=1.0,
             phase=0.0, strip=None, mirror=False):
        """Skins a tube through `rings`. Ring points run around the tangent starting
        at `ref`; `e` < 1 squares the section off (superellipse). `strip` is the
        patch of texture wrapped around it; it comes back ready to paint on."""
        v0, f0 = len(self.v), len(self.f)
        cs = [Vector(r["c"]) for r in rings]
        ref = Vector(ref)
        ids, keys, ts, dist = [], [], [], 0.0
        for j, r in enumerate(rings):
            if axis is not None:
                t = Vector(axis).normalized()
            else:
                t = (cs[min(j + 1, len(cs) - 1)] - cs[max(j - 1, 0)]).normalized()
            u = (ref - ref.dot(t) * t).normalized()
            v = t.cross(u)
            if j > 0:
                dist += max((cs[j] - cs[j - 1]).length, abs(r["ra"] - rings[j - 1]["ra"]))
            ee = r.get("e", e)
            row = []
            for i in range(n):
                a = phase + 2 * math.pi * i / n
                ca, sa = math.cos(a), math.sin(a)
                x = math.copysign(abs(ca) ** ee, ca) * r["ra"]
                y = math.copysign(abs(sa) ** ee, sa) * r["rb"]
                p = cs[j] + u * x + v * y
                if "mod" in r:
                    p = r["mod"](p, a)
                w = r["w"](p) if callable(r["w"]) else r["w"]
                row.append(self._add(p, w))
            ids.append(row)
            ts.append(dist)
            keys.append(cs[j].dot(Vector(axis).normalized()) if axis is not None else dist)
        ts = [d / (dist or 1.0) for d in ts]

        def uv(i, j):
            if strip is None:
                return (0.0, 0.0)
            N = strip.tex.n
            return ((strip.x0 + 0.25 + i / n * (strip.w - 0.5)) / N, (strip.y0 + 0.5 + ts[j] * (strip.h - 1)) / N)

        for j in range(len(rings) - 1):
            m = rings[j].get("mat", mat)
            for i in range(n):
                k = (i + 1) % n
                self._face((ids[j][i], ids[j][k], ids[j + 1][k], ids[j + 1][i]), m,
                           [uv(i, j), uv(i + 1, j), uv(i + 1, j + 1), uv(i, j + 1)])
        if caps[0]:
            self._face(tuple(reversed(ids[0])), rings[0].get("mat", mat), [uv(0, 0)] * n)
        if caps[1]:
            last = len(rings) - 1
            self._face(tuple(ids[-1]), rings[-2].get("mat", mat) if last else mat, [uv(0, last)] * n)
        if mirror:
            self._mirror(v0, f0)
        if strip is not None:
            strip.keys, strip.ts = keys, ts
        return strip

    def box(self, c, size, w, mat=0, rot=None, mirror=False, uv=None):
        v0, f0 = len(self.v), len(self.f)
        c, h = Vector(c), Vector(size) / 2
        rot = rot or Matrix.Identity(3)
        ids = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    p = c + rot @ Vector((sx * h.x, sy * h.y, sz * h.z))
                    ids.append(self._add(p, w(p) if callable(w) else w))
        for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            self._face([ids[i] for i in f], mat, [uv] * 4 if uv else None)
        if mirror:
            self._mirror(v0, f0)

    def build(self, arm, coll, keys=None):
        """keys: shape key name -> the same part's vertices built for another body."""
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([tuple(p) for p in self.v], [], self.f)
        for m in self.mats:
            me.materials.append(m)
        uvl = me.uv_layers.new(name="UVMap")
        for poly, m, uvs in zip(me.polygons, self.fm, self.fuv):
            poly.material_index = m
            for li, uv in zip(poly.loop_indices, uvs):
                uvl.data[li].uv = uv
        bm = bmesh.new()
        bm.from_mesh(me)
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > SHARP:
                e.smooth = False
        bm.to_mesh(me)
        bm.free()
        me.update()
        ob = bpy.data.objects.new(self.name, me)
        coll.objects.link(ob)
        if keys:
            ob.shape_key_add(name="Basis", from_mix=False)
            for kname, verts in keys.items():
                assert len(verts) == len(self.v), (self.name, kname, len(verts), len(self.v))
                sk = ob.shape_key_add(name=kname, from_mix=False)
                for i, p in enumerate(verts):
                    sk.data[i].co = p
        if arm is not None:
            groups = {}
            for i, w in enumerate(self.w):
                tot = sum(w.values()) or 1.0
                for bone, x in w.items():
                    if x <= 0.0:
                        continue
                    if bone not in groups:
                        assert P + bone in arm.data.bones, bone
                        groups[bone] = ob.vertex_groups.new(name=P + bone)
                    groups[bone].add([i], x / tot, "REPLACE")
            ob.parent = arm
            ob.matrix_parent_inverse = arm.matrix_world.inverted()
            mod = ob.modifiers.new("Armature", "ARMATURE")
            mod.object = arm
        return ob


# ---------------------------------------------------------------- bodies

# Torso and limb shapes per body type. m_normal is the mesh; the rest are shape keys.
#   w, d: torso width / depth   sh: extra shoulder width   arm, leg: limb thickness
#   chest, belly: forward bulge (m)   waist: pulled in (m)   hips: pushed out (m)
#   neck: neck thickness   hand: hand width
BODIES = {
    "m_normal": dict(sex="m", w=1.00, d=1.00, sh=1.00, arm=1.00, leg=1.00, chest=0.0, belly=0.0, waist=0.0, hips=0.0, neck=1.00, hand=1.00, face=1.00),
    "m_thin": dict(sex="m", w=0.82, d=0.78, sh=0.98, arm=0.76, leg=0.78, chest=0.0, belly=-0.010, waist=0.010, hips=0.0, neck=0.86, hand=0.92, face=0.96),
    "m_heavy": dict(sex="m", w=1.24, d=1.30, sh=1.04, arm=1.32, leg=1.28, chest=0.010, belly=0.080, waist=-0.018, hips=0.010, neck=1.28, hand=1.10, face=1.07),
    "f_normal": dict(sex="f", w=0.92, d=0.92, sh=0.88, arm=0.84, leg=0.97, chest=0.040, belly=0.0, waist=0.026, hips=0.030, neck=0.84, hand=0.86, face=1.00),
    "f_thin": dict(sex="f", w=0.80, d=0.78, sh=0.90, arm=0.72, leg=0.80, chest=0.028, belly=-0.010, waist=0.022, hips=0.016, neck=0.78, hand=0.82, face=0.96),
    "f_heavy": dict(sex="f", w=1.14, d=1.22, sh=0.94, arm=1.18, leg=1.24, chest=0.055, belly=0.050, waist=0.004, hips=0.055, neck=1.04, hand=0.96, face=1.06),
}
BASE_BODY = "m_normal"
BODY_ORDER = [b for b in BODIES if b != BASE_BODY] + [BASE_BODY]   # the base is built last (its paint wins)
BODY = dict(BODIES[BASE_BODY])

NEUTRAL = (0.90, 0.90, 0.88)      # cloth painted light; the game tints it
HAIR_GREY = (0.78, 0.76, 0.74)
BRASS = (0.78, 0.62, 0.30)
STITCH = (0.86, 0.62, 0.30)


def clamp01(x):
    return max(0.0, min(1.0, x))


def smooth(a, b, x):
    """0 at a, 1 at b (either way round), eased."""
    t = clamp01((x - a) / (b - a))
    return t * t * (3.0 - 2.0 * t)


def bump(z, c, s):
    return math.exp(-((z - c) / s) ** 2)


def A(r):
    """An arm radius for this body."""
    return r * BODY["arm"]


def L(r):
    """A leg radius for this body."""
    return r * BODY["leg"]


# ---------------------------------------------------------------- shared shapes

# Torso cross-sections of the bare shirt: (z, centre y, half width, half depth).
TORSO = [(0.90, 0.008, 0.165, 0.122), (0.96, 0.008, 0.168, 0.126), (1.10, -0.004, 0.152, 0.122),
         (1.214, -0.002, 0.158, 0.120), (1.347, -0.004, 0.184, 0.126), (1.43, 0.012, 0.196, 0.110),
         (1.48, 0.026, 0.130, 0.085), (1.51, 0.030, 0.062, 0.064)]
TORSO_E = 0.82
FRONT = 0.75        # `a` of the front centre line on lofts that run up the body


def _table(tab, z):
    if z <= tab[0][0]:
        return tab[0][1:]
    for a, b in zip(tab, tab[1:]):
        if z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3))
    return tab[-1][1:]


def prof(z):
    """(centre y, half width, half depth) of the shirt surface at height z, for BODY."""
    cy, ra, rb = _table(TORSO, z)
    b = BODY
    neck = smooth(1.46, 1.51, z)               # the top rings are the base of the neck
    wk = b["w"] * (1.0 + (b["sh"] - 1.0) * smooth(1.25, 1.43, z))
    wk = wk * (1.0 - neck) + b["neck"] * neck
    ra = ra * wk - b["waist"] * bump(z, 1.17, 0.09) + b["hips"] * bump(z, 0.93, 0.07)
    rb = rb * (b["d"] * (1.0 - neck) + b["neck"] * neck)
    front = b["chest"] * bump(z, 1.33, 0.055) + b["belly"] * bump(z, 1.08, 0.11)
    return cy - front * 0.5, ra, rb + front * 0.5


def surf(z, x, back=False, m=0.0):
    """y of the torso surface (plus margin m) at height z and side offset x."""
    cy, ra, rb = prof(z)
    t = min(abs(x) / (ra + m), 0.999)
    off = (rb + m) * (1.0 - t ** (2.0 / TORSO_E)) ** (TORSO_E / 2.0)
    return cy + off if back else cy - off


SPINE = [(0.98, "Hips"), (1.13, "Spine"), (1.26, "Spine1"), (1.40, "Spine2")]


def torso_w(p):
    z = p.z
    if z <= SPINE[0][0]:
        w = {"Hips": 1.0}
    elif z >= SPINE[-1][0]:
        w = {"Spine2": 1.0}
    else:
        for (za, a), (zb, b) in zip(SPINE, SPINE[1:]):
            if z <= zb:
                t = (z - za) / (zb - za)
                w = {a: 1.0 - t, b: t}
                break
    if z >= 1.38:
        s = max(0.0, min(1.0, (abs(p.x) - 0.07) / 0.11)) * 0.7
        if s > 0.0:
            w = {k: x * (1.0 - s) for k, x in w.items()}
            w["LeftShoulder" if p.x > 0 else "RightShoulder"] = s
    return w


def torso_ring(z, m=0.0, **kw):
    cy, ra, rb = prof(z)
    return R((0, cy, z), ra + m, rb + m, torso_w, **kw)


def hip_ring(m=0.0):
    """The bottom of the seat, where the legs leave the body."""
    cy, ra, rb = prof(0.90)
    return R((0, cy, 0.86), ra * 0.73 + m, rb * 0.82 + m, {"Hips": 1})


# Arm sections, shoulder to wrist: (x, z, half width, half depth, weights) of a plain
# shirt sleeve. Everything on the arm is built from this (skin, sleeves, the jacket).
_FA = {"LeftForeArm": 1}
SLEEVE = [(0.110, 1.405, 0.074, 0.080, {"Spine2": 0.6, "LeftShoulder": 0.4}),
          (0.188, 1.428, 0.070, 0.073, {"LeftShoulder": 0.5, "LeftArm": 0.5}),
          (0.270, 1.436, 0.061, 0.063, {"LeftArm": 1}),
          (0.400, 1.436, 0.055, 0.055, {"LeftArm": 1}),
          (0.462, 1.436, 0.054, 0.054, {"LeftArm": 0.5, "LeftForeArm": 0.5}),
          (0.515, 1.436, 0.053, 0.053, _FA),
          (0.600, 1.436, 0.048, 0.046, _FA),
          (0.660, 1.436, 0.044, 0.041, _FA),
          (0.725, 1.436, 0.038, 0.034, {"LeftForeArm": 0.6, "LeftHand": 0.4})]
ARM_Y = 0.062


def sleeve(end, m=0.0, start=0.0):
    """Rings along the left arm from `start` to `end` (x), `m` outside a plain sleeve."""
    rows = [r for r in SLEEVE if start <= r[0] < end - 1e-4]
    for a, b in zip(SLEEVE, SLEEVE[1:]):
        if a[0] < end <= b[0]:
            t = (end - a[0]) / (b[0] - a[0])
            rows.append((end, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t,
                         b[4] if t > 0.5 else a[4]))
    return [R((x, ARM_Y, z), A(ra) + m, A(rb) + m, w) for x, z, ra, rb, w in rows]


def arm_ring(x, m=0.0):
    return sleeve(x + 1e-6, m, start=x)[-1]


# Leg sections, ankle to hip: (z, centre y, half width, half depth, weights) of a
# loose pair of trousers. Skin, shorts, pants and waders are all built from it.
LEG_X = 0.091
LEG = [(0.170, 0.040, 0.064, 0.068, {"LeftLeg": 1}),
       (0.400, 0.022, 0.072, 0.077, {"LeftLeg": 1}),
       (0.525, 0.004, 0.074, 0.079, {"LeftLeg": 0.5, "LeftUpLeg": 0.5}),
       (0.660, 0.000, 0.082, 0.092, {"LeftUpLeg": 1}),
       (0.840, 0.000, 0.088, 0.106, {"LeftUpLeg": 0.75, "Hips": 0.25}),
       (0.950, 0.004, 0.083, 0.108, {"LeftUpLeg": 0.4, "Hips": 0.6})]


def leg(z0, m=0.0):
    """Rings up the left leg from z0 to the hip, `m` outside loose trousers."""
    rows = []
    for a, b in zip(LEG, LEG[1:]):
        if a[0] <= z0 < b[0]:
            t = (z0 - a[0]) / (b[0] - a[0])
            rows.append((z0,) + tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3)) + (a[4] if t < 0.5 else b[4],))
    rows += [r for r in LEG if r[0] > z0 + 1e-4]
    if z0 <= LEG[0][0]:
        rows = [(z0,) + LEG[0][1:]] + [r for r in LEG[1:]]
    return [R((LEG_X, y, z), L(ra) + m, L(rb) + m, w) for z, y, ra, rb, w in rows]


# Head cross-sections: (z, centre y, half width, half depth). Life-size.
HEAD = [(1.553, -0.040, 0.026, 0.032), (1.575, -0.030, 0.057, 0.068), (1.615, -0.016, 0.073, 0.089),
        (1.665, -0.008, 0.077, 0.099), (1.715, -0.005, 0.080, 0.104), (1.758, -0.004, 0.076, 0.100),
        (1.790, -0.003, 0.058, 0.078), (1.806, -0.003, 0.028, 0.038)]
HEAD_E = 0.92
HEAD_W = {"Head": 1}


def _table_smooth(tab, z):
    """Like _table, but through the rows on a smooth (Catmull-Rom) curve, so lofts built
    from it shade without bands at each row."""
    if z <= tab[0][0]:
        return tab[0][1:]
    if z >= tab[-1][0]:
        return tab[-1][1:]
    i = max(k for k in range(len(tab) - 1) if tab[k][0] <= z)
    p0, p1, p2, p3 = tab[max(i - 1, 0)], tab[i], tab[i + 1], tab[min(i + 2, len(tab) - 1)]
    t = (z - p1[0]) / (p2[0] - p1[0])
    out = []
    for j in (1, 2, 3):
        # tangents scaled to each segment's length (rows are unevenly spaced)
        m1 = (p2[j] - p0[j]) / (p2[0] - p0[0]) * (p2[0] - p1[0]) if p0 is not p1 else p2[j] - p1[j]
        m2 = (p3[j] - p1[j]) / (p3[0] - p1[0]) * (p2[0] - p1[0]) if p3 is not p2 else p2[j] - p1[j]
        t2, t3 = t * t, t * t * t
        out.append((2 * t3 - 3 * t2 + 1) * p1[j] + (t3 - 2 * t2 + t) * m1 + (-2 * t3 + 3 * t2) * p2[j] + (t3 - t2) * m2)
    return tuple(out)


def head_dims(z):
    cy, ra, rb = _table_smooth(HEAD, z)
    if BODY["sex"] == "f":                     # a touch smaller, with a narrower jaw
        jaw = 1.0 - 0.08 * smooth(1.68, 1.585, z)
        ra *= 0.965 * jaw
        rb *= 0.97
    full = (BODY["face"] - 1.0) * smooth(1.70, 1.60, z)   # fuller (or leaner) cheeks and jaw
    return cy - full * 0.02, ra * (1.0 + full), rb * (1.0 + full * 0.4)


def head_ring(z, m=0.0, **kw):
    cy, ra, rb = head_dims(z)
    return R((0, cy, z), ra + m, rb + m, kw.pop("w", HEAD_W), **kw)


def head_front(z):
    cy, ra, rb = head_dims(z)
    return cy - rb


def head_pt(a, z, m=0.0):
    """The point at `a` (0..1 round the head, FRONT is the face) and height z, m out."""
    cy, ra, rb = head_dims(z)
    th = 2 * math.pi * a
    ca, sa = math.cos(th), math.sin(th)
    q = Vector((math.copysign(abs(ca) ** HEAD_E, ca) * (ra + m), cy + math.copysign(abs(sa) ** HEAD_E, sa) * (rb + m), z))
    return face_mod(q)


def side_shade(depth=0.16, width=0.07):
    """Darkens the two flanks (a = 0 / 0.5 / 1) of a loft that runs up the body."""
    def fn(A, C):
        k = sum(np.exp(-((A - s) / width) ** 2) for s in (0.0, 0.5, 1.0))
        return 1.0 - depth * k
    return fn


def patch(p, a0, a1, zs, m, strip, n=16, w=HEAD_W):
    """A sheet over part of the head (a0..a1 round it, heights zs), m(a, z) out from it.
    The strip's u runs a0..a1 and its v runs zs[0]..zs[-1]."""
    ids = []
    for z in zs:
        row = []
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n
            row.append(p._add(head_pt(a, z, m(a, z)), w))
        ids.append(row)
    N = strip.tex.n
    uv = lambda i, j: ((strip.x0 + 0.25 + i / n * (strip.w - 0.5)) / N,
                       (strip.y0 + 0.5 + (zs[j] - zs[0]) / (zs[-1] - zs[0]) * (strip.h - 1)) / N)
    for j in range(len(zs) - 1):
        for i in range(n):
            p._face((ids[j][i], ids[j][i + 1], ids[j + 1][i + 1], ids[j + 1][i]), 0,
                    [uv(i, j), uv(i + 1, j), uv(i + 1, j + 1), uv(i, j + 1)])


def grid(strip):
    """(a, z) numpy grids over a patch strip, for painting masks."""
    xs = (np.arange(strip.w) + 0.5) / strip.w
    ys = (np.arange(strip.h) + 0.5) / strip.h
    return xs[None, :], ys[:, None]


# ---------------------------------------------------------------- skin

# The face. Features sit at life size (eyes 3 cm across, 6.4 cm apart), shaped in
# the mesh (brow, sockets, cheekbones, nose, lips, chin) and painted softly; the
# skin shader reads this texture with smooth filtering.
EYE_Z, EYE_X = 1.690, 0.032
BROW_Z = 1.706
NOSE_Z = 1.635          # the base of the nose
MOUTH_Z = 1.607         # where the lips meet


def gs(x, c, s):
    """A soft bump: 1 at c, falling off over s. Works on floats and numpy arrays."""
    return np.exp(-((x - c) / s) ** 2)


def ss(a, b, x):
    """numpy smoothstep: 0 at a, 1 at b (either way round)."""
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def face_d(x, z):
    """How far the face stands out (m, forward) from the plain head at side offset x, height z."""
    f = BODY["sex"] == "f"
    ax = abs(x)
    d = (0.0035 if f else 0.0055) * gs(z, BROW_Z - 0.001, 0.007) * gs(x, 0.0, 0.050)       # brow ridge
    d -= 0.0055 * gs(ax, EYE_X, 0.016) * gs(z, EYE_Z, 0.010)                                 # eye sockets
    d += 0.0025 * gs(ax, EYE_X, 0.010) * gs(z, EYE_Z - 0.001, 0.006)                         # the eyes in them
    d += 0.0035 * gs(ax, 0.047, 0.016) * gs(z, 1.664, 0.012)                                 # cheekbones
    d += 0.0045 * gs(x, 0.0, 0.021) * gs(z, MOUTH_Z, 0.011)                                  # lips and teeth
    d -= 0.0015 * gs(x, 0.0, 0.016) * gs(z, 1.591, 0.004)                                    # under the lip
    d += (0.0040 if f else 0.0060) * gs(x, 0.0, 0.019) * gs(z, 1.572, 0.011)                 # chin
    return d


def face_mod(p, a=None):
    """Pushes a point on the front of the head out by face_d."""
    cy = head_dims(p.z)[0]
    if p.y < cy:
        k = smooth(cy, cy - 0.04, p.y)
        p = Vector((p.x, p.y - face_d(p.x, p.z) * k, p.z))
    return p


def face_y(z):
    """y of the face's centre line at height z."""
    return head_front(z) - face_d(0.0, z)


def _head_zs():
    zs = [z for z, _, _, _ in HEAD]
    for z in np.arange(1.557, 1.735, 0.004):
        if min(abs(z - h) for h in zs) > 0.0015:
            zs.append(float(z))
    return sorted(zs)


class FacePaint:
    """Paints on the head strip in face measurements: X (m, + is the angler's left), Z (m)."""

    def __init__(self, strip):
        self.s = strip
        xs, ys = strip._grids()
        A = (xs - strip.x0 - 0.25) / (strip.w - 0.5)
        C = np.interp((ys - strip.y0 - 0.5) / (strip.h - 1), strip.ts, strip.keys)
        ra = np.array([head_dims(float(c))[1] for c in C[:, 0]])[:, None]
        th = 2 * np.pi * A
        ca = np.cos(th)
        self.X = np.sign(ca) * np.abs(ca) ** HEAD_E * ra
        self.Z = np.broadcast_to(C, self.X.shape)
        self.front = ss(0.0, -0.4, np.sin(th)) * np.ones_like(self.X)
        self.AX = np.abs(self.X)
        sl = (slice(strip.y0, strip.y0 + strip.h), slice(strip.x0, strip.x0 + strip.w))
        self.rgb = strip.tex.a[sl]
        self.alpha = strip.tex.m[sl]

    def mul(self, k):
        """k: 0..1 darkening (scalar per pixel), only on the face side."""
        self.rgb *= (1.0 - k * self.front)[..., None]

    def blend(self, col, k, fixed=False):
        k = (k * self.front)[..., None]
        self.rgb[:] = self.rgb * (1.0 - k) + np.array(col) * k
        if fixed:
            self.alpha[:] = np.minimum(self.alpha, 1.0 - (1.0 - FIXED) * k[..., 0])


def seg_dist(X, Z, p0, p1):
    d = np.array(p1) - np.array(p0)
    L = float(d @ d)
    u = np.clip(((X - p0[0]) * d[0] + (Z - p0[1]) * d[1]) / L, 0.0, 1.0)
    return np.hypot(X - (p0[0] + u * d[0]), Z - (p0[1] + u * d[1]))


def paint_face_shading(fp, female, plain=False):
    """Light and shade that every face gets, the plain one too."""
    X, Z, AX = fp.X, fp.Z, fp.AX
    fp.mul((0.07 if plain else 0.13) * gs(AX, 0.030, 0.017) * gs(Z, EYE_Z + 0.002, 0.008))   # sockets under the brow
    fp.mul(0.06 * gs(AX, 0.034, 0.014) * gs(Z, EYE_Z - 0.009, 0.004))                     # under the eyes
    fp.mul(0.08 * gs(AX, 0.013, 0.005) * gs(Z, 1.665, 0.018))                             # beside the nose
    fp.mul(0.10 * gs(Z, NOSE_Z - 0.003, 0.003) * gs(X, 0.0, 0.016))                       # the nose's shadow
    fold = seg_dist(AX, Z, (0.019, NOSE_Z + 0.004), (0.028, MOUTH_Z - 0.003))
    if plain:
        return
    fp.mul((0.035 if female else 0.05) * gs(fold, 0.0, 0.0022))                            # smile lines
    fp.mul(0.05 * gs(AX, 0.0045, 0.0018) * ss(MOUTH_Z + 0.004, MOUTH_Z + 0.008, Z) * ss(NOSE_Z, NOSE_Z - 0.004, Z))   # philtrum
    fp.mul(0.10 * gs(Z, 1.591, 0.004) * gs(X, 0.0, 0.014))                                # under the lower lip
    fp.mul(0.06 * gs(AX, 0.050, 0.012) * gs(Z, 1.640, 0.014))                             # under the cheekbones
    blush = (0.93, 0.56, 0.50)
    fp.blend(blush, (0.16 if female else 0.07) * gs(AX, 0.046, 0.015) * gs(Z, 1.660, 0.011))
    fp.blend(blush, 0.06 * gs(X, 0.0, 0.010) * gs(Z, 1.650, 0.010))                       # warm round the nose


def paint_face_features(fp, female, rng):
    X, Z, AX = fp.X, fp.Z, fp.AX
    # --- eyes
    hw = 0.0150
    ex = AX - EYE_X                                     # + toward the ears
    tt = np.clip(ex / hw, -1.0, 1.0)
    base = np.clip(1.0 - tt * tt, 0.0, 1.0)
    ez = Z - EYE_Z - 0.0012 * tt                        # the outer corners sit a little higher
    up = (0.0060 if female else 0.0054) * base ** 0.6 * (1.0 - 0.10 * tt)
    lo = -0.0038 * base ** 0.7 * (1.0 + 0.10 * tt)
    edge = 0.00045
    inside = ss(-edge, edge, up - ez) * ss(-edge, edge, ez - lo) * ss(hw, hw - 0.001, np.abs(ex))
    white = np.array((0.86, 0.82, 0.77))
    shade = (0.70 + 0.30 * base ** 0.5) * (1.0 - 0.38 * ss(0.0035, 0.0, up - ez))
    eye_rgb = white[None, None, :] * shade[..., None]
    r = np.hypot(ex + 0.0004, ez - 0.0003)
    iris_col = np.array((0.36, 0.26, 0.17)) if not female else np.array((0.30, 0.34, 0.26))
    ir = 0.0056
    iris = ss(ir, ir - 0.0006, r)
    ring = 0.55 + 0.45 * ss(ir, ir * 0.6, r)                                         # a darker rim
    eye_rgb = eye_rgb * (1 - iris[..., None]) + (iris_col[None, None, :] * ring[..., None] * shade[..., None]) * iris[..., None]
    pupil = ss(0.0023, 0.0017, r)
    eye_rgb = eye_rgb * (1 - pupil[..., None]) + np.array((0.05, 0.04, 0.04)) * pupil[..., None]
    glint = ss(0.0008, 0.0004, np.hypot(ex + 0.0016, ez - 0.0019))
    eye_rgb = eye_rgb * (1 - 0.55 * glint[..., None]) + 0.92 * 0.55 * glint[..., None]
    k = (inside * fp.front)[..., None]
    fp.rgb[:] = fp.rgb * (1 - k) + eye_rgb * k
    fp.alpha[:] = np.minimum(fp.alpha, 1.0 - (1.0 - FIXED) * k[..., 0])
    # lids: the lash line, the crease above it, the lower lid
    d = ez - up
    lw = 0.0019 if female else 0.0012
    lash = ss(-0.0004, 0.0001, d) * ss(lw, lw * 0.3, d) * ss(hw + (0.003 if female else 0.0005), hw - 0.002, np.abs(ex + (0.0 if not female else -0.001)))
    fp.mul(0.78 * lash)
    fp.mul(0.20 * gs(d, 0.0045, 0.0011) * ss(hw * 1.15, hw * 0.6, np.abs(ex)))
    fp.mul(0.14 * gs(ez - lo, -0.0006, 0.0006) * ss(hw, hw * 0.5, np.abs(ex)))
    fp.mul(0.25 * gs(ex, -hw, 0.0012) * gs(ez, 0.0, 0.0015))                             # inner corners
    # --- brows
    bt = np.clip((AX - 0.010) / 0.042, 0.0, 1.0)
    if female:
        zc = BROW_Z + 0.004 + 0.0055 * np.sin(np.pi * np.clip(bt * 1.05, 0, 1) * 0.85) - 0.003 * bt
        th = 0.0046 * (1.0 - 0.55 * bt)
    else:
        zc = BROW_Z + 0.0015 + 0.0030 * np.sin(np.pi * bt * 0.85) - 0.002 * bt
        th = 0.0064 * (1.0 - 0.45 * bt)
    brow = ss(th * 0.5, th * 0.5 - 0.0009, np.abs(Z - zc)) * ss(0.008, 0.012, AX) * ss(0.054, 0.049, AX)
    hairs = 0.70 + 0.30 * rng.random(brow.shape)
    fp.blend((0.40, 0.29, 0.21), 0.45 * brow)
    fp.mul((0.55 if female else 0.62) * brow * hairs)
    # --- mouth
    mw = 0.0215 if female else 0.0235
    tm = np.clip(AX / mw, 0.0, 1.0)
    zl = MOUTH_Z + 0.0006 * (1.0 - tm * tm) - 0.0007 * tm ** 4
    ut = (0.0058 if female else 0.0046) * np.sqrt(np.clip(1.0 - tm * tm, 0, 1)) - 0.0008 * gs(AX, 0.0, 0.0025) + 0.0004 * gs(AX, 0.006, 0.003)
    lt = (0.0078 if female else 0.0064) * np.clip(1.0 - tm * tm, 0, 1) ** 0.6
    e = 0.0006
    in_w = ss(mw, mw - 0.002, AX)
    upper = ss(-e, e, Z - zl) * ss(e, -e, Z - zl - ut) * in_w
    lower = ss(e, -e, Z - zl) * ss(-e, e, Z - zl + lt) * in_w
    lip = (0.80, 0.47, 0.45) if female else (0.74, 0.50, 0.46)
    fp.blend(lip, (0.62 if female else 0.42) * upper)
    fp.blend(lip, (0.52 if female else 0.34) * lower)
    fp.mul(0.12 * upper)                                                               # the top lip faces down
    fp.mul(-0.05 * lower * gs(Z, zl - lt * 0.45, 0.002) * gs(AX, 0.0, 0.010))           # a little light on the lower lip
    fp.mul(0.55 * gs(Z - zl, 0.0, 0.0007) * ss(mw * 1.05, mw * 0.85, AX))               # where the lips meet
    fp.mul(0.30 * gs(AX, mw, 0.0016) * gs(Z, zl, 0.0016))                              # corners


def build_head(M, female=False, plain=False):
    tag = ("f" if female else "m") + ("plain" if plain else "")
    t = Tex("tex_head_" + tag, 512, SKIN)
    p = Part(("Head_Female" if female else "Head_Male") + ("Plain" if plain else ""))
    nk = BODY["neck"]
    neck = p.loft([R((0, 0.030, 1.46), 0.052 * nk, 0.056 * nk, {"Spine2": 1}), R((0, 0.028, 1.50), 0.050 * nk, 0.055 * nk, {"Neck": 1}),
                   R((0, 0.010, 1.585), 0.048 * nk, 0.053 * nk, {"Neck": 0.5, "Head": 0.5}), R((0, 0.002, 1.62), 0.046, 0.050, HEAD_W)],
                  n=12, axis=Z, strip=t.strip(0, 256, 256, 96))
    head = p.loft([head_ring(z, mod=face_mod) for z in _head_zs()], n=64, axis=Z, e=HEAD_E, strip=t.strip(0, 0, 512, 256))
    # nose: (z, how far it stands off the face, half width), bottom up
    nk_ = 0.88 if BODY["sex"] == "f" else 1.0
    NOSE = [(NOSE_Z - 0.0025, 0.002, 0.0090), (NOSE_Z + 0.0005, 0.011, 0.0145), (NOSE_Z + 0.005, 0.0185, 0.0160),
            (NOSE_Z + 0.0115, 0.0215, 0.0115), (NOSE_Z + 0.021, 0.0180, 0.0080), (NOSE_Z + 0.037, 0.0120, 0.0068),
            (NOSE_Z + 0.055, 0.0065, 0.0062), (BROW_Z - 0.002, 0.0010, 0.0060)]
    rings = []
    for z, pr, hw in NOSE:
        pr *= nk_
        rb = pr * 0.55 + 0.005
        rings.append(R((0, face_y(z) - pr + rb, z), hw * nk_, rb, HEAD_W))
    nose = p.loft(rings, n=12, axis=Z, e=0.9, strip=t.strip(320, 256, 64, 64))
    # ears: flattened shells, side on
    ex = head_dims(1.680)[1]
    ear = p.loft([R((ex - 0.006, 0.010, 1.680), 0.011, 0.021, HEAD_W), R((ex + 0.001, 0.012, 1.681), 0.013, 0.026, HEAD_W),
                  R((ex + 0.006, 0.014, 1.682), 0.012, 0.025, HEAD_W), R((ex + 0.0080, 0.015, 1.683), 0.006, 0.016, HEAD_W)],
                 n=12, axis=(1, 0, 0), ref=(0, 1, 0), strip=t.strip(256, 256, 64, 64), mirror=True)

    # --- paint: skin takes the skin tone; the whites and irises keep their own colours
    neck.fill(k=0.86)
    neck.shade(lambda A, C: 0.9 + 0.1 * np.clip((1.60 - C) / 0.12, 0, 1))
    ear.fill(mul(SKIN, 0.95))
    ear.shade(lambda A, C: 1.0 - 0.25 * np.exp(-((C - ear.keys[2]) / 0.004) ** 2) * (0.5 + 0.5 * np.cos(2 * np.pi * A)))
    nose.shade(lambda A, C: 1.0 - 0.10 * np.exp(-((A - 0.5) / 0.08) ** 2) - 0.10 * np.exp(-(A / 0.08) ** 2) - 0.10 * np.exp(-((A - 1) / 0.08) ** 2))
    nose.shade(lambda A, C: 1.0 - 0.65 * np.exp(-((C - (NOSE_Z - 0.001)) / 0.0018) ** 2)
               * (np.exp(-((A - 0.69) / 0.035) ** 2) + np.exp(-((A - 0.81) / 0.035) ** 2)))     # nostrils
    head.shade(lambda A, C: 1.0 - 0.12 * np.clip((1.60 - C) / 0.04, 0, 1))                 # under the jaw
    head.shade(lambda A, C: 1.0 - 0.07 * np.exp(-((A - 0.5) / 0.05) ** 2) - 0.07 * np.exp(-(A / 0.05) ** 2)
               - 0.07 * np.exp(-((A - 1) / 0.05) ** 2))
    fp = FacePaint(head)
    paint_face_shading(fp, female, plain)
    if not plain:
        paint_face_features(fp, female, np.random.default_rng(5))
    t.a *= 1.0 + (np.random.default_rng(2).random((t.n, t.n, 1)) - 0.5) * 0.025       # a little skin texture
    p.mats = [material("angler_head_%s_lin" % tag, image=t.image())]
    return p


def build_hands(M):
    t = Tex("tex_hands", 128, SKIN)
    p = Part("Body_Hands")
    z = 1.436
    fa, hd = {"LeftForeArm": 1}, {"LeftHand": 1}
    h = BODY["hand"]
    arm = p.loft([R((0.49, 0.062, z), A(0.045), A(0.043), fa),
                  R((0.64, 0.062, z), A(0.038), A(0.034), fa),
                  R((0.71, 0.062, z), A(0.031), A(0.025), fa),
                  R((0.738, 0.063, z), 0.030 * h, 0.021 * h, {"LeftForeArm": 0.5, "LeftHand": 0.5}),
                  R((0.770, 0.065, z), 0.039 * h, 0.018 * h, hd, e=0.7),
                  R((0.825, 0.068, z - 0.001), 0.043 * h, 0.016 * h, hd, e=0.7),
                  R((0.858, 0.069, z - 0.002), 0.042 * h, 0.014 * h, {"LeftHand": 0.5, "LeftHandMiddle1": 0.5}, e=0.7),
                  R((0.888, 0.070, z - 0.003), 0.040 * h, 0.012 * h, {"LeftHandMiddle1": 0.5, "LeftHandMiddle2": 0.5}, e=0.7),
                  R((0.912, 0.070, z - 0.004), 0.036 * h, 0.011 * h, {"LeftHandMiddle2": 0.5, "LeftHandMiddle3": 0.5}, e=0.7),
                  R((0.928, 0.070, z - 0.005), 0.027 * h, 0.008 * h, {"LeftHandMiddle3": 1}, e=0.7)],
                 n=10, axis=(1, 0, 0), ref=(0, -1, 0), strip=t.strip(0, 0, 80, 128), mirror=True)
    arm.shade(lambda A, C: 1.0 - 0.10 * np.exp(-((A - 0.25) / 0.12) ** 2))
    arm.fill(None, 0, 1, 0.858, 0.862, k=0.85)                           # knuckles
    p.mats = [material("angler_hands", image=t.image())]
    return p


def build_skin_torso(M):
    t = Tex("tex_skin_torso", 64, SKIN)
    p = Part("Body_Torso")
    body = p.loft([torso_ring(z, -0.010) for z, _, _, _ in TORSO], n=12, axis=Z, e=TORSO_E, caps=(True, True),
                  strip=t.strip(0, 0, 64, 64))
    body.shade(side_shade(0.12))
    body.shade(lambda A, C: 1.0 - 0.06 * np.clip((1.40 - C) / 0.3, 0, 1))
    p.mats = [material("angler_skin_torso", image=t.image())]
    return p


def build_skin_arms(M):
    t = Tex("tex_skin_arms", 64, SKIN)
    p = Part("Body_Arms")
    arm = p.loft(sleeve(0.50, -0.013), n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(True, False),
                 strip=t.strip(0, 0, 64, 64), mirror=True)
    arm.shade(lambda A, C: 1.0 - 0.12 * np.exp(-((A - 0.25) / 0.12) ** 2))
    p.mats = [material("angler_skin_arms", image=t.image())]
    return p


def build_skin_legs(M):
    t = Tex("tex_skin_legs", 64, SKIN)
    p = Part("Body_Legs")
    lg = p.loft(leg(0.25, -0.022), n=10, axis=Z, e=0.92, caps=(False, True), strip=t.strip(0, 0, 64, 64), mirror=True)
    lg.shade(lambda A, C: 1.0 - 0.14 * np.exp(-((A - 0.5) / 0.1) ** 2))
    lg.fill(None, FRONT - 0.08, FRONT + 0.08, 0.50, 0.54, k=0.93)       # knee
    p.mats = [material("angler_skin_legs", image=t.image())]
    return p


# ---------------------------------------------------------------- hair

def hair_w(p):
    """Hair on the head moves with it; hair that hangs to the shoulders follows the back."""
    z = p.z
    if z >= 1.60:
        return {"Head": 1.0}
    if z >= 1.52:
        t = (1.60 - z) / 0.08
        return {"Head": 1.0 - t, "Neck": t}
    t = clamp01((1.52 - z) / 0.08)
    return {"Neck": 1.0 - t, "Spine2": t}


def strands(t, seed=7, lo=0.84, hi=1.14):
    rng = np.random.default_rng(seed)
    for x in range(t.n):
        t.a[:, x] *= lo + (hi - lo) * rng.random()


def _hairline(front, side, back):
    """A hairline that sits at `front` over the face, `side` at the ears and `back` at the nape."""
    def z_at(a):
        sa = math.sin(2 * math.pi * a)          # -1 at the face, +1 at the back
        if sa <= 0:
            return front + (side - front) * smooth(-1.0, 0.0, sa)
        return side + (back - side) * smooth(0.0, 1.0, sa)
    return z_at


def scalp(p, strip, m=0.007, line=(1.752, 1.70, 1.634), top=0.004):
    """The cap of hair every style starts from (the short cut, by default)."""
    z_at = _hairline(*line)

    def hl(q, a):
        return Vector((q.x, q.y, z_at(a / (2 * math.pi))))

    return p.loft([head_ring(1.70, m - 0.010, mod=hl), head_ring(1.70, m, mod=hl),
                   head_ring(1.762, m), head_ring(1.793, m), head_ring(1.806, m + top)],
                  n=12, axis=Z, e=HEAD_E, caps=(False, True), strip=strip)


def build_hair_short(M):
    t = Tex("tex_hair_short", 64, HAIR_GREY)
    p = Part("Hair_Short")
    scalp(p, t.strip(0, 0, 64, 64))
    strands(t)
    p.mats = [material("angler_hair_short", image=t.image())]
    return p


def build_hair_medium(M):
    """Over the ears and collar: it hugs the crown, then falls from the widest part of
    the head in locks that end in points, with a fringe swept to one side."""
    t = Tex("tex_hair_medium", 128, HAIR_GREY)
    p = Part("Hair_Medium")
    z_at = _hairline(1.752, 1.640, 1.598)
    WIDE = 1.720                                           # below this the hair hangs, not hugs
    LOCKS = 7.0                                            # locks round the head

    def line(ang):
        a = ang / (2 * math.pi)
        sa = math.sin(ang)
        z = z_at(a)
        z += 0.016 * abs(math.sin(ang * LOCKS + 0.4)) * smooth(-0.75, -0.2, sa)   # pointed ends
        z += 0.010 * smooth(-0.97, -0.6, sa) * smooth(-0.02, 0.06, math.cos(ang))  # the fringe sweeps up on one side
        return z

    def at(f, m0, flare):
        def mod(q, ang):
            a = ang / (2 * math.pi)
            z0 = line(ang)
            z = z0 + (1.806 - z0) * f
            hang = smooth(-0.7, 0.2, math.sin(ang))
            m = m0 + flare * (1.0 - f) ** 2 * hang
            m += 0.0030 * math.cos(ang * LOCKS * 2 + 0.8) * (1.0 - f) ** 2 * hang        # each lock rounds out
            m += 0.007 * bump(z, 1.683, 0.030) * bump(abs(math.cos(ang)), 1.0, 0.45)      # over the ears
            pt = head_pt(a, max(z, WIDE), m)
            return Vector((pt.x, pt.y + 0.004 * smooth(WIDE, 1.60, z), z))
        return mod

    zs = [1.70, 1.701, 1.705, 1.71, 1.73, 1.75, 1.77, 1.79, 1.806]   # only order the rings; at() places them
    fs = [0.0, 0.0, 0.04, 0.12, 0.28, 0.46, 0.65, 0.85, 1.0]
    margin = [(0.003, 0.0), (0.006, 0.006), (0.008, 0.010)] + [(0.008, 0.010)] * 5 + [(0.010, 0.0)]
    rings = [R((0, 0, z), 0.08, 0.10, hair_w, mod=at(f, *margin[i])) for i, (z, f) in enumerate(zip(zs, fs))]
    p.loft(rings, n=56, axis=Z, caps=(False, True), strip=t.strip(0, 0, 128, 128))
    strands(t, 8, 0.78, 1.16)
    # clumps: darker between the locks, lighter down their middles
    xs = np.arange(128) / 128.0
    t.a *= (0.92 + 0.10 * np.cos(xs * 2 * np.pi * LOCKS * 2 + 0.8))[None, :, None]
    t.a[0:6, :] *= 0.85                                          # the ends
    p.mats = [material("angler_hair_medium", image=t.image())]
    return p


def build_hair_long(M):
    t = Tex("tex_hair_long", 128, HAIR_GREY)
    p = Part("Hair_Long")
    z_at = _hairline(1.745, 1.545, 1.40)

    def hl(q, a):
        z = z_at(a / (2 * math.pi))
        z += 0.012 * math.sin(a * 11.0) * smooth(1.70, 1.60, z)   # uneven ends
        drop = smooth(1.66, 1.40, z)
        sa = math.sin(a)
        # falls out over the shoulders and down the back, clear of the neck
        k = 1.0 + 0.30 * drop
        return Vector((q.x * k, q.y + max(0.0, sa) * 0.050 * drop + 0.010 * drop, z))

    m = 0.010
    p.loft([head_ring(1.70, m - 0.010, mod=hl, w=hair_w), head_ring(1.70, m + 0.004, mod=hl, w=hair_w),
            head_ring(1.735, m - 0.002), head_ring(1.765, m - 0.003), head_ring(1.793, m - 0.004), head_ring(1.806, m - 0.002)],
           n=16, axis=Z, e=HEAD_E, caps=(False, True), strip=t.strip(0, 0, 128, 128))
    strands(t, 9)
    t.a[0:4, :] *= 0.82
    p.mats = [material("angler_hair_long", image=t.image())]
    return p


def _hair_tie(t, strip, c):
    strip.hline(c, 0, 1, k=0.45, w=2)


def build_hair_ponytail(M):
    t = Tex("tex_hair_ponytail", 64, HAIR_GREY)
    p = Part("Hair_Ponytail")
    scalp(p, t.strip(0, 0, 64, 40), m=0.007, line=(1.752, 1.69, 1.63))
    cy = head_dims(1.72)[0]
    rb = head_dims(1.72)[2]
    y0 = cy + rb
    tail = p.loft([R((0, y0 - 0.006, 1.726), 0.020, 0.018, hair_w),
                   R((0, y0 + 0.012, 1.716), 0.024, 0.022, hair_w),
                   R((0, y0 + 0.030, 1.680), 0.030, 0.026, hair_w),
                   R((0, y0 + 0.040, 1.620), 0.028, 0.024, hair_w),
                   R((0, y0 + 0.044, 1.565), 0.020, 0.017, hair_w),
                   R((0, y0 + 0.042, 1.528), 0.008, 0.007, hair_w)],
                  n=8, strip=t.strip(0, 40, 64, 24))
    strands(t, 10)
    _hair_tie(t, tail, tail.keys[1])
    p.mats = [material("angler_hair_ponytail", image=t.image())]
    return p


def build_hair_bun(M):
    t = Tex("tex_hair_bun", 64, HAIR_GREY)
    p = Part("Hair_Bun")
    scalp(p, t.strip(0, 0, 64, 40), m=0.007, line=(1.752, 1.69, 1.62))
    cy, ra, rb = head_dims(1.68)
    c = Vector((0, cy + rb + 0.018, 1.672))
    r = 0.034
    rings = []
    for i in range(7):
        u = -1.0 + 2.0 * i / 6
        s = math.sqrt(max(0.0, 1.0 - u * u)) * r
        rings.append(R(c + Vector((0, u * r * 0.85, 0)), max(s, 0.004), max(s * 0.9, 0.004), HEAD_W))
    p.loft(rings, n=10, axis=(0, 1, 0), ref=(1, 0, 0), strip=t.strip(0, 40, 64, 24))
    strands(t, 11)
    p.mats = [material("angler_hair_bun", image=t.image())]
    return p


# ---------------------------------------------------------------- facial hair

# Every beard is the same sheet over the lower face (a 0.5..1.0, the front half; z from
# under the chin to the temples); the texture's alpha cuts its shape out.
BEARD_A = (0.5, 1.0)
BEARD_Z = [1.553, 1.562, 1.575, 1.590, 1.605, 1.615, 1.625, 1.635, 1.645, 1.660, 1.680, 1.700, 1.712]


def _beard_mask(strip, shape):
    """Coverage (0..1) of a beard shape over a beard strip: u = a (0.5..1), v = z."""
    U, V = grid(strip)
    a = BEARD_A[0] + U * (BEARD_A[1] - BEARD_A[0])
    z = BEARD_Z[0] + V * (BEARD_Z[-1] - BEARD_Z[0])
    d = np.abs(a - FRONT)                                   # 0 at the middle of the face, 0.25 at the ears
    jaw = (z < 1.640 - 0.05 * np.clip((d - 0.12) / 0.12, 0, 1) + 0.03 * np.clip((d - 0.17) / 0.06, 0, 1))
    burns = (d > 0.165) & (d < 0.215) & (z < 1.700)
    mouth = (d < 0.046) & (z > 1.598) & (z < 1.617)
    lip = (d < 0.054) & (z >= 1.615) & (z < 1.636)
    stache = (d < 0.058) & (z >= 1.614) & (z < 1.636) | ((d >= 0.044) & (d < 0.062) & (z > 1.594) & (z < 1.626))
    chin = (d < 0.050) & (z < 1.597)
    goatee = stache | chin | ((d < 0.048) & (z < 1.616) & ~mouth)
    m = {"full": (jaw | burns) & ~mouth,
         "stubble": (jaw | burns | lip) & ~mouth,
         "moustache": stache & ~mouth,
         "goatee": goatee & ~mouth}[shape]
    return m.astype(np.float64)


def blur(a, r):
    """Box blur of a 2D array, r pixels each way (edges clamp)."""
    for ax in (0, 1):
        pad = [(0, 0), (0, 0)]
        pad[ax] = (r, r)
        q = np.pad(a, pad, mode="edge")
        c = np.cumsum(q, axis=ax)
        c = np.insert(c, 0, 0.0, axis=ax)
        hi = np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax)
        lo = np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)
        a = (hi - lo) / (2 * r + 1)
    return a


def _beard(M, name, shape, depth, seed=3, soft=False):
    """soft: stubble, a fine see-through shadow of hair (material "_soft", blended)
    rather than a cut-out sheet."""
    t = Tex("tex_beard_" + shape, 256 if soft else 128, HAIR_GREY)
    p = Part("Beard_" + name)
    strip = t.strip(0, 0, t.n, t.n)
    patch(p, BEARD_A[0], BEARD_A[1], BEARD_Z, depth, strip, n=24)
    cover = _beard_mask(strip, shape)
    rng = np.random.default_rng(seed)
    if soft:
        cover = blur(blur(cover, 3), 2)                      # fades out at the edges
        grain = rng.random(cover.shape)
        t.m[:] = np.clip(cover * (0.10 + 0.45 * grain ** 2.5), 0.0, 1.0)
        t.a *= 0.50 + 0.20 * rng.random((t.n, t.n, 1))
    else:                                                  # ragged edges
        edge = cover - np.minimum.reduce([np.roll(cover, s, ax) for s in (-1, 1) for ax in (0, 1)])
        cover -= edge * (rng.random(cover.shape) < 0.45)
        t.m[:] = cover
        strands(t, seed, 0.80, 1.12)
    p.mats = [material("angler_beard_%s_%s" % (shape, "soft" if soft else "cut"), image=t.image())]
    return p


def build_beard_full(M):
    return _beard(M, "Full", "full", lambda a, z: 0.004 + 0.012 * smooth(1.655, 1.575, z) * (1.0 - 0.6 * clamp01((abs(a - FRONT) - 0.15) / 0.08)))


def build_beard_stubble(M):
    return _beard(M, "Stubble", "stubble", lambda a, z: 0.0010, soft=True)


def build_beard_moustache(M):
    return _beard(M, "Moustache", "moustache", lambda a, z: 0.003 + 0.002 * bump(z, 1.63, 0.01))


def build_beard_goatee(M):
    return _beard(M, "Goatee", "goatee", lambda a, z: 0.003 + 0.006 * smooth(1.60, 1.56, z))


# ---------------------------------------------------------------- hats

FISH = ["......GGGG......",
        "...GGGGGGGGG...G",
        ".GGGGGGGGGGGG.GG",
        "GGWGGGGGGGGGGGGG",
        "GGGGGGGLGGGGGGGG",
        ".GGGGLLLLLGGG.GG",
        "...GLLLLLGGG...G",
        "......GGG......."]


def build_cap(M, back=False):
    t = Tex("tex_cap", 128, NEUTRAL)
    p = Part("Hat_CapBack" if back else "Hat_Cap")
    m = 0.013
    crown = p.loft([head_ring(1.742, m - 0.012), head_ring(1.742, m), head_ring(1.772, m),
                    head_ring(1.800, m + 0.004), R((0, -0.003, 1.826), 0.040, 0.052, HEAD_W)],
                   n=12, axis=Z, e=HEAD_E, caps=(False, True), strip=t.strip(0, 0, 128, 64))
    p.box((0, -0.003, 1.829), (0.020, 0.020, 0.008), HEAD_W, uv=t.strip(96, 96, 8, 8).uv(0.5, 0.5))
    y0 = head_front(1.745) - m + 0.022
    brim = p.loft([R((0, y0, 1.748), 0.088, 0.006, HEAD_W),
                   R((0, y0 - 0.050, 1.744), 0.082, 0.005, HEAD_W),
                   R((0, y0 - 0.078, 1.741), 0.060, 0.005, HEAD_W),
                   R((0, y0 - 0.090, 1.740), 0.032, 0.004, HEAD_W)],
                  n=8, axis=(0, -1, 0), ref=(1, 0, 0), e=0.75, strip=t.strip(0, 64, 128, 32))
    if back:                             # turned round on the head
        cy = head_dims(1.75)[0]
        p.v = [Vector((-v.x, 2 * cy - v.y, v.z)) for v in p.v]
    # --- paint
    t.strip(96, 96, 8, 8).fill(mul(NEUTRAL, 0.8))
    for i in range(6):
        crown.vline(i / 6.0 + 1 / 12.0, 1.742, 1.826, k=0.82)
    crown.fill(CREAM, FRONT - 0.165, FRONT + 0.165, 1.742, 1.808, fixed=True)          # the white front panel
    crown.vline(FRONT, 1.742, 1.808, k=0.93)
    crown.hline(1.742, 0, 1, k=0.72, w=3)
    crown.bitmap(FRONT, 1.776, FISH, {"G": (0.20, 0.36, 0.24), "L": (0.62, 0.70, 0.52), "W": (0.95, 0.95, 0.9)}, fixed=True)
    crown.fill(None, 0.20, 0.30, 1.742, 1.758, k=0.35)                                   # the snapback opening
    crown.fill((0.12, 0.12, 0.12), 0.215, 0.285, 1.744, 1.750, fixed=True)
    brim.fill(mul(NEUTRAL, 0.86))
    brim.fill(mul(NEUTRAL, 0.55), 0.5, 1.0)              # underside
    for key in (0.03, 0.06):
        brim.hline(brim.keys[0] + key, 0.0, 0.5, k=1.12)
    t.noise(0.05, 3)
    p.mats = [material("angler_cap", image=t.image())]
    return p


def build_cap_back(M):
    return build_cap(M, back=True)


def build_bucket(M):
    t = Tex("tex_bucket", 128, NEUTRAL)
    p = Part("Hat_Bucket")
    m = 0.016
    crown = p.loft([head_ring(1.728, m - 0.012), head_ring(1.728, m), head_ring(1.770, m + 0.002),
                    head_ring(1.805, m - 0.002), R((0, -0.004, 1.834), 0.052, 0.064, HEAD_W)],
                   n=14, axis=Z, e=HEAD_E, caps=(False, True), strip=t.strip(0, 0, 128, 72))
    cy, ra, rb = head_dims(1.73)
    rim = [(1.733, m), (1.712, m + 0.060), (1.704, m + 0.062), (1.724, m - 0.004)]
    brim = p.loft([R((0, cy, z), ra + mm, rb + mm, HEAD_W) for z, mm in rim], n=14, axis=Z, e=HEAD_E,
                  caps=(False, False), strip=t.strip(0, 72, 128, 40))
    # --- paint
    crown.shade(side_shade(0.08))
    crown.fill(None, 0, 1, 1.728, 1.748, k=0.72)                                          # the band
    crown.hline(1.748, 0, 1, k=0.6)
    for a in (0.0, 0.5, 0.25):
        crown.vline(a, 1.75, 1.834, k=0.8)
    for s in (0.0, 0.5):                                                                  # vents
        crown.px(s if s else 0.999, 1.785, -2, -2, 4, 4, (0.55, 0.55, 0.52), fixed=True)
        crown.px(s if s else 0.999, 1.785, -1, -1, 2, 2, (0.22, 0.22, 0.2), fixed=True)
    for y in range(74, 112, 5):                                                           # brim stitching
        t.a[y:y + 1, :] *= 0.84
    t.a[92:112, :] *= 0.8                                                                 # under the brim
    t.noise(0.05, 4)
    p.mats = [material("angler_bucket", image=t.image())]
    return p


def build_beanie(M):
    t = Tex("tex_beanie", 128, NEUTRAL)
    p = Part("Hat_Beanie")
    cy, ra, rb = head_dims(1.79)
    knit = p.loft([head_ring(1.700, 0.006), head_ring(1.700, 0.026), head_ring(1.748, 0.026), head_ring(1.750, 0.017),
                   head_ring(1.790, 0.017), head_ring(1.816, 0.012), R((0, cy, 1.840), 0.040, 0.050, HEAD_W)],
                  n=14, axis=Z, e=HEAD_E, caps=(False, True), strip=t.strip(0, 0, 128, 128))
    # --- paint: ribs, a folded cuff, a small label
    for x in range(0, 128, 3):
        t.a[:, x:x + 1] *= 0.80
    knit.fill(None, 0, 1, 1.700, 1.749, k=1.06)
    knit.hline(1.749, 0, 1, k=0.6, w=2)
    knit.px(FRONT, 1.725, -5, -3, 10, 7, (0.30, 0.30, 0.30), fixed=True)
    knit.px(FRONT, 1.725, -3, -1, 6, 3, (0.85, 0.82, 0.75), fixed=True)
    t.noise(0.06, 5)
    p.mats = [material("angler_beanie", image=t.image())]
    return p


# ---------------------------------------------------------------- tops

def _shirt_body(p, t, m=0.0, top=True):
    zs = (0.96, 1.10, 1.214, 1.347, 1.43, 1.48, 1.51)
    return p.loft([torso_ring(z, m) for z in zs], n=12, axis=Z, e=TORSO_E, caps=(False, top), strip=t.strip(0, 0, 256, 128))


def _crew(p, t, strip):
    nk = BODY["neck"]
    w = {"Spine2": 0.7, "Neck": 0.3}
    return p.loft([R((0, 0.030, 1.492), 0.060 * nk, 0.066 * nk, w), R((0, 0.030, 1.492), 0.066 * nk, 0.072 * nk, w),
                   R((0, 0.029, 1.516), 0.059 * nk, 0.064 * nk, w), R((0, 0.029, 1.516), 0.054 * nk, 0.059 * nk, w)],
                  n=10, axis=Z, caps=(False, False), strip=strip)


def _cuff(p, x, r_in, r_out, width, strip):
    """A hem at the end of a sleeve, x on the left arm."""
    r0, r1 = arm_ring(x), arm_ring(x - width)
    rings = [R(r1["c"], r1["ra"] + r_in, r1["rb"] + r_in, r1["w"]), R(r1["c"], r1["ra"] + r_out, r1["rb"] + r_out, r1["w"]),
             R(r0["c"], r0["ra"] + r_out, r0["rb"] + r_out, r0["w"]), R(r0["c"], r0["ra"] + r_in - 0.010, r0["rb"] + r_in - 0.010, r0["w"])]
    return p.loft(rings, n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False), strip=strip, mirror=True)


def build_tank(M):
    t = Tex("tex_tank", 128, NEUTRAL)
    p = Part("Top_Tank")
    body = p.loft([torso_ring(z, 0.001) for z in (0.96, 1.10, 1.214, 1.30, 1.355)], n=12, axis=Z, e=TORSO_E,
                  caps=(False, False), strip=t.strip(0, 0, 128, 96))
    hem = p.loft([torso_ring(1.355, 0.001), torso_ring(1.355, -0.008)], n=12, axis=Z, e=TORSO_E, caps=(False, False),
                 strip=t.strip(0, 96, 128, 4))
    # straps lie on the skin (Body_Torso is the torso at -0.010) up over the shoulders
    sx, sm = 0.088 * BODY["w"], -0.0075
    ztop = 1.43
    while ztop < 1.51 and prof(ztop + 0.001)[1] + sm > sx + 0.004:
        ztop += 0.001
    zs = [1.33, 1.38, 1.42] + [ztop - 0.03 + 0.03 * k / 5 for k in range(6)]
    zs = sorted(set(round(z, 4) for z in zs if z <= ztop))
    path = [(sx, surf(z, sx, m=sm), z) for z in zs]
    cy = prof(ztop)[0]
    path += [(sx, cy, ztop + 0.006)]
    path += [(sx, surf(z, sx, back=True, m=sm), z) for z in reversed(zs)]
    strap = p.loft([R(c, 0.015, 0.0025, torso_w) for c in path], n=6, ref=(1, 0, 0), phase=math.pi / 6,
                   strip=t.strip(0, 100, 64, 28), mirror=True)
    for x in range(0, 128, 2):                                         # rib knit
        t.a[:, x:x + 1] *= 0.93
    body.shade(side_shade(0.16))
    body.hline(0.97, 0, 1, k=0.75, w=2)
    hem.fill(None, k=0.8)
    strap.fill(None, k=0.96)
    t.noise(0.04, 6)
    p.mats = [material("angler_tank", image=t.image())]
    return p


def build_tee(M, long=False):
    t = Tex("tex_longsleeve" if long else "tex_tee", 256, NEUTRAL)
    p = Part("Top_LongSleeve" if long else "Top_Tee")
    body = _shirt_body(p, t)
    collar = _crew(p, t, t.strip(0, 128, 128, 16))
    end = 0.715 if long else 0.31
    sl = p.loft(sleeve(end, 0.004), n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False),
                strip=t.strip(0, 144, 96, 112), mirror=True)
    cuff = _cuff(p, end, 0.004, 0.009 if long else 0.007, 0.030 if long else 0.014, t.strip(96, 144, 96, 16))
    # --- paint
    body.shade(side_shade(0.18))
    body.hline(0.975, 0, 1, k=0.78, w=2)                               # hem
    body.hline(1.44, 0.06, 0.44, k=0.85)
    for s in (-1, 1):
        body.stroke(FRONT + s * 0.15, 1.41, FRONT + s * 0.12, 1.30, k=0.8, w=2.0)
        body.stroke(FRONT + s * 0.09, 1.02, FRONT + s * 0.03, 1.08, k=0.86, w=2.0)
    sl.shade(lambda A, C: 1.0 - 0.18 * np.exp(-((A - 0.25) / 0.12) ** 2))
    sl.hline(0.19, 0, 1, k=0.75)
    if long:
        for a0, c0, a1, c1 in ((0.05, 0.47, 0.2, 0.45), (0.6, 0.46, 0.8, 0.48), (0.1, 0.60, 0.3, 0.62), (0.55, 0.64, 0.75, 0.62)):
            sl.stroke(a0, c0, a1, c1, k=0.8, w=1.8)
        for x in range(96, 192, 2):                                    # ribbed cuff
            t.a[144:160, x:x + 1] *= 0.88
    cuff.fill(None, k=0.86)
    collar.fill(None, k=0.84)
    for x in range(0, 128, 2):
        t.a[128:144, x:x + 1] *= 0.9
    t.noise(0.04, 7)
    p.mats = [material("angler_longsleeve" if long else "angler_tee", image=t.image())]
    return p


def build_longsleeve(M):
    return build_tee(M, long=True)


def build_flannel(M):
    t = Tex("tex_flannel", 256, NEUTRAL)
    p = Part("Top_Flannel")
    body = _shirt_body(p, t)
    nk = {"Spine2": 0.7, "Neck": 0.3}
    k = BODY["neck"]
    collar = p.loft([R((0, 0.030, 1.497), 0.088 * k, 0.092 * k, nk), R((0, 0.030, 1.497), 0.097 * k, 0.101 * k, nk),
                     R((0, 0.029, 1.540), 0.069 * k, 0.074 * k, nk), R((0, 0.029, 1.540), 0.061 * k, 0.066 * k, nk),
                     R((0, 0.030, 1.500), 0.057 * k, 0.061 * k, nk)],
                    n=10, axis=Z, caps=(False, False), strip=t.strip(0, 128, 128, 16))
    sl = p.loft(sleeve(0.515), n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False),
                strip=t.strip(0, 144, 96, 112), mirror=True)
    r0, r1 = arm_ring(0.508), arm_ring(0.556)
    cuff = p.loft([R(r0["c"], r0["ra"] - 0.003, r0["rb"] - 0.003, _FA), R(r0["c"], r0["ra"] + 0.008, r0["rb"] + 0.008, _FA),
                   R(r1["c"], r1["ra"] + 0.012, r1["rb"] + 0.012, _FA), R(r1["c"], r1["ra"] - 0.012, r1["rb"] - 0.012, _FA)],
                  n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False), strip=t.strip(96, 144, 96, 16), mirror=True)
    # --- paint
    body.plaid(16, NEUTRAL)
    body.shade(side_shade(0.20))
    body.fill(None, FRONT - 0.016, FRONT + 0.016, k=0.84)                 # button placket
    body.vline(FRONT - 0.016, k=0.6)
    body.vline(FRONT + 0.016, k=0.6)
    for bz in (1.00, 1.09, 1.18, 1.27, 1.36, 1.44):
        body.px(FRONT, bz, -1, -1, 3, 3, CREAM, fixed=True)
        body.px(FRONT, bz, -1, -2, 3, 1, None, k=0.6)
    for s in (-1, 1):                                                     # chest pockets with flaps
        a = FRONT + s * 0.088
        body.fill(None, a - 0.036, a + 0.036, 1.335, 1.415, k=0.9)
        body.outline(a - 0.036, a + 0.036, 1.335, 1.415, k=0.5)
        body.hline(1.395, a - 0.036, a + 0.036, k=0.5)
        body.px(a, 1.395, -1, -3, 2, 2, CREAM, fixed=True)
        body.stroke(FRONT + s * 0.15, 1.41, FRONT + s * 0.12, 1.30, k=0.74, w=2.0)   # pull from the armpit
        body.stroke(0.25 + s * 0.16, 1.40, 0.25 + s * 0.13, 1.28, k=0.78, w=2.0)
    body.hline(1.44, 0.06, 0.44, k=0.55)                                  # back yoke
    body.vline(0.25, 1.20, 1.44, k=0.7)                                   # box pleat
    sl.plaid(16, NEUTRAL)
    sl.shade(lambda A, C: 1.0 - 0.22 * np.exp(-((A - 0.25) / 0.12) ** 2))
    sl.hline(0.19, 0, 1, k=0.6)                                           # shoulder seam
    for a0, c0, a1, c1 in ((0.02, 0.43, 0.16, 0.47), (0.86, 0.44, 0.99, 0.47), (0.55, 0.42, 0.72, 0.46),
                           (0.34, 0.45, 0.48, 0.42), (0.05, 0.30, 0.2, 0.33), (0.6, 0.24, 0.8, 0.27)):
        sl.stroke(a0, c0, a1, c1, k=0.7, w=1.8)
    sl.fill(None, 0, 1, 0.49, 0.515, k=0.8)
    cuff.plaid(16, mul(NEUTRAL, 1.08), dark=0.74)                         # the rolled cuff shows the paler inside
    cuff.fill((0.98, 0.94, 0.92), k=0.35)
    cuff.shade(lambda A, C: 1.0 - 0.2 * np.exp(-((A - 0.25) / 0.12) ** 2))
    collar.plaid(16, mul(NEUTRAL, 0.92))
    collar.fill(None, k=0.92)
    collar.px(FRONT, collar.keys[0], -2, 0, 4, 16, mul(NEUTRAL, 0.35))   # the open collar
    collar.px(FRONT, collar.keys[0], -3, 0, 1, 16, None, k=0.5)
    collar.px(FRONT, collar.keys[0], 2, 0, 1, 16, None, k=0.5)
    t.noise(0.07, 5)
    p.mats = [material("angler_flannel", image=t.image())]
    return p


# ---------------------------------------------------------------- vest and jacket

def build_vest(M):
    t = Tex("tex_vest", 256, NEUTRAL)
    p = Part("Vest_Fishing")
    m = 0.034
    zs = (1.02, 1.10, 1.214, 1.347, 1.43, 1.47)
    body = p.loft([torso_ring(zs[0], m - 0.010)] + [torso_ring(z, m) for z in zs], n=12, axis=Z, e=TORSO_E,
                  caps=(False, False), strip=t.strip(0, 0, 256, 160))
    nk = BODY["neck"]
    w = {"Spine2": 0.8, "Neck": 0.2}
    collar = p.loft([R((0, 0.030, 1.470), 0.110 * nk, 0.098 * nk, w), R((0, 0.030, 1.505), 0.086 * nk, 0.080 * nk, w),
                     R((0, 0.030, 1.505), 0.078 * nk, 0.072 * nk, w)], n=12, axis=Z, caps=(False, False),
                    strip=t.strip(0, 160, 128, 16))
    # --- paint: the zip, rows of pockets, a fly patch and a D-ring
    body.shade(side_shade(0.18))
    body.hline(zs[0] + 0.004, 0, 1, k=0.7, w=2)
    body.vline(FRONT, None, None, (0.16, 0.16, 0.15), w=2, fixed=True)
    for s in (-1, 1):
        for i, (a, c0, c1) in enumerate(((0.045, 1.25, 1.34), (0.105, 1.25, 1.34), (0.06, 1.06, 1.20), (0.14, 1.07, 1.20))):
            ac = FRONT + s * a
            hw = 0.026 if i < 2 else 0.036
            body.fill(None, ac - hw, ac + hw, c0, c1, k=0.86)
            body.outline(ac - hw, ac + hw, c0, c1, k=0.55)
            body.fill(None, ac - hw, ac + hw, c1 - 0.03, c1, k=0.8)            # flap
            body.hline(c1 - 0.03, ac - hw, ac + hw, k=0.5)
            body.px(ac, c1 - 0.016, -1, -1, 3, 2, (0.15, 0.15, 0.14), fixed=True)   # snap
    patch_a = FRONT + 0.075
    body.fill((0.86, 0.82, 0.72), patch_a - 0.03, patch_a + 0.03, 1.36, 1.41, fixed=True)  # sheepskin fly patch
    for y in range(3):
        body.px(patch_a, 1.385, -4 + y * 3, -1, 1, 3, (0.70, 0.66, 0.56), fixed=True)
    body.fill(None, 0.12, 0.38, 1.10, 1.30, k=0.88)                         # back pouch
    body.outline(0.12, 0.38, 1.10, 1.30, k=0.6)
    body.px(0.25, 1.44, -2, -2, 5, 4, mul(STEEL, 0.9), fixed=True)          # D-ring
    collar.fill(None, k=0.8)
    t.noise(0.06, 12)
    p.mats = [material("angler_vest", image=t.image())]
    return p


def build_jacket(M):
    t = Tex("tex_jacket", 256, NEUTRAL)
    p = Part("Jacket_Rain")
    m = 0.048
    zs = (0.90, 0.96, 1.10, 1.214, 1.347, 1.43, 1.48, 1.51)
    body = p.loft([torso_ring(zs[0], m - 0.012)] + [torso_ring(z, m) for z in zs], n=12, axis=Z, e=TORSO_E,
                  caps=(False, True), strip=t.strip(0, 0, 256, 128))
    nk = BODY["neck"]
    w = {"Spine2": 0.6, "Neck": 0.4}
    collar = p.loft([R((0, 0.028, 1.505), 0.088 * nk, 0.088 * nk, w), R((0, 0.028, 1.575), 0.080 * nk, 0.080 * nk, w),
                     R((0, 0.028, 1.575), 0.070 * nk, 0.070 * nk, w), R((0, 0.028, 1.52), 0.066 * nk, 0.066 * nk, w)],
                    n=12, axis=Z, caps=(False, False), strip=t.strip(0, 128, 128, 16))
    end = 0.715
    sl = p.loft(sleeve(end, 0.024), n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False),
                strip=t.strip(0, 144, 96, 112), mirror=True)
    cuff = _cuff(p, end, 0.010, 0.026, 0.030, t.strip(96, 144, 96, 16))
    # --- paint
    body.shade(side_shade(0.20))
    body.vline(FRONT, None, None, (0.14, 0.14, 0.13), w=2, fixed=True)    # zip
    body.fill(None, 0, 1, zs[0], 0.93, k=0.8)                               # hem band
    for s in (-1, 1):
        a = FRONT + s * 0.13
        body.stroke(a - s * 0.03, 1.04, a + s * 0.01, 1.16, k=0.55, w=1.4)  # hand-warmer pockets
        body.fill(None, FRONT + s * 0.04, FRONT + s * 0.12, 1.30, 1.36, k=0.85)   # chest pocket flaps
        body.hline(1.30, FRONT + s * 0.04, FRONT + s * 0.12, k=0.6)
        body.stroke(FRONT + s * 0.15, 1.42, FRONT + s * 0.11, 1.28, k=0.8, w=2.2)
    body.hline(1.40, 0, 1, k=0.8)                                           # yoke
    sl.shade(lambda A, C: 1.0 - 0.22 * np.exp(-((A - 0.25) / 0.12) ** 2))
    sl.hline(0.19, 0, 1, k=0.7)
    for a0, c0, a1, c1 in ((0.05, 0.47, 0.2, 0.45), (0.6, 0.46, 0.8, 0.48), (0.1, 0.62, 0.3, 0.64), (0.55, 0.60, 0.75, 0.58)):
        sl.stroke(a0, c0, a1, c1, k=0.75, w=2.0)
    cuff.fill(None, k=0.75)
    collar.fill(None, k=0.9)
    collar.hline(collar.keys[1] - 0.004, 0, 1, k=0.7)
    t.noise(0.04, 13)
    p.mats = [material("angler_jacket", image=t.image())]
    return p


# ---------------------------------------------------------------- bottoms

def build_bib(M, overalls=False):
    """The waders (and the same cut in denim: the overalls)."""
    t = Tex("tex_overalls" if overalls else "tex_waders", 256, NEUTRAL)
    p = Part("Bottom_Overalls" if overalls else "Bottom_Waders")
    m = 0.012
    top = 1.30
    body = p.loft([hip_ring(0.002)] + [torso_ring(z, m) for z in (0.91, 0.96, 1.10, 1.214, top)],
                  n=12, axis=Z, e=TORSO_E, caps=(True, False), strip=t.strip(0, 0, 256, 112))
    hem = p.loft([torso_ring(top - 0.004, m), torso_ring(top - 0.004, m + 0.007), torso_ring(top + 0.026, m + 0.007),
                  torso_ring(top + 0.026, m - 0.007)],
                 n=12, axis=Z, e=TORSO_E, caps=(False, False), strip=t.strip(0, 112, 256, 8))
    belt = p.loft([torso_ring(1.058, m), torso_ring(1.058, m + 0.007), torso_ring(1.096, m + 0.007), torso_ring(1.096, m)],
                  n=12, axis=Z, e=TORSO_E, caps=(False, False), strip=t.strip(0, 120, 256, 8))
    lg = leg(0.205, 0.010)
    lg = [R(lg[0]["c"], lg[0]["ra"] - 0.016, lg[0]["rb"] - 0.016, lg[0]["w"])] + lg
    legs = p.loft(lg, n=10, axis=Z, e=0.92, caps=(False, True), strip=t.strip(0, 128, 128, 128), mirror=True)
    sx, sm = 0.092 * BODY["w"], 0.019
    path = [(sx, surf(z, sx, m=sm), z) for z in (1.300, 1.38, 1.44, 1.478)]
    path += [(sx, 0.028, 1.510)]
    path += [(sx, surf(z, sx, back=True, m=sm), z) for z in (1.478, 1.44, 1.38, 1.300)]
    strap = p.loft([R(c, 0.024, 0.008, torso_w) for c in path], n=4, ref=(1, 0, 0), phase=math.pi / 4,
                   strip=t.strip(128, 128, 32, 128), mirror=True)
    trim = mul(NEUTRAL, 0.62)
    metal = BRASS if overalls else STEEL
    # --- paint
    body.shade(side_shade(0.18))
    body.vline(0.0, k=0.72)
    body.vline(0.5, k=0.72)
    body.vline(FRONT, 0.86, 1.14, k=0.78)                                 # centre seam up to the pocket
    body.vline(0.25, 0.86, 1.30, k=0.8)
    if overalls:
        body.fill(None, FRONT - 0.07, FRONT + 0.07, 1.15, 1.262, k=0.92)  # bib pocket, double stitched
        body.outline(FRONT - 0.07, FRONT + 0.07, 1.15, 1.262, k=0.7)
        for c in (1.152, 1.26):
            body.hline(c, FRONT - 0.068, FRONT + 0.068, STITCH, fixed=True)
        body.vline(FRONT - 0.068, 1.152, 1.26, STITCH, fixed=True)
        body.vline(FRONT + 0.068, 1.152, 1.26, STITCH, fixed=True)
        body.vline(FRONT, 1.18, 1.26, k=0.7)                              # pencil slot
        for s in (-1, 1):
            body.px(FRONT + s * 0.17, 1.02, -2, -2, 4, 4, BRASS, fixed=True)   # side buttons
            body.stroke(FRONT + s * 0.06, 0.98, FRONT + s * 0.16, 1.05, k=0.6, w=1.2)   # front pockets
        body.hline(1.012, 0, 1, STITCH, fixed=True)
    else:
        body.fill(trim, FRONT - 0.078, FRONT + 0.078, 1.15, 1.268, k=0.45)  # chest pocket
        body.outline(FRONT - 0.078, FRONT + 0.078, 1.15, 1.268, k=0.55)
        body.hline(1.242, FRONT - 0.078, FRONT + 0.078, k=0.55)
        body.hline(1.236, FRONT - 0.066, FRONT + 0.066, col=mul(STEEL, 0.8), fixed=True)   # zip
    for s in (-1, 1):                                                     # creases running to the crotch
        body.stroke(FRONT + s * 0.10, 0.99, FRONT + s * 0.02, 0.90, k=0.72, w=2.2)
        body.stroke(FRONT + s * 0.15, 1.03, FRONT + s * 0.07, 0.95, k=0.8, w=2.0)
        body.stroke(FRONT + s * 0.12, 1.13, FRONT + s * 0.04, 1.11, k=0.82, w=1.6)
        body.stroke(0.25 + s * 0.10, 1.00, 0.25 + s * 0.03, 0.93, k=0.78, w=2.0)
    if overalls:
        hem.fill(None, k=0.86)
        hem.hline(hem.keys[0] + 0.004, 0, 1, STITCH, fixed=True)
        belt.fill(None, k=0.97)                                           # (no belt on overalls)
        belt.hline(belt.keys[0] + 0.02, 0, 1, STITCH, fixed=True)
    else:
        hem.fill(trim)
        hem.hline(hem.keys[0], 0, 1, k=1.25, w=2)
        belt.fill((0.15, 0.16, 0.13), fixed=True)
        belt.px(FRONT, belt.keys[0], -7, 0, 14, 8, STEEL, fixed=True)
        belt.px(FRONT, belt.keys[0], -4, 2, 8, 4, (0.2, 0.2, 0.2), fixed=True)
    # legs: a 0 = outer seam, 0.5 = inseam, 0.75 = front
    legs.shade(lambda A, C: 1.0 - 0.20 * np.exp(-((A - 0.5) / 0.09) ** 2) - 0.06 * np.clip((0.5 - C) / 0.3, 0, 1))
    legs.vline(0.0, k=0.72)
    legs.vline(0.5, k=0.72)
    if overalls:
        legs.vline(0.012, None, None, STITCH, fixed=True)
        legs.fill(None, 0, 1, 0.205, 0.25, k=0.85)                        # turned-up cuff
        legs.hline(0.25, 0, 1, k=0.6)
        legs.vline(0.10, 0.70, 0.84, k=0.7)                               # hammer loop
        legs.vline(0.14, 0.70, 0.84, k=0.7)
    else:
        legs.fill(trim, FRONT - 0.13, FRONT + 0.13, 0.40, 0.63, k=0.38)   # knee patch
        legs.outline(FRONT - 0.13, FRONT + 0.13, 0.40, 0.63, k=0.6)
    for a0, c0, a1, c1, k in ((0.13, 0.50, 0.37, 0.50, 0.7), (0.15, 0.54, 0.35, 0.545, 0.72), (0.16, 0.465, 0.34, 0.46, 0.76),
                              (0.55, 0.245, 0.95, 0.26, 0.72), (0.05, 0.29, 0.45, 0.30, 0.76), (0.6, 0.33, 0.98, 0.345, 0.8),
                              (0.50, 0.90, 0.68, 0.84, 0.72), (0.50, 0.84, 0.64, 0.78, 0.78), (0.52, 0.76, 0.6, 0.70, 0.84),
                              (0.86, 0.66, 0.98, 0.70, 0.84), (0.62, 0.36, 0.9, 0.38, 0.84)):
        legs.stroke(a0, c0, a1, c1, k=k, w=2.0)
    legs.fill(None, 0, 1, 0.205, 0.225, k=0.7)
    strap.fill(None if overalls else trim, k=0.88 if overalls else None)
    strap.fill(None, 0.0, 0.06, k=1.15)
    strap.fill(None, 0.25, 0.31, k=1.15)
    strap.fill(metal, 0, 1, 0.02, 0.055, fixed=True)                      # buckles, front and back
    strap.fill(metal, 0, 1, strap.keys[-1] - 0.045, strap.keys[-1] - 0.015, fixed=True)
    if overalls:                                                          # denim twill
        rng = np.random.default_rng(14)
        yy, xx = np.mgrid[0:256, 0:256]
        t.a *= (0.94 + 0.06 * (((xx + yy) % 4) < 2))[..., None]
        t.a *= (0.95 + 0.1 * rng.random((256, 256)))[..., None]
    t.noise(0.08, 9)
    p.mats = [material("angler_overalls" if overalls else "angler_waders", image=t.image())]
    return p


def build_waders(M):
    return build_bib(M)


def build_overalls(M):
    return build_bib(M, overalls=True)


def build_pants(M, shorts=False):
    t = Tex("tex_shorts" if shorts else "tex_pants", 256, NEUTRAL)
    p = Part("Bottom_Shorts" if shorts else "Bottom_Pants")
    m = -0.004
    body = p.loft([hip_ring(-0.006)] + [torso_ring(z, m) for z in (0.91, 0.96, 1.005)], n=12, axis=Z, e=TORSO_E,
                  caps=(True, False), strip=t.strip(0, 0, 256, 64))
    z0 = 0.50 if shorts else 0.17
    lg = leg(z0, 0.0 if shorts else -0.004)
    lg = [R(lg[0]["c"], lg[0]["ra"] - 0.012, lg[0]["rb"] - 0.012, lg[0]["w"])] + lg
    legs = p.loft(lg, n=10, axis=Z, e=0.92, caps=(False, True), strip=t.strip(0, 64, 256, 192), mirror=True)
    # --- paint
    body.shade(side_shade(0.16))
    body.fill(None, 0, 1, 0.975, None, k=0.82)                            # waistband
    body.hline(0.975, 0, 1, k=0.7)
    for a in (FRONT - 0.13, FRONT + 0.13, 0.25 - 0.1, 0.25 + 0.1, 0.0, 0.5):
        body.vline(a, 0.975, None, k=0.65, w=2)                           # belt loops
    body.vline(FRONT, 0.88, 0.975, k=0.7)                                 # fly
    body.vline(FRONT + 0.03, 0.90, 0.975, k=0.8)
    for s in (-1, 1):
        body.stroke(FRONT + s * 0.08, 0.975, FRONT + s * 0.16, 0.93, k=0.7, w=1.3)   # front pockets
        body.outline(0.25 + s * 0.12 - 0.05, 0.25 + s * 0.12 + 0.05, 0.89, 0.95, k=0.8)   # back pockets
    legs.shade(lambda A, C: 1.0 - 0.18 * np.exp(-((A - 0.5) / 0.09) ** 2))
    legs.vline(0.0, k=0.72)
    legs.vline(0.5, k=0.75)
    legs.fill(None, 0, 1, z0, z0 + 0.025, k=0.82)                         # hem
    if not shorts:
        for a0, c0, a1, c1 in ((0.62, 0.50, 0.88, 0.51), (0.64, 0.54, 0.86, 0.545), (0.6, 0.25, 0.9, 0.27),
                               (0.55, 0.90, 0.68, 0.84), (0.1, 0.52, 0.35, 0.51)):
            legs.stroke(a0, c0, a1, c1, k=0.78, w=2.0)
        legs.vline(0.20, 0.62, 0.78, k=0.7)                               # cargo pocket edge
    else:
        legs.stroke(0.60, 0.86, 0.70, 0.82, k=0.78, w=2.0)
    rng = np.random.default_rng(15)
    yy, xx = np.mgrid[0:256, 0:256]
    t.a *= (0.95 + 0.05 * (((xx + yy) % 4) < 2))[..., None]               # twill
    t.a *= (0.96 + 0.08 * rng.random((256, 256)))[..., None]
    p.mats = [material("angler_shorts" if shorts else "angler_pants", image=t.image())]
    return p


def build_shorts(M):
    return build_pants(M, shorts=True)


def build_boots(M):
    t = Tex("tex_boots", 128, BOOT)
    p = Part("Feet_Boots")
    x = 0.095
    ft, toe = {"LeftFoot": 1}, {"LeftToeBase": 1}

    def floor(q, a):
        return Vector((q.x, q.y, max(q.z, 0.012)))

    shape = [(0.100, 0.048, 0.028, 0.034, ft), (0.082, 0.056, 0.045, 0.056, ft), (0.000, 0.060, 0.050, 0.060, ft),
             (-0.070, 0.052, 0.054, 0.052, {"LeftFoot": 0.75, "LeftToeBase": 0.25}),
             (-0.115, 0.045, 0.055, 0.045, {"LeftFoot": 0.5, "LeftToeBase": 0.5}),
             (-0.180, 0.040, 0.052, 0.040, toe), (-0.212, 0.034, 0.034, 0.028, toe)]
    foot = p.loft([R((x, y, z), ra, rb, w, mod=floor) for y, z, ra, rb, w in shape],
                  n=10, axis=(0, -1, 0), ref=(1, 0, 0), e=0.75, strip=t.strip(0, 0, 128, 48))
    sole = p.loft([R((x, y, 0.012), ra + 0.006, 0.013, w) for y, z, ra, rb, w in shape],
                  n=10, axis=(0, -1, 0), ref=(1, 0, 0), e=0.75, strip=t.strip(0, 88, 128, 12))
    lk = max(1.0, BODY["leg"])
    shaft = p.loft([R((0.093, 0.040, 0.085), 0.050 * lk, 0.056 * lk, {"LeftFoot": 0.5, "LeftLeg": 0.5}),
                    R((0.092, 0.036, 0.200), 0.056 * lk, 0.060 * lk, {"LeftLeg": 1}),
                    R((0.092, 0.035, 0.275), 0.056 * lk, 0.060 * lk, {"LeftLeg": 1})],
                   n=10, axis=Z, strip=t.strip(0, 48, 128, 40))
    p._mirror(0, 0)
    foot.shade(lambda A, C: 1.0 + 0.16 * np.exp(-((A - 0.25) / 0.07) ** 2) - 0.2 * np.exp(-((A - 0.75) / 0.2) ** 2))
    foot.fill(mul(BOOT, 0.78), 0, 1, 0.135, None)                         # toe cap
    foot.hline(0.135, 0, 1, k=0.6)
    foot.hline(-0.06, 0, 1, k=0.7)                                        # heel counter
    for i in range(5):                                                    # laces
        foot.px(0.25, 0.01 + i * 0.024, -6, 0, 12, 1, (0.78, 0.72, 0.58))
    foot.vline(0.25, 0.0, 0.12, k=0.6)
    shaft.shade(side_shade(0.1))
    shaft.fill(mul(BOOT, 0.75), 0, 1, 0.245, None)
    for i in range(4):
        shaft.px(FRONT, 0.10 + i * 0.035, -6, 0, 12, 1, (0.78, 0.72, 0.58))
    shaft.vline(FRONT, 0.085, 0.245, k=0.6)
    sole.fill((0.13, 0.11, 0.10))
    for xx in range(0, 128, 4):
        t.a[88:100, xx:xx + 1] *= 1.5
    t.noise(0.07, 11)
    p.mats = [material("angler_boots", image=t.image())]
    return p


# ---------------------------------------------------------------- rod and scene

def build_rod(M):
    """Along +Z from the grip (z 0) to the tip (z 2.0); the reel hangs on +Y."""
    p = Part("Rod_Spinning", [M["rod"], M["cork"], M["metal"], M["reel"]])
    p.loft([R((0, 0, -0.105), 0.013), R((0, 0, -0.10), 0.017), R((0, 0, 0.06), 0.016)], n=6, axis=Z, mat=1)
    p.loft([R((0, 0, 0.06), 0.014), R((0, 0, 0.17), 0.014)], n=6, axis=Z, mat=3)
    p.loft([R((0, 0, 0.17), 0.016), R((0, 0, 0.25), 0.012)], n=6, axis=Z, mat=1)
    p.loft([R((0, 0, 0.25), 0.008), R((0, 0, 1.2), 0.005), R((0, 0, 2.0), 0.0025)], n=5, axis=Z, mat=0)
    # reel: foot, stem, body, spool, crank
    p.box((0, 0.034, 0.115), (0.012, 0.045, 0.022), {}, mat=3)
    p.box((0, 0.068, 0.110), (0.030, 0.036, 0.050), {}, mat=3)
    p.loft([R((0, 0.066, 0.135), 0.020), R((0, 0.066, 0.145), 0.027), R((0, 0.066, 0.185), 0.027),
            R((0, 0.066, 0.195), 0.020)], n=8, axis=Z, mat=2)
    p.box((0.026, 0.068, 0.105), (0.024, 0.008, 0.008), {}, mat=2)
    p.box((0.040, 0.068, 0.090), (0.010, 0.012, 0.034), {}, mat=1)
    for gz, s in ((0.55, 0.032), (0.88, 0.026), (1.20, 0.020), (1.50, 0.015), (1.76, 0.012), (1.985, 0.009)):
        p.box((0, s / 2, gz), (0.005, s, 0.005), {}, mat=2)
        p.box((0, s, gz), (s * 0.7, 0.005, 0.005), {}, mat=2)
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
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=YBOT)
        new = [o for o in bpy.data.objects if o not in before]
        arm = next(o for o in new if o.type == "ARMATURE")
        arm["angler_rig"] = True
        arm.name = "Armature"
        for o in new:                      # Mixamo's mannequin meshes are not needed
            if o.type == "MESH":
                bpy.data.objects.remove(o, do_unlink=True)
    return arm


def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_animations=False, export_yup=True)


def build_part(f, M, arm, coll):
    """Builds one part for every body: the base mesh, with the others as shape keys."""
    verts, part = {}, None
    for key in BODY_ORDER:
        BODY.clear()
        BODY.update(BODIES[key])
        part = f(M)
        verts[key] = [v.copy() for v in part.v]
    base = verts[BASE_BODY]
    keys = {k: v for k, v in verts.items()
            if k != BASE_BODY and any((a - b).length > 1e-6 for a, b in zip(v, base))}
    return part.build(arm, coll, keys)


def main(do_export=True):
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    arm = find_rig()
    M = {
        "metal": material("rod_metal", STEEL, 0.5),
        "rod": material("rod_blank", (0.13, 0.12, 0.11), 0.6),
        "cork": material("rod_cork", (0.78, 0.62, 0.44)),
        "reel": material("rod_reel", (0.20, 0.20, 0.22), 0.5),
    }
    coll = collection("Angler")
    parts = [build_part(f, M, arm, coll) for f in PARTS]
    BODY.clear()
    BODY.update(BODIES[BASE_BODY])
    rod = build_rod(M).build(None, collection("Rod"))
    if do_export:
        os.makedirs(OUT, exist_ok=True)
        export([arm] + parts, os.path.join(OUT, "angler.glb"))
        export([rod], os.path.join(OUT, "rod.glb"))
    rod.location = (1.2, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    return arm, parts, rod


PARTS = [
    lambda M: build_head(M), lambda M: build_head(M, female=True),
    lambda M: build_head(M, plain=True), lambda M: build_head(M, female=True, plain=True), build_hands, build_skin_torso, build_skin_arms, build_skin_legs,
    build_hair_short, build_hair_medium, build_hair_long, build_hair_ponytail, build_hair_bun,
    build_beard_stubble, build_beard_moustache, build_beard_goatee, build_beard_full,
    build_cap, build_cap_back, build_bucket, build_beanie,
    build_tank, build_tee, build_longsleeve, build_flannel,
    build_vest, build_jacket,
    build_pants, build_shorts, build_waders, build_overalls,
    build_boots,
]

if __name__ == "__main__" or globals().get("RUN", False):
    main(globals().get("EXPORT", True))
