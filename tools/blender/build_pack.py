"""Builds what the pack menu lays out (scripts/ui/pack_view.gd) and exports it all to
assets/models/pack/pack.glb, one node per thing:

    PK_Tarp                 the canvas groundsheet, origin at its middle, top about z 0
    PK_Bag, PK_Flap         an old canvas rucksack (origin bottom centre) and its top
                            flap (origin on the hinge along the back of the mouth)
    PK_Stone_0..2           field stones, origin at the bottom
    PK_Stick_0..2           sticks, lying along X, origin at the middle
    PK_Log, PK_Axe, PK_Antler   lying along X, origin at the bottom middle
    PK_Junk_<kind>          tire, boot, bucket, bottle, board, cart (what PondContent calls them)

Sizes are real metres. Blender is Z up; Blender (x, y, z) arrives in Godot as (x, z, -y),
so the side facing the camera is -Y here. Textures are painted below with numpy.

    blender -b --factory-startup --python tools/blender/build_pack.py
"""
import bpy, bmesh, os, math
import numpy as np
from mathutils import Vector, Matrix, noise

ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "models", "pack", "pack.glb")
rs = np.random.RandomState(7)


# ------------------------------------------------------------ paint

def rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def value_noise(h, w, cy, cx):
    """Smooth noise that tiles, cy x cx cells, 0..1."""
    g = rs.rand(cy, cx)
    y, x = np.arange(h) * cy / h, np.arange(w) * cx / w
    y0, x0 = y.astype(int), x.astype(int)
    fy, fx = y - y0, x - x0
    fy, fx = (fy * fy * (3 - 2 * fy))[:, None], (fx * fx * (3 - 2 * fx))[None, :]
    y1, x1 = (y0 + 1) % cy, (x0 + 1) % cx
    a = g[np.ix_(y0, x0)] * (1 - fx) + g[np.ix_(y0, x1)] * fx
    b = g[np.ix_(y1, x0)] * (1 - fx) + g[np.ix_(y1, x1)] * fx
    return a * (1 - fy) + b * fy


def clouds(h, w, cells=4, octaves=4, stretch=(1, 1)):
    out, amp, tot = np.zeros((h, w)), 1.0, 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        out += amp * value_noise(h, w, min(h, c * stretch[0]), min(w, c * stretch[1]))
        tot += amp
        amp *= 0.5
    return out / tot


def shade(col, k):
    """A flat colour times a field around 1."""
    return np.clip(rgb(col)[None, None, :] * k[:, :, None], 0, 1)


def mix(a, b, m):
    b = rgb(b)[None, None, :] if isinstance(b, str) else b
    return a * (1 - m[:, :, None]) + b * m[:, :, None]


def weave(n, threads):
    t = np.arange(n) * threads * math.tau / n
    s = np.sin(t)
    return 0.5 + 0.25 * (s[:, None] * np.sign(np.sin(t / 2))[None, :] + s[None, :] * np.sign(np.cos(t / 2))[:, None])


def tex_canvas(col, worn):
    n = 512
    k = 0.86 + 0.10 * weave(n, 96) + 0.22 * (clouds(n, n, 3) - 0.5)
    t = shade(col, k)
    return mix(t, worn, np.clip((clouds(n, n, 5, 5) - 0.56) * 4.0, 0, 0.5))


def tex_leather(col):
    n = 256
    k = 0.9 + 0.35 * (clouds(n, n, 5, 5) - 0.5) + 0.12 * (value_noise(n, n, 90, 90) - 0.5)
    return mix(shade(col, k), "#8f6a48", np.clip((clouds(n, n, 6, 4) - 0.6) * 3.0, 0, 0.45))


def tex_bark():
    n = 512   # u round the log, v along it
    ridge = clouds(n, n, 4, 4, (2, 8))
    crack = np.clip((0.43 - ridge) * 9.0, 0, 1)
    t = shade("#6d5a47", 0.75 + 0.6 * ridge)
    t = mix(t, "#2d241c", crack * 0.85)
    return mix(t, "#7d8468", np.clip((clouds(n, n, 3, 5) - 0.62) * 5.0, 0, 0.6))   # lichen


def tex_stickbark():
    n = 256
    t = shade("#75604a", 0.75 + 0.5 * clouds(n, n, 3, 5, (4, 1)))
    return mix(t, "#4a3a2b", np.clip((clouds(n, n, 5, 4) - 0.55) * 4.0, 0, 0.7))


def tex_endgrain():
    n = 256
    y, x = np.mgrid[0:n, 0:n] / (n - 1.0) * 2 - 1
    wob = clouds(n, n, 3, 3) - 0.5
    r = np.hypot(x + 0.06, y - 0.04) + wob * 0.10
    ring = 0.5 + 0.5 * np.sin(r * 58.0)
    t = shade("#c2a273", 0.86 + 0.16 * ring + 0.12 * wob)
    a = np.arctan2(y, x)
    chk = np.clip(1 - np.abs(((a * 1.3 + wob * 2) % 2.1) - 1.0) * 26, 0, 1) * np.clip(r * 1.4 - 0.2, 0, 1)
    t = mix(t, "#5d452c", chk * 0.6)
    return mix(t, "#54422f", np.clip((r - 0.88) * 12, 0, 1))


def tex_stone(col, spot):
    n = 256
    t = shade(col, 0.8 + 0.4 * clouds(n, n, 3, 5))
    t = mix(t, spot, np.clip((value_noise(n, n, 60, 60) - 0.74) * 5, 0, 0.6))
    return mix(t, "#e4e0d4", np.clip((value_noise(n, n, 80, 80) - 0.84) * 6, 0, 0.6))


def tex_wood(col, dark):
    n = 256     # grain runs along v
    g = clouds(n, n, 2, 5, (1, 9))
    return mix(shade(col, 0.82 + 0.36 * g), dark, np.clip((0.4 - g) * 5, 0, 0.5))


def tex_steel():
    n = 256
    t = shade("#75787a", 0.85 + 0.3 * clouds(n, n, 3, 5))
    return mix(t, "#6b4129", np.clip((clouds(n, n, 5, 5) - 0.55) * 5, 0, 0.75))


def tex_plain(col, amt=0.3, dirt="#4b4535"):
    n = 256
    t = shade(col, 1 - amt / 2 + amt * clouds(n, n, 4, 5))
    return mix(t, dirt, np.clip((clouds(n, n, 3, 5) - 0.54) * 4, 0, 0.6))


def tex_tarp():
    h, w = 1024, 1344       # 1.0 x 1.344 m, so a pixel is about a millimetre
    th = np.arange(h)[:, None]
    tw = np.arange(w)[None, :]
    wv = 0.5 + 0.25 * (np.sin(th * 1.9) + np.sin(tw * 1.9))
    k = 0.88 + 0.07 * wv + 0.26 * (clouds(h, w, 3, 5) - 0.5)
    t = shade("#67685a", k)
    t = mix(t, "#7d7a66", np.clip((clouds(h, w, 4, 5) - 0.55) * 3, 0, 0.45))     # sun-faded
    t = mix(t, "#4c4936", np.clip((clouds(h, w, 5, 5) - 0.63) * 6, 0, 0.5))      # damp and mud
    full = lambda a: np.broadcast_to(a, (h, w))
    creases = [(tw - c + 3 * np.sin(th / 70.0)) for c in (w / 4, w / 2, 3 * w / 4)]
    creases += [(th - c + 3 * np.sin(tw / 80.0)) for c in (h / 3, 2 * h / 3)]
    for d in creases:                        # from being folded up
        d = np.abs(d)
        t = mix(t, "#a39d7c", full(np.clip(1 - d / 3.0, 0, 1) * 0.35))
        t = mix(t, "#57543f", full(np.clip(1 - np.abs(d - 6) / 5.0, 0, 1) * 0.22))
    e = np.minimum(np.minimum(th, h - 1 - th), np.minimum(tw, w - 1 - tw)).astype(float)
    t = t * (1 - 0.14 * (e < 30)[:, :, None])                                    # the turned hem
    st = (np.abs(e - 28) < 1.3) & (((th + tw) % 14) < 9)
    return mix(t, "#b9b08c", st * 0.7)


def image(name, arr):
    h, w = arr.shape[:2]
    im = bpy.data.images.new(name, w, h, alpha=False)
    px = np.ones((h, w, 4), np.float32)
    px[:, :, :3] = arr[::-1]
    im.pixels.foreach_set(px.ravel())
    im.pack()
    return im


def material(name, arr, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    t = m.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = image(name, arr)
    m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


M = {}


def make_materials():
    M["tarp"] = material("PK_tarp", tex_tarp(), 0.95)
    M["canvas"] = material("PK_canvas", tex_canvas("#7a6c4c", "#8f8365"), 0.95)
    M["inside"] = material("PK_inside", tex_canvas("#3b3526", "#453f2e"), 1.0)
    M["leather"] = material("PK_leather", tex_leather("#5f3d27"), 0.6)
    M["brass"] = material("PK_brass", tex_plain("#a98a4c", 0.3, "#5c4a2c"), 0.4, 0.6)
    M["bark"] = material("PK_bark", tex_bark(), 0.95)
    M["stick"] = material("PK_stick", tex_stickbark(), 0.95)
    M["end"] = material("PK_end", tex_endgrain(), 0.85)
    M["stone0"] = material("PK_stone0", tex_stone("#85837c", "#4c4a46"), 0.9)
    M["stone1"] = material("PK_stone1", tex_stone("#998f80", "#5e5346"), 0.9)
    M["stone2"] = material("PK_stone2", tex_stone("#6c6f70", "#3c3e40"), 0.85)
    M["hickory"] = material("PK_hickory", tex_wood("#9c7849", "#6d4c2b"), 0.55)
    M["steel"] = material("PK_steel", tex_steel(), 0.45, 0.5)
    M["edge"] = material("PK_edge", tex_plain("#b9bcbc", 0.2, "#86888a"), 0.3, 0.6)
    M["antler"] = material("PK_antler", tex_wood("#c9b48c", "#7d6444"), 0.65)
    M["rubber"] = material("PK_rubber", tex_plain("#2c2c2b", 0.4, "#544b3a"), 0.9)
    M["boot"] = material("PK_boot", tex_plain("#39442f", 0.4, "#55503c"), 0.65)
    M["sole"] = material("PK_sole", tex_plain("#6b4a2c", 0.3), 0.9)
    M["plastic"] = material("PK_plastic", tex_plain("#c9c6ba", 0.2, "#6e6a50"), 0.6)
    M["glass"] = material("PK_glass", tex_plain("#3d6134", 0.25, "#48472f"), 0.15)
    M["plank"] = material("PK_plank", tex_wood("#8b7a61", "#4a3f31"), 0.95)
    M["wire"] = material("PK_wire", tex_plain("#8d8f8c", 0.3, "#70462c"), 0.5, 0.5)


# ------------------------------------------------------------ shapes

def circle(n):
    return [math.tau * k / n for k in range(n)]


class Part:
    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []
        self.uv = self.bm.loops.layers.uv.new("UVMap")

    def slot(self, key):
        if key not in self.mats:
            self.mats.append(key)
        return self.mats.index(key)

    def face(self, vs, uvs, mat, smooth=True):
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return
        f.material_index = self.slot(mat)
        f.smooth = smooth
        for lp, uv in zip(f.loops, uvs):
            lp[self.uv].uv = uv

    def loft(self, rings, mat, us=1.0, vs=1.0, caps=(None, None), closed=True, smooth=True):
        """Skin between rings of points. mat may be a function of the ring index.
        caps: the materials of flat ends (first, last), mapped 0..1 across."""
        rings = [[Vector(p) for p in r] for r in rings]
        rows = [[self.bm.verts.new(p) for p in r] for r in rings]
        n, v = len(rows[0]), 0.0
        for i in range(len(rows) - 1):
            step = max((rings[i + 1][0] - rings[i][0]).length, 1e-5) * vs
            for j in range(n if closed else n - 1):
                k = (j + 1) % n
                u0, u1 = us * j / n, us * (j + 1) / n
                self.face((rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]),
                          ((u0, v), (u1, v), (u1, v + step), (u0, v + step)),
                          mat(i) if callable(mat) else mat, smooth)
            v += step
        for cap, ring, flip in ((caps[0], rings[0], True), (caps[1], rings[-1], False)):
            if cap is None:
                continue
            c = sum(ring, Vector()) / n
            ax = (ring[0] - c).normalized()
            ay = (ring[0] - c).cross(ring[n // 4] - c).normalized().cross(ax)
            R = max((p - c).length for p in ring)
            cv = [self.bm.verts.new(p) for p in ring]
            cu = [(0.5 + (p - c).dot(ax) / R * 0.5, 0.5 + (p - c).dot(ay) / R * 0.5) for p in ring]
            if flip:
                cv, cu = cv[::-1], cu[::-1]
            self.face(cv, cu, cap, False)

    def tube(self, pts, radii, mat, n=8, us=1.0, vs=6.0, caps=True, squash=1.0):
        pts = [Vector(p) for p in pts]
        radii = radii if isinstance(radii, (list, tuple)) else [radii] * len(pts)
        rings = []
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            a = d.cross(Vector((0, 0, 1)))
            a = a.normalized() if a.length > 1e-3 else Vector((1, 0, 0))
            b = a.cross(d).normalized()
            rings.append([p + a * math.cos(t) * radii[i] + b * math.sin(t) * radii[i] * squash for t in circle(n)])
        c = (mat if caps is True else caps) if caps else None
        self.loft(rings, mat, us, vs, (c, c))

    def box(self, lo, hi, mat, M4=None, uvk=6.0):
        lo, hi = Vector(lo), Vector(hi)
        c = [Vector((x, y, z)) for z in (lo.z, hi.z) for y in (lo.y, hi.y) for x in (lo.x, hi.x)]
        vs = [self.bm.verts.new((M4 @ p) if M4 else p) for p in c]
        for q, (a, b) in (((0, 2, 3, 1), (0, 1)), ((4, 5, 7, 6), (0, 1)), ((0, 1, 5, 4), (0, 2)),
                          ((2, 6, 7, 3), (0, 2)), ((0, 4, 6, 2), (1, 2)), ((1, 3, 7, 5), (1, 2))):
            self.face([vs[i] for i in q], [(c[i][a] * uvk, c[i][b] * uvk) for i in q], mat, False)

    def revolve(self, prof, mat, n=20, us=1.0, vs=3.0, M4=None):
        """prof: (radius, z) pairs, spun round Z."""
        M4 = M4 or Matrix()
        self.loft([[M4 @ Vector((r * math.cos(t), r * math.sin(t), z)) for t in circle(n)] for r, z in prof], mat, us, vs)

    def build(self, origin=(0, 0, 0)):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        bmesh.ops.translate(self.bm, vec=-Vector(origin), verts=self.bm.verts)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for k in self.mats:
            me.materials.append(M[k])
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def squircle(w, d, n=32, e=3.2):
    """Points round a rounded rectangle w x d."""
    out = []
    for t in circle(n):
        c, s = math.cos(t), math.sin(t)
        out.append((w / 2 * math.copysign(abs(c) ** (2 / e), c), d / 2 * math.copysign(abs(s) ** (2 / e), s)))
    return out


def pod(p, at, w, d, h, mat, seed=0):
    """A stuffed cloth pocket: a rounded block, a little lumpy, base centre at `at`."""
    rings = []
    for t, k in ((0.0, 0.001), (0.015, 0.8), (0.07, 0.95), (0.2, 1.02), (0.4, 1.05), (0.6, 1.04), (0.8, 0.97), (0.93, 0.86), (0.985, 0.66), (1.0, 0.001)):
        ring = []
        for x, y in squircle(w * k, d * k, 28):
            q = Vector((at[0] + x, at[1] + y, at[2] + h * t))
            ring.append(q + noise.noise_vector(q * 22 + Vector((seed, 0, 0))) * (0.004 if 0 < t < 1 else 0))
        rings.append(ring)
    p.loft(rings, mat, 4.0 * (w + d), 5.0)


def strap(p, pts, w, mat="leather", t=0.0035):
    """A flat strap along a path that runs in the YZ plane."""
    pts = [Vector(q) for q in pts]
    rings = []
    s = Vector((1, 0, 0))
    for i, q in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        n = d.cross(s).normalized()
        rings.append([q + s * w / 2 + n * t, q - s * w / 2 + n * t, q - s * w / 2 - n * t, q + s * w / 2 - n * t])
    p.loft(rings, mat, 0.3, 6.0, (mat, mat), smooth=False)


def buckle(p, x, y, z, w=0.034, h=0.026):
    for a, b in (((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1)), ((0, -1), (0, 1))):
        p.tube([(x + a[0] * w / 2, y, z + a[1] * h / 2), (x + b[0] * w / 2, y, z + b[1] * h / 2)], 0.0022, "brass", 6)


# ------------------------------------------------------------ the things

BW, BD, BH = 0.34, 0.19, 0.40          # the rucksack


def build_bag():
    p = Part("PK_Bag")
    prof = [(0.0, 0.001), (0.004, 0.84), (0.02, 0.97), (0.06, 1.03), (0.12, 1.06), (0.2, 1.06), (0.28, 1.02), (0.34, 0.96), (0.375, 0.93), (0.39, 0.95), (BH, 0.96)]
    rings = []
    for z, k in prof:
        ring = []
        lump = 0.006 if 0.05 < z < 0.37 else 0.0015
        for x, y in squircle(BW * k, BD * k, 40):
            q = Vector((x, y, z))
            ring.append(q + noise.noise_vector(q * 14) * lump + noise.noise_vector(q * 45) * lump * 0.3)
        rings.append(ring)
    p.loft(rings, lambda i: "leather" if i < 3 else "canvas", 3.2, 3.2)   # leather round the base
    # the mouth: a rolled rim and a dark well
    rim = [(x, y, BH) for x, y in squircle(BW * 0.96, BD * 0.96, 40)]
    p.tube(rim + [rim[0]], 0.0055, "canvas", 6, caps=False)
    p.loft([[(x * k, y * k, z) for x, y in squircle(BW * 0.94, BD * 0.94, 40)] for z, k in ((BH, 1.0), (BH - 0.05, 0.98), (BH - 0.11, 0.9), (BH - 0.12, 0.001))], "inside", 3.0, 4.0)
    # front pocket with its own flap and buckle
    fy = -BD / 2
    pod(p, (0, fy - 0.018, 0.045), 0.215, 0.075, 0.165, "canvas", 3)
    lip = [(fy + 0.004, 0.216), (fy - 0.03, 0.219), (fy - 0.056, 0.208), (fy - 0.063, 0.18), (fy - 0.063, 0.15)]
    rings = []
    for y, z in lip:
        row = []
        for x in np.linspace(-0.1125, 0.1125, 12):
            f = (x / 0.1125) ** 2
            row.append((x, y - 0.0035 * (1 - f), z - (0.008 * f if z < 0.16 else 0)))
        rings.append(row)
    p.loft(rings, "canvas", 1.2, 5.0, closed=False)
    strap(p, [(0, y - 0.006, z) for y, z in lip[1:]] + [(0, fy - 0.069, 0.115)], 0.022)
    buckle(p, 0, fy - 0.075, 0.128, 0.03, 0.024)
    # side pockets
    for s in (-1, 1):
        pod(p, (s * (BW / 2 + 0.022), 0.0, 0.05), 0.07, 0.125, 0.15, "canvas", 9 + s)
        x = s * (BW / 2 + 0.058)
        p.box((x - 0.003, -0.011, 0.11), (x + 0.003, 0.011, 0.195), "leather")
    # the buckles the flap's straps come down to
    for x in (-0.085, 0.085):
        strap(p, [(x, fy - 0.010, 0.30), (x, fy - 0.011, 0.265), (x, fy - 0.011, 0.235)], 0.022)
        buckle(p, x, fy - 0.017, 0.29)
    # shoulder straps and the carry loop, behind
    for x in (-0.075, 0.075):
        strap(p, [(x, BD / 2 - 0.004, 0.36), (x * 1.1, BD / 2 + 0.05, 0.31), (x * 1.2, BD / 2 + 0.065, 0.2), (x * 1.3, BD / 2 + 0.045, 0.1), (x * 1.35, BD / 2, 0.04)], 0.042, t=0.005)
    b = BD / 2
    p.tube([(-0.03, b + 0.002, BH - 0.02), (-0.028, b + 0.022, BH + 0.018), (0, b + 0.03, BH + 0.03), (0.028, b + 0.022, BH + 0.018), (0.03, b + 0.002, BH - 0.02)], 0.006, "leather", 8)
    return p.build()


def build_flap():
    """Over the mouth and down the front. Hinge: along x at the back of the mouth."""
    p = Part("PK_Flap")
    hy = BD / 2 * 0.94
    prof = [(hy, BH), (hy - 0.03, BH + 0.02), (0.0, BH + 0.03), (-hy + 0.02, BH + 0.02), (-hy - 0.016, BH - 0.006), (-hy - 0.026, BH - 0.045), (-hy - 0.026, BH - 0.1)]
    last = len(prof) - 1
    for off, mat in ((0.0, "canvas"), (-0.004, "inside")):
        rings = []
        for i, (y, z) in enumerate(prof):
            w = BW * 0.5 * (0.94 + 0.05 * min(i, 3) / 3)
            row = []
            for x in np.linspace(-1, 1, 18):
                droop = 0.016 * abs(x) ** 4 * (1 if i < 5 else 0.4) + (0.018 * x * x if i == last else 0)
                q = Vector((x * w, y - (off if i > 3 else 0), z - droop + (off if i <= 3 else 0)))
                row.append(q + noise.noise_vector(Vector((x * w, y, z)) * 16) * 0.003)
            rings.append(row)
        p.loft(rings, mat, 1.6, 4.5, closed=False)
    for x in (-0.085, 0.085):
        strap(p, [(x, y - (0.006 if i > 2 else 0), z + (0.006 if i <= 2 else 0)) for i, (y, z) in enumerate(prof) if i >= 2] + [(x, -hy - 0.032, BH - 0.155)], 0.022)
    return p.build(origin=(0, hy, BH))


def build_tarp():
    p = Part("PK_Tarp")
    W, D, nx, ny = 1.344, 1.0, 72, 54
    rows = []
    for j in range(ny + 1):
        row = []
        for i in range(nx + 1):
            u, v = i / nx, j / ny
            x, y = (u - 0.5) * W, (v - 0.5) * D
            q = Vector((x * 3.1, y * 3.1, 2.0))
            z = 0.007 * noise.noise(q) + 0.0035 * noise.noise(q * 3.3)
            for c in (0.25, 0.5, 0.75):
                z += 0.004 * math.exp(-((u - c) * W / 0.012) ** 2)
            for c in (1 / 3, 2 / 3):
                z += 0.004 * math.exp(-((v - c) * D / 0.012) ** 2)
            e = min(u * W, (1 - u) * W, v * D, (1 - v) * D)
            z += 0.012 * math.exp(-e / 0.03) * max(0.0, noise.noise(Vector((x * 6, y * 6, 9))) + 0.25)
            wob = 0.008 * math.exp(-e / 0.05)
            row.append((p.bm.verts.new((x + wob * noise.noise(Vector((y * 9, 1, 0))), y + wob * noise.noise(Vector((x * 9, 2, 0))), z - 0.004)), (u, v)))
        rows.append(row)
    for j in range(ny):
        for i in range(nx):
            q = (rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i])
            p.face([a[0] for a in q], [a[1] for a in q], "tarp")
    for gx in (-1, -0.34, 0.34, 1):          # brass eyelets round the hem
        for gy in (-1, 0, 1):
            if abs(gx) < 1 and gy == 0:
                continue
            c = Vector((gx * (W / 2 - 0.017), gy * (D / 2 - 0.017), 0.004))
            ring = [c + Vector((math.cos(t), math.sin(t), 0)) * 0.009 for t in circle(16)]
            p.tube(ring + [ring[0]], 0.0028, "brass", 6, caps=False)
            p.revolve([(0.0075, 0.0), (0.0001, 0.0005)], "inside", 12, M4=Matrix.Translation(c))
    ob = p.build()
    if sum(q.normal.z for q in ob.data.polygons[:nx * ny]) < 0:
        ob.data.flip_normals()
    return ob


def build_stone(i):
    p = Part("PK_Stone_%d" % i)
    size = [(0.052, 0.040, 0.028), (0.044, 0.038, 0.032), (0.058, 0.036, 0.024)][i]
    bmesh.ops.create_icosphere(p.bm, subdivisions=3, radius=1.0)
    s = p.slot("stone%d" % i)
    flats = [Vector((math.sin(k * 2.4 + i), math.cos(k * 1.7 + i * 2), math.sin(k * 3.1 + i * 5))).normalized() for k in range(5)]
    for v in p.bm.verts:
        d = v.co.normalized()
        r = 1.0 + 0.30 * noise.noise(d * 1.4 + Vector((i * 7, 0, 0))) + 0.06 * noise.noise(d * 4.5)
        for a in flats:                       # worn flats where it broke
            r = min(r, 0.86 / max(d.dot(a), 0.2))
        v.co = Vector((d.x * r * size[0], d.y * r * size[1], d.z * r * size[2]))
    p.bm.normal_update()
    lo = min(v.co.z for v in p.bm.verts)
    for f in p.bm.faces:
        f.material_index, f.smooth = s, True
        ax = max(range(3), key=lambda k: abs(f.normal[k]))
        a, b = [k for k in range(3) if k != ax]
        for lp in f.loops:
            lp[p.uv].uv = (lp.vert.co[a] * 9, lp.vert.co[b] * 9)
    return p.build(origin=(0, 0, lo))


def build_stick(i):
    p = Part("PK_Stick_%d" % i)
    L, r, n = (0.36, 0.40, 0.32)[i], (0.0085, 0.007, 0.0095)[i], 12
    pts = [Vector((-L / 2 + L * k / (n - 1), 0.022 * noise.noise(Vector((k * 0.55, i * 3.7 + 0.5, 0))), 0.013 * noise.noise(Vector((k * 0.6, i * 3.7 + 0.5, 5))))) for k in range(n)]
    p.tube(pts, [r * (1.05 - 0.4 * k / 11) * (1.18 if k in (4, 8) else 1.0) for k in range(n)], "stick", 8, vs=5, caps="end")
    for k, s in ((4, 1), (8, -1)):            # snapped-off twigs
        if i == 2 and k == 8:
            continue
        a = pts[k]
        p.tube([a, a + Vector((0.014, s * 0.014, 0.004)), a + Vector((0.032 + 0.016 * i, s * (0.028 + 0.01 * i), 0.006))], [r * 0.6, r * 0.45, r * 0.3], "stick", 6, vs=5, caps="end")
    return p.build()


def build_log():
    p = Part("PK_Log")
    L, R = 0.36, 0.048
    rings = []
    for k in range(14):
        x = -L / 2 + L * k / 13
        ring = []
        for t in circle(22):
            y, z = math.cos(t), math.sin(t)
            r = R * (1 + 0.07 * noise.noise(Vector((x * 5, y * 1.5, z * 1.5))) + 0.05 * noise.noise(Vector((x * 14, y * 6, z * 6))))
            ring.append((x, y * r, R + z * r))
        rings.append(ring)
    p.loft(rings, "bark", 1.0, 3.0, ("end", "end"))
    p.tube([(0.06, -0.02, R + 0.03), (0.07, -0.034, R + 0.052), (0.074, -0.04, R + 0.062)], [0.015, 0.012, 0.011], "bark", 10, caps="end")
    return p.build()


def build_axe():
    """A felling axe lying on its side: handle along X, head at +X, bit toward -Y."""
    p = Part("PK_Axe")
    z = 0.016
    pts, rad = [], []
    for k in range(18):
        t = k / 17
        pts.append((-0.29 + 0.575 * t, 0.012 * math.sin(t * math.pi * 1.6 + 0.4) - (0.020 * (1 - t / 0.14) if t < 0.14 else 0), z))
        rad.append(0.0155 + (0.007 * (1 - t / 0.12) if t < 0.12 else 0) + 0.002 * t)
    p.tube(pts, rad, "hickory", 12, vs=4, squash=0.68)
    hx, hy = pts[-1][0] - 0.03, pts[-1][1]
    # the head: from the poll (+Y) through the eye to the flared bit (-Y)
    prof = [(0.046, 0.023, 0.0125), (0.040, 0.026, 0.0145), (0.012, 0.027, 0.0165), (-0.018, 0.026, 0.0155), (-0.045, 0.030, 0.0100), (-0.075, 0.040, 0.0058), (-0.094, 0.049, 0.0032)]
    shape = ((-1, -0.8), (-0.8, -1), (0, -1), (0.8, -1), (1, -0.8), (1, 0.8), (0.8, 1), (0, 1), (-0.8, 1), (-1, 0.8))
    rings = [[(hx + sx * hw, hy + y, z + sz * ht) for sx, sz in shape] for y, hw, ht in prof]
    p.loft(rings, "steel", 0.8, 5.0, ("steel", None))
    tip = [(hx + (x - hx) * 1.06, hy - 0.112 + 0.012 * ((x - hx) / 0.05) ** 2, z + (q - z) * 0.08) for x, _, q in rings[-1]]
    p.loft([rings[-1], tip], "edge", 0.8, 5.0, (None, "edge"))
    return p.build()


def build_antler():
    p = Part("PK_Antler")
    n = 14
    beam = [Vector((-0.15 + 0.30 * t, 0.085 * math.sin(t * 2.5) - 0.04, 0.014 + 0.05 * math.sin(t * 2.2))) for t in (k / (n - 1) for k in range(n))]
    p.tube(beam, [0.016 if k == 0 else 0.0125 * (1 - 0.72 * k / (n - 1)) for k in range(n)], "antler", 9, vs=4)
    for k, d, L in ((2, (0.35, -0.75, 0.45), 0.06), (5, (0.25, 0.5, 0.9), 0.10), (8, (0.35, 0.45, 0.85), 0.085), (11, (0.5, 0.35, 0.75), 0.05)):
        a, d = beam[k], Vector(d).normalized()
        p.tube([a + d * L * t + Vector((0.16 * L, 0, 0)) * t * t for t in (0, 0.35, 0.7, 1.0)], [0.0085, 0.0068, 0.0042, 0.0012], "antler", 8, vs=4)
    return p.build()


def build_junk(kind):
    p = Part("PK_Junk_" + kind)
    T, R = Matrix.Translation, Matrix.Rotation
    if kind == "tire":
        r = 0.27
        prof = [(r - 0.085, -0.05), (r - 0.06, -0.07), (r - 0.01, -0.075), (r + 0.045, -0.066), (r + 0.058, -0.05), (r + 0.058, 0.05), (r + 0.045, 0.066), (r - 0.01, 0.075), (r - 0.06, 0.07), (r - 0.085, 0.05), (r - 0.07, 0.04), (r + 0.03, 0.04), (r + 0.03, -0.04), (r - 0.07, -0.04), (r - 0.085, -0.05)]
        p.revolve(prof, "rubber", 40, 5.0, 4.0, T((0, 0, 0.078)))
        for a in circle(40):
            for s in (-1, 1):
                p.box((-0.004, -0.013, -0.019), (0.006, 0.013, 0.019), "rubber", R(a + s * 0.02, 4, "Z") @ T((r + 0.058, 0, 0.078 + s * 0.027)) @ R(s * 0.5, 4, "X"))
    elif kind == "boot":       # an old rubber boot
        rings = []
        for x, z, w, d, tilt in ((0.0, 0.30, 0.115, 0.125, 0), (0.0, 0.29, 0.12, 0.13, 0), (0.0, 0.2, 0.105, 0.115, 0.05), (0.002, 0.13, 0.095, 0.105, 0.2), (0.015, 0.09, 0.098, 0.125, 0.5), (0.05, 0.062, 0.098, 0.12, 1.0), (0.10, 0.048, 0.1, 0.085, 1.4), (0.15, 0.04, 0.092, 0.066, 1.55), (0.178, 0.034, 0.05, 0.04, 1.57), (0.184, 0.032, 0.001, 0.001, 1.57)):
            m = T((x - 0.06, 0, z)) @ R(-tilt, 4, "Y")
            rings.append([m @ Vector((b, a, 0)) for a, b in squircle(w, d, 20, 2.3)])
        p.loft(rings, "boot", 1.5, 4.0)
        p.loft([[(b * 0.96 - 0.06, a * 0.96, z) for a, b in squircle(0.115, 0.125, 20, 2.3)] for z in (0.30, 0.2)], "inside", 1, 3, (None, "inside"))
        sole = [(0.1225 * math.cos(t), 0.048 * math.sin(t) * (1 + 0.12 * math.cos(t))) for t in circle(24)]
        p.loft([[(x, y, z) for x, y in sole] for z in (0.0, 0.02)], "sole", 2, 4, ("sole", "sole"))
        p.box((-0.12, -0.04, 0.0), (-0.045, 0.04, 0.026), "sole")
    elif kind == "bucket":
        p.revolve([(0.0001, 0.004), (0.118, 0.0), (0.12, 0.005), (0.147, 0.30), (0.156, 0.30), (0.156, 0.318), (0.145, 0.32), (0.116, 0.012), (0.0001, 0.011)], "plastic", 28, 3.0, 2.0)
        p.revolve([(0.14, 0.262), (0.154, 0.262), (0.154, 0.27), (0.14, 0.27)], "plastic", 28, 3.0, 2.0)
        p.tube([(0.157 * math.cos(t), -0.15 * math.sin(t), 0.288 - 0.11 * math.sin(t)) for t in (math.pi * k / 14 for k in range(15))], 0.0028, "wire", 6)
    elif kind == "bottle":
        p.revolve([(0.0001, 0.004), (0.028, 0.0), (0.0315, 0.006), (0.0315, 0.135), (0.027, 0.16), (0.0145, 0.185), (0.0128, 0.215), (0.0155, 0.217), (0.0155, 0.228), (0.011, 0.23), (0.0095, 0.2), (0.0001, 0.19)], "glass", 20, 1.0, 4.0,
                  T((-0.115, 0, 0.0315)) @ R(math.pi / 2, 4, "Y"))
    elif kind == "board":
        n = 14
        rings = []
        for k in range(n):
            x = -0.36 + 0.72 * k / (n - 1)
            z = 0.012 * math.cos(x * 4) - 0.006
            jag = 0.018 * noise.noise(Vector((k * 3.3, 1, 1))) if k in (0, n - 1) else 0
            rings.append([(x + jag, -0.068, z), (x - jag, 0.068, z + 0.002), (x - jag, 0.068, z + 0.024), (x + jag, -0.068, z + 0.022)])
        p.loft(rings, "plank", 0.6, 1.4, ("plank", "plank"), smooth=False)
        for x, y in ((-0.29, -0.03), (-0.285, 0.035), (0.30, 0.0)):
            p.tube([(x, y, 0.02), (x + 0.004, y, 0.052), (x + 0.02, y + 0.004, 0.066)], 0.0024, "steel", 6)
    elif kind == "cart":
        def bar(a, b, r=0.004):
            p.tube([a, b], r, "wire", 5, caps=False)

        def corner(sx, sy, top):       # the basket: longer and wider at the rim
            return Vector((sx * (0.40 if top else 0.33) + (0.02 if top else 0), sy * (0.25 if top else 0.19), 0.88 if top else 0.50))
        ring = ((-1, -1), (1, -1), (1, 1), (-1, 1))
        lo, hi = [corner(*c, 0) for c in ring], [corner(*c, 1) for c in ring]
        for i in range(4):
            j = (i + 1) % 4
            for k in range(7):
                bar(lo[i].lerp(hi[i], k / 6), lo[j].lerp(hi[j], k / 6), 0.007 if k in (0, 6) else 0.0035)
            m = 12 if i % 2 == 0 else 8
            for k in range(m + 1):
                bar(lo[i].lerp(lo[j], k / m), hi[i].lerp(hi[j], k / m), 0.0035)
        for k in range(9):
            bar(lo[0].lerp(lo[1], k / 8), lo[3].lerp(lo[2], k / 8))
        for y in (-0.2, 0.2):
            p.tube([(-0.40, y * 1.2, 0.98), (-0.36, y, 0.50), (-0.34, y, 0.16), (-0.28, y, 0.13), (0.34, y, 0.13)], 0.011, "wire", 8)
            bar((0.30, y, 0.13), (0.30, y, 0.50), 0.010)
            for x in (-0.30, 0.31):
                p.revolve([(0.012, -0.014), (0.055, -0.014), (0.06, 0), (0.055, 0.014), (0.012, 0.014), (0.012, -0.014)], "rubber", 16, M4=T((x, y, 0.06)) @ R(math.pi / 2, 4, "X"))
                bar((x, y - 0.02, 0.06), (x, y - 0.02, 0.13), 0.006)
                bar((x, y + 0.02, 0.06), (x, y + 0.02, 0.13), 0.006)
        p.tube([(-0.40, -0.24, 0.98), (-0.40, 0.24, 0.98)], 0.016, "rubber", 10)
    return p.build()


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    make_materials()
    obs = [build_tarp(), build_bag(), build_flap(), build_log(), build_axe(), build_antler()]
    obs += [build_stone(i) for i in range(3)] + [build_stick(i) for i in range(3)]
    obs += [build_junk(k) for k in ("tire", "boot", "bucket", "bottle", "board", "cart")]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
        print("%-18s %6d tris" % (ob.name, sum(len(q.vertices) - 2 for q in ob.data.polygons)))
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB", export_apply=True, export_yup=True, export_image_format="JPEG")
    print("exported", OUT, os.path.getsize(OUT) // 1024, "KB")


if globals().get("RUN", True):      # (build_wear.py borrows the paint and shapes)
    main()
