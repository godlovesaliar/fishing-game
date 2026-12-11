"""Builds the Mass Bass angler in Blender and exports it for the game.

Run inside Blender (Scripting tab, or exec() it). It imports Mixamo's Y Bot for its
skeleton, builds a realistically proportioned low-poly figure around that skeleton
with hand-set bone weights and small painted textures (plaid, seams, pockets, folds,
a face, a cap logo), and exports:

    assets/models/angler/angler.glb   every part, skinned to the Mixamo bones
    assets/models/angler/rod.glb      the spinning rod (grip at the origin, tip at +Y 2.0)

Each part is its own mesh named <Slot>_<Variant> (Body_Head, Hair_Short, Top_Flannel,
Bottom_Waders, Feet_Boots, Hat_Cap, ...) with its own texture, so the game can swap
one slot at a time. The game keeps using the Y Bot's skeleton and re-binds these
meshes to it, which is why every Mixamo animation keeps working
(see scripts/iso/angler_model.gd).

To add a variant: write another build_<thing>() that returns a Part, add it to
PARTS at the bottom, and run the script again.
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
    return mat


# ---------------------------------------------------------------- texture painting

class Tex:
    """A small square texture painted in code. Each loft owns a Strip of it."""

    def __init__(self, name, n, base):
        self.name, self.n = name, n
        self.a = np.empty((n, n, 3), dtype=np.float64)
        self.a[:] = base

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
            img = bpy.data.images.new(self.name, self.n, self.n)
        px = np.ones((self.n, self.n, 4), dtype=np.float32)
        px[..., :3] = np.clip(self.a, 0.0, 1.0)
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
        return self.tex.a[ya:yb, xa:xb]

    def _reg(self, a0, a1, c0, c1):
        c0 = self.keys[0] if c0 is None else c0
        c1 = self.keys[-1] if c1 is None else c1
        xa, xb = sorted((int(round(self.X(a0))), int(round(self.X(a1)))))
        ya, yb = sorted((int(round(self.Y(c0))), int(round(self.Y(c1)))))
        return self._clip(xa, max(xb, xa + 1), ya, max(yb, ya + 1))

    @staticmethod
    def _put(reg, col, k):
        if col is not None and k is not None:
            reg[:] = reg * (1.0 - k) + np.array(col) * k
        elif col is not None:
            reg[:] = col
        else:
            reg *= k

    def fill(self, col=None, a0=0.0, a1=1.0, c0=None, c1=None, k=None):
        """col alone paints, k alone multiplies, both blend toward col by k."""
        self._put(self._reg(a0, a1, c0, c1), col, k)

    def px(self, a, c, dx, dy, w, h, col=None, k=None):
        x, y = int(round(self.X(a))) + dx, int(round(self.Y(c))) + dy
        self._put(self._clip(x, x + w, y, y + h), col, k)

    def hline(self, c, a0=0.0, a1=1.0, col=None, k=None, w=1):
        xa, xb = sorted((int(round(self.X(a0))), int(round(self.X(a1)))))
        y = int(round(self.Y(c)))
        self._put(self._clip(xa, xb, y, y + w), col, k)

    def vline(self, a, c0=None, c1=None, col=None, k=None, w=1):
        c0 = self.keys[0] if c0 is None else c0
        c1 = self.keys[-1] if c1 is None else c1
        x = int(round(self.X(a))) - w // 2
        ya, yb = sorted((int(round(self.Y(c0))), int(round(self.Y(c1)))))
        self._put(self._clip(x, x + w, ya, yb), col, k)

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

    def bitmap(self, a, c, rows, pal):
        """Pixel art, centred on (a, c). rows run top to bottom; '.' is clear."""
        x0 = int(round(self.X(a))) - len(rows[0]) // 2
        y0 = int(round(self.Y(c))) + len(rows) // 2
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in pal:
                    self._clip(x0 + i, x0 + i + 1, y0 - j, y0 - j + 1)[:] = pal[ch]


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

    def build(self, arm, coll):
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
    return _table(TORSO, z)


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


# Head cross-sections: (z, centre y, half width, half depth). Life-size.
HEAD = [(1.553, -0.040, 0.026, 0.032), (1.575, -0.030, 0.057, 0.068), (1.615, -0.016, 0.073, 0.089),
        (1.665, -0.008, 0.077, 0.099), (1.715, -0.005, 0.080, 0.104), (1.758, -0.004, 0.076, 0.100),
        (1.790, -0.003, 0.058, 0.078), (1.806, -0.003, 0.028, 0.038)]
HEAD_E = 0.92
HEAD_W = {"Head": 1}


def head_ring(z, m=0.0, **kw):
    cy, ra, rb = _table(HEAD, z)
    return R((0, cy, z), ra + m, rb + m, HEAD_W, **kw)


def head_front(z):
    cy, ra, rb = _table(HEAD, z)
    return cy - rb


def side_shade(depth=0.16, width=0.07):
    """Darkens the two flanks (a = 0 / 0.5 / 1) of a loft that runs up the body."""
    def fn(A, C):
        k = sum(np.exp(-((A - s) / width) ** 2) for s in (0.0, 0.5, 1.0))
        return 1.0 - depth * k
    return fn


# ---------------------------------------------------------------- parts

def build_head(M):
    t = Tex("tex_head", 256, SKIN)
    p = Part("Body_Head")
    neck = p.loft([R((0, 0.030, 1.46), 0.052, 0.056, {"Spine2": 1}), R((0, 0.028, 1.50), 0.050, 0.055, {"Neck": 1}),
                   R((0, 0.010, 1.585), 0.048, 0.053, {"Neck": 0.5, "Head": 0.5}), R((0, 0.002, 1.62), 0.046, 0.050, HEAD_W)],
                  n=10, axis=Z, strip=t.strip(0, 128, 128, 48))
    head = p.loft([head_ring(z) for z, _, _, _ in HEAD], n=12, axis=Z, e=HEAD_E, strip=t.strip(0, 0, 256, 128))
    sw = t.strip(128, 128, 16, 16)
    sw_uv = sw.uv(0.5, 0.5)
    ny = head_front(1.668)
    nose = p.loft([R((0, ny + 0.008, 1.672), 0.017, 0.026, HEAD_W), R((0, ny - 0.015, 1.661), 0.011, 0.010, HEAD_W)],
                  n=4, axis=(0, -1, 0), phase=math.pi / 4, strip=t.strip(144, 128, 16, 16))
    p.box((0.079, 0.012, 1.683), (0.014, 0.030, 0.050), HEAD_W, mirror=True, uv=sw_uv)

    # --- paint
    neck.fill(k=0.86)
    neck.shade(lambda A, C: 0.9 + 0.1 * np.clip((1.60 - C) / 0.12, 0, 1))
    sw.fill(mul(SKIN, 0.93))
    nose.fill(mul(SKIN, 0.96))
    head.shade(lambda A, C: 1.0 - 0.12 * np.clip((1.60 - C) / 0.04, 0, 1))                 # under the jaw
    head.shade(lambda A, C: 1.0 - 0.07 * np.exp(-((A - 0.5) / 0.05) ** 2) - 0.07 * np.exp(-(A / 0.05) ** 2)
               - 0.07 * np.exp(-((A - 1) / 0.05) ** 2))
    stubble = (0.50, 0.40, 0.34)
    for z0, z1, k in ((1.553, 1.60, 0.34), (1.60, 1.622, 0.26), (1.622, 1.640, 0.14)):
        head.fill(stubble, 0.54, 0.96, z0, z1, k=k)
    head.fill(stubble, 0.54, 0.585, 1.64, 1.70, k=0.22)                                   # sideburns
    head.fill(stubble, 0.915, 0.96, 1.64, 1.70, k=0.22)
    head.fill(None, FRONT - 0.085, FRONT + 0.085, 1.688, 1.716, k=0.93)                    # eye sockets
    white, dark, lid = (0.93, 0.92, 0.88), (0.12, 0.09, 0.08), (0.36, 0.24, 0.19)
    for s in (-1, 1):
        cx = s * 13
        head.px(FRONT, 1.700, cx - 4, -2, 8, 4, white)
        head.px(FRONT, 1.700, cx - 2 - s, -2, 4, 4, (0.26, 0.34, 0.28))                   # iris
        head.px(FRONT, 1.700, cx - 1 - s, -1, 2, 2, dark)                                     # pupil
        head.px(FRONT, 1.700, cx - 5, 2, 10, 1, dark)
        head.px(FRONT, 1.700, cx - 4, -3, 8, 1, None, k=0.82)
        head.px(FRONT, 1.722, cx - 6, 0, 12, 2, mul(HAIR, 0.8))                                     # brow
        head.px(FRONT, 1.722, cx + (3 if s > 0 else -6), -1, 3, 1, mul(HAIR, 0.8))
        head.px(FRONT, 1.652, s * 4 - 1, 0, 2, 1, None, k=0.72)                           # nostril
    head.px(FRONT, 1.613, -8, 0, 16, 2, (0.45, 0.24, 0.22))                               # mouth
    head.px(FRONT, 1.613, -6, -2, 12, 2, (0.72, 0.45, 0.40))
    head.px(FRONT, 1.613, -5, -4, 10, 1, None, k=0.86)
    p.mats = [material("angler_head", image=t.image())]
    return p


def build_hands(M):
    t = Tex("tex_hands", 128, SKIN)
    p = Part("Body_Hands")
    z = 1.436
    fa, hd = {"LeftForeArm": 1}, {"LeftHand": 1}
    arm = p.loft([R((0.49, 0.062, z), 0.045, 0.043, fa),
                  R((0.64, 0.062, z), 0.038, 0.034, fa),
                  R((0.71, 0.062, z), 0.031, 0.025, fa),
                  R((0.738, 0.063, z), 0.030, 0.021, {"LeftForeArm": 0.5, "LeftHand": 0.5}),
                  R((0.770, 0.065, z), 0.039, 0.018, hd, e=0.7),
                  R((0.825, 0.068, z - 0.001), 0.043, 0.016, hd, e=0.7),
                  R((0.858, 0.069, z - 0.002), 0.042, 0.014, {"LeftHand": 0.5, "LeftHandMiddle1": 0.5}, e=0.7),
                  R((0.888, 0.070, z - 0.003), 0.040, 0.012, {"LeftHandMiddle1": 0.5, "LeftHandMiddle2": 0.5}, e=0.7),
                  R((0.912, 0.070, z - 0.004), 0.036, 0.011, {"LeftHandMiddle2": 0.5, "LeftHandMiddle3": 0.5}, e=0.7),
                  R((0.928, 0.070, z - 0.005), 0.027, 0.008, {"LeftHandMiddle3": 1}, e=0.7)],
                 n=10, axis=(1, 0, 0), ref=(0, -1, 0), strip=t.strip(0, 0, 80, 128), mirror=True)
    thumb = p.loft([R((0.762, 0.040, 1.426), 0.015, w=hd),
                    R((0.786, 0.024, 1.412), 0.015, w={"LeftHandThumb1": 1}),
                    R((0.808, 0.010, 1.398), 0.013, w={"LeftHandThumb1": 0.5, "LeftHandThumb2": 0.5}),
                    R((0.828, -0.002, 1.386), 0.012, w={"LeftHandThumb2": 0.6, "LeftHandThumb3": 0.4}),
                    R((0.842, -0.011, 1.378), 0.008, w={"LeftHandThumb3": 1})],
                   n=6, ref=(0, 0, 1), strip=t.strip(80, 0, 32, 64), mirror=True)
    # around the arm: a 0 = thumb edge, 0.25 = palm, 0.5 = little finger, 0.75 = back of the hand
    arm.shade(lambda A, C: 1.0 - 0.12 * np.exp(-((A - 0.25) / 0.12) ** 2))
    for side in (0.25, 0.75):
        for da in (-0.085, 0.0, 0.085):
            arm.vline(side + da, 0.868, 0.928, k=0.70)
    arm.hline(0.858, 0.62, 0.88, k=0.88)
    arm.fill(None, 0.0, 1.0, 0.49, 0.56, k=0.82)             # in the cuff's shadow
    thumb.shade(lambda A, C: 0.97 + 0 * A)
    p.mats = [material("angler_hands", image=t.image())]
    return p


def build_hair(M):
    t = Tex("tex_hair", 64, HAIR)
    p = Part("Hair_Short")
    m = 0.007

    def hairline(q, a):
        back = (math.sin(a) + 1.0) / 2.0          # 0 at the forehead, 1 at the nape
        s = back * back * (3 - 2 * back)
        return Vector((q.x, q.y, 1.752 - 0.118 * s))

    st = p.loft([head_ring(1.70, m - 0.010, mod=hairline), head_ring(1.70, m, mod=hairline),
                 head_ring(1.762, m), head_ring(1.793, m), head_ring(1.806, m + 0.004)],
                n=12, axis=Z, e=HEAD_E, caps=(False, True), strip=t.strip(0, 0, 64, 64))
    for z in (1.762, 1.793):          # lift the crown a touch so it clears the scalp
        pass
    rng = np.random.default_rng(7)
    for x in range(64):               # strands
        t.a[:, x] *= 0.86 + 0.28 * rng.random()
    p.mats = [material("angler_hair", image=t.image())]
    return p


FISH = ["......GGGG......",
        "...GGGGGGGGG...G",
        ".GGGGGGGGGGGG.GG",
        "GGWGGGGGGGGGGGGG",
        "GGGGGGGLGGGGGGGG",
        ".GGGGLLLLLGGG.GG",
        "...GLLLLLGGG...G",
        "......GGG......."]


def build_cap(M):
    t = Tex("tex_cap", 128, CAP)
    p = Part("Hat_Cap")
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
    # --- paint
    t.strip(96, 96, 8, 8).fill(mul(CAP, 0.8))
    for i in range(6):
        crown.vline(i / 6.0 + 1 / 12.0, 1.742, 1.826, k=0.82)
    crown.fill(CREAM, FRONT - 0.165, FRONT + 0.165, 1.742, 1.808)
    crown.vline(FRONT, 1.742, 1.808, k=0.93)
    crown.hline(1.742, 0, 1, k=0.72, w=3)
    crown.shade(lambda A, C: 1.0 - 0.10 * np.clip((C - 1.79) / 0.04, 0, 1) * 0 + 0 * A)
    crown.bitmap(FRONT, 1.776, FISH, {"G": (0.20, 0.36, 0.24), "L": (0.62, 0.70, 0.52), "W": (0.95, 0.95, 0.9)})
    brim.fill(mul(CAP, 0.86))
    brim.fill(mul(CAP, 0.55), 0.5, 1.0)                  # underside
    for key in (0.03, 0.06):
        brim.hline(brim.keys[0] + key, 0.0, 0.5, k=1.12)
    t.noise(0.05, 3)
    p.mats = [material("angler_cap", image=t.image())]
    return p


def build_flannel(M):
    t = Tex("tex_flannel", 256, RED)
    p = Part("Top_Flannel")
    body = p.loft([torso_ring(z) for z in (0.96, 1.10, 1.214, 1.347, 1.43, 1.48, 1.51)],
                  n=12, axis=Z, e=TORSO_E, caps=(False, True), strip=t.strip(0, 0, 256, 128))
    nk = {"Spine2": 0.7, "Neck": 0.3}
    collar = p.loft([R((0, 0.030, 1.497), 0.088, 0.092, nk), R((0, 0.030, 1.497), 0.097, 0.101, nk),
                     R((0, 0.029, 1.540), 0.069, 0.074, nk), R((0, 0.029, 1.540), 0.061, 0.066, nk),
                     R((0, 0.030, 1.500), 0.057, 0.061, nk)],
                    n=10, axis=Z, caps=(False, False), strip=t.strip(0, 128, 128, 16))
    y, z = 0.062, 1.436
    sleeve = p.loft([R((0.110, y, 1.405), 0.074, 0.080, {"Spine2": 0.6, "LeftShoulder": 0.4}),
                     R((0.188, y, 1.428), 0.070, 0.073, {"LeftShoulder": 0.5, "LeftArm": 0.5}),
                     R((0.270, y, z), 0.061, 0.063, {"LeftArm": 1}),
                     R((0.400, y, z), 0.055, w={"LeftArm": 1}),
                     R((0.462, y, z), 0.054, w={"LeftArm": 0.5, "LeftForeArm": 0.5}),
                     R((0.515, y, z), 0.053, w={"LeftForeArm": 1})],
                    n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False), strip=t.strip(0, 144, 96, 112), mirror=True)
    fw = {"LeftForeArm": 1}
    cuff = p.loft([R((0.508, y, z), 0.050, w=fw), R((0.508, y, z), 0.061, w=fw),
                   R((0.556, y, z), 0.060, w=fw), R((0.556, y, z), 0.036, w=fw)],
                  n=10, axis=(1, 0, 0), ref=(0, -1, 0), caps=(False, False), strip=t.strip(96, 144, 96, 16), mirror=True)
    # --- paint
    body.plaid(16, RED)
    body.shade(side_shade(0.20))
    body.fill(None, FRONT - 0.016, FRONT + 0.016, k=0.84)                 # button placket
    body.vline(FRONT - 0.016, k=0.6)
    body.vline(FRONT + 0.016, k=0.6)
    for bz in (1.00, 1.09, 1.18, 1.27, 1.36, 1.44):
        body.px(FRONT, bz, -1, -1, 3, 3, CREAM)
        body.px(FRONT, bz, -1, -2, 3, 1, None, k=0.6)
    for s in (-1, 1):                                                     # chest pockets with flaps
        a = FRONT + s * 0.088
        body.fill(None, a - 0.036, a + 0.036, 1.335, 1.415, k=0.9)
        body.outline(a - 0.036, a + 0.036, 1.335, 1.415, k=0.5)
        body.hline(1.395, a - 0.036, a + 0.036, k=0.5)
        body.px(a, 1.395, -1, -3, 2, 2, CREAM)
        body.stroke(FRONT + s * 0.15, 1.41, FRONT + s * 0.12, 1.30, k=0.74, w=2.0)   # pull from the armpit
        body.stroke(0.25 + s * 0.16, 1.40, 0.25 + s * 0.13, 1.28, k=0.78, w=2.0)
    body.hline(1.44, 0.06, 0.44, k=0.55)                                  # back yoke
    body.vline(0.25, 1.20, 1.44, k=0.7)                                   # box pleat
    sleeve.plaid(16, RED)
    sleeve.shade(lambda A, C: 1.0 - 0.22 * np.exp(-((A - 0.25) / 0.12) ** 2))
    sleeve.hline(0.19, 0, 1, k=0.6)                                       # shoulder seam
    for a0, c0, a1, c1 in ((0.02, 0.43, 0.16, 0.47), (0.86, 0.44, 0.99, 0.47), (0.55, 0.42, 0.72, 0.46),
                           (0.34, 0.45, 0.48, 0.42), (0.05, 0.30, 0.2, 0.33), (0.6, 0.24, 0.8, 0.27)):
        sleeve.stroke(a0, c0, a1, c1, k=0.7, w=1.8)
    sleeve.fill(None, 0, 1, 0.49, 0.515, k=0.8)
    cuff.plaid(16, mul(RED, 1.12), dark=0.74)                             # the rolled cuff shows the paler inside
    cuff.fill((0.86, 0.60, 0.55), k=0.35)
    cuff.shade(lambda A, C: 1.0 - 0.2 * np.exp(-((A - 0.25) / 0.12) ** 2))
    collar.plaid(16, mul(RED, 0.92))
    collar.fill(None, k=0.92)
    collar.px(FRONT, collar.keys[0], -2, 0, 4, 16, mul(RED, 0.35))        # the open collar
    collar.px(FRONT, collar.keys[0], -3, 0, 1, 16, None, k=0.5)
    collar.px(FRONT, collar.keys[0], 2, 0, 1, 16, None, k=0.5)
    t.noise(0.07, 5)
    p.mats = [material("angler_flannel", image=t.image())]
    return p


def build_waders(M):
    t = Tex("tex_waders", 256, OLIVE)
    p = Part("Bottom_Waders")
    m = 0.012
    top = 1.30
    body = p.loft([R((0, 0.008, 0.86), 0.120, 0.100, {"Hips": 1})] + [torso_ring(z, m) for z in (0.91, 0.96, 1.10, 1.214, top)],
                  n=12, axis=Z, e=TORSO_E, caps=(True, False), strip=t.strip(0, 0, 256, 112))
    hem = p.loft([torso_ring(top - 0.004, m), torso_ring(top - 0.004, m + 0.007), torso_ring(top + 0.026, m + 0.007),
                  torso_ring(top + 0.026, m - 0.007)],
                 n=12, axis=Z, e=TORSO_E, caps=(False, False), strip=t.strip(0, 112, 256, 8))
    belt = p.loft([torso_ring(1.058, m), torso_ring(1.058, m + 0.007), torso_ring(1.096, m + 0.007), torso_ring(1.096, m)],
                  n=12, axis=Z, e=TORSO_E, caps=(False, False), strip=t.strip(0, 120, 256, 8))
    leg = p.loft([R((0.091, 0.035, 0.205), 0.058, 0.060, {"LeftLeg": 1}),
                  R((0.091, 0.035, 0.205), 0.074, 0.078, {"LeftLeg": 1}),
                  R((0.093, 0.022, 0.400), 0.079, 0.085, {"LeftLeg": 1}),
                  R((0.094, 0.004, 0.525), 0.079, 0.084, {"LeftLeg": 0.5, "LeftUpLeg": 0.5}),
                  R((0.094, 0.000, 0.660), 0.086, 0.097, {"LeftUpLeg": 1}),
                  R((0.093, 0.000, 0.840), 0.090, 0.110, {"LeftUpLeg": 0.75, "Hips": 0.25}),
                  R((0.086, 0.004, 0.950), 0.084, 0.110, {"LeftUpLeg": 0.4, "Hips": 0.6})],
                 n=10, axis=Z, e=0.92, caps=(False, True), strip=t.strip(0, 128, 128, 128), mirror=True)
    sx, sm = 0.092, 0.019
    path = [(sx, surf(z, sx, m=sm), z) for z in (1.300, 1.38, 1.44, 1.478)]
    path += [(sx, 0.028, 1.510)]
    path += [(sx, surf(z, sx, back=True, m=sm), z) for z in (1.478, 1.44, 1.38, 1.300)]
    strap = p.loft([R(c, 0.024, 0.008, torso_w) for c in path], n=4, ref=(1, 0, 0), phase=math.pi / 4,
                   strip=t.strip(128, 128, 32, 128), mirror=True)
    # --- paint
    body.shade(side_shade(0.18))
    body.vline(0.0, k=0.72)
    body.vline(0.5, k=0.72)
    body.vline(FRONT, 0.86, 1.14, k=0.78)                                 # centre seam up to the pocket
    body.vline(0.25, 0.86, 1.30, k=0.8)
    body.fill(TRIM, FRONT - 0.078, FRONT + 0.078, 1.15, 1.268, k=0.45)    # chest pocket
    body.outline(FRONT - 0.078, FRONT + 0.078, 1.15, 1.268, k=0.55)
    body.hline(1.242, FRONT - 0.078, FRONT + 0.078, k=0.55)
    body.hline(1.236, FRONT - 0.066, FRONT + 0.066, col=mul(STEEL, 0.8))  # zip
    for s in (-1, 1):                                                     # creases running to the crotch
        body.stroke(FRONT + s * 0.10, 0.99, FRONT + s * 0.02, 0.90, k=0.72, w=2.2)
        body.stroke(FRONT + s * 0.15, 1.03, FRONT + s * 0.07, 0.95, k=0.8, w=2.0)
        body.stroke(FRONT + s * 0.12, 1.13, FRONT + s * 0.04, 1.11, k=0.82, w=1.6)
        body.stroke(0.25 + s * 0.10, 1.00, 0.25 + s * 0.03, 0.93, k=0.78, w=2.0)
    hem.fill(TRIM)
    hem.hline(hem.keys[0], 0, 1, k=1.25, w=2)
    belt.fill((0.15, 0.16, 0.13))
    belt.px(FRONT, belt.keys[0], -7, 0, 14, 8, STEEL)
    belt.px(FRONT, belt.keys[0], -4, 2, 8, 4, (0.2, 0.2, 0.2))
    # legs: a 0 = outer seam, 0.5 = inseam, 0.75 = front
    leg.shade(lambda A, C: 1.0 - 0.20 * np.exp(-((A - 0.5) / 0.09) ** 2) - 0.06 * np.clip((0.5 - C) / 0.3, 0, 1))
    leg.vline(0.0, k=0.72)
    leg.vline(0.5, k=0.72)
    leg.fill(TRIM, FRONT - 0.13, FRONT + 0.13, 0.40, 0.63, k=0.38)        # knee patch
    leg.outline(FRONT - 0.13, FRONT + 0.13, 0.40, 0.63, k=0.6)
    for a0, c0, a1, c1, k in ((0.13, 0.50, 0.37, 0.50, 0.7), (0.15, 0.54, 0.35, 0.545, 0.72), (0.16, 0.465, 0.34, 0.46, 0.76),
                              (0.55, 0.245, 0.95, 0.26, 0.72), (0.05, 0.29, 0.45, 0.30, 0.76), (0.6, 0.33, 0.98, 0.345, 0.8),
                              (0.50, 0.90, 0.68, 0.84, 0.72), (0.50, 0.84, 0.64, 0.78, 0.78), (0.52, 0.76, 0.6, 0.70, 0.84),
                              (0.86, 0.66, 0.98, 0.70, 0.84), (0.62, 0.36, 0.9, 0.38, 0.84)):
        leg.stroke(a0, c0, a1, c1, k=k, w=2.0)
    leg.fill(None, 0, 1, 0.205, 0.225, k=0.7)
    strap.fill(TRIM)
    strap.fill(mul(TRIM, 1.3), 0.0, 0.06)
    strap.fill(mul(TRIM, 1.3), 0.25, 0.31)
    strap.fill(STEEL, 0, 1, 0.02, 0.055)                                  # buckles, front and back
    strap.fill(STEEL, 0, 1, strap.keys[-1] - 0.045, strap.keys[-1] - 0.015)
    t.noise(0.08, 9)
    p.mats = [material("angler_waders", image=t.image())]
    return p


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
    shaft = p.loft([R((0.093, 0.040, 0.085), 0.050, 0.056, {"LeftFoot": 0.5, "LeftLeg": 0.5}),
                    R((0.092, 0.036, 0.200), 0.056, 0.060, {"LeftLeg": 1}),
                    R((0.092, 0.035, 0.275), 0.056, 0.060, {"LeftLeg": 1})],
                   n=10, axis=Z, strip=t.strip(0, 48, 128, 40))
    p._mirror(0, 0)
    # foot: a 0.25 = top, 0.75 = underneath; keys run heel (-0.1) to toe (0.21)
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
    parts = [f(M).build(arm, coll) for f in PARTS]
    rod = build_rod(M).build(None, collection("Rod"))
    if do_export:
        os.makedirs(OUT, exist_ok=True)
        export([arm] + parts, os.path.join(OUT, "angler.glb"))
        export([rod], os.path.join(OUT, "rod.glb"))
    rod.location = (1.2, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    return arm, parts, rod


PARTS = [build_head, build_hands, build_hair, build_cap, build_flannel, build_waders, build_boots]

if __name__ == "__main__" or globals().get("RUN", False):
    main(globals().get("EXPORT", True))
