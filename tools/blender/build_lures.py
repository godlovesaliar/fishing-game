"""Builds every lure and bait model (and the crayfish) and exports one .glb per item to
assets/models/items/lures/<id>.glb (<id> = the .tres name in data/lures).

    python build_lures.py                 # everything (with `pip install bpy`)
    python build_lures.py texas_worm ...  # a few
or in Blender: exec(open(".../build_lures.py").read(), {"RUN": True, "ONLY": ["texas_worm"]})

Models are about one unit long, centred, nose and line tie toward +X, back up. The game
(scripts/iso/side_lure.gd) looks for these nodes:
    Body    everything stiff: hard baits, jig heads, wire, hooks
    Soft    everything that bends: worms, skirts, hair, legs. Bent along X in a shader,
            so it only needs to be modelled straight.
    Blade*  a spinner blade, its origin on the wire it turns round (its long way is X)
    Tie     an empty where the line is tied on
    Spine   an empty at the height of the line the Soft part bends along
Shiners and mumpers are fish: build_fish.py makes those.
"""
import bpy, bmesh, math, os, sys
import numpy as np

ROOT = globals().get("ROOT") or (os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
                                 if "__file__" in globals() else r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "items")
TAU = 2 * math.pi
UP, SIDE, FWD = np.array((0, 0, 1.0)), np.array((0, 1.0, 0)), np.array((1.0, 0, 0))

STEEL, DARK_STEEL = (0.70, 0.71, 0.73), (0.20, 0.20, 0.22)
GOLD, BRASS = (0.88, 0.68, 0.24), (0.76, 0.58, 0.24)
BLACK, WHITE = (0.06, 0.06, 0.07), (0.94, 0.94, 0.91)
RED = (0.80, 0.12, 0.10)
PUMPKIN = (0.31, 0.33, 0.15)
CHART = (0.72, 0.88, 0.18)
ITEMS = {}
ROUGH = {"gloss": 0.22, "metal": 0.18, "soft": 0.34, "matte": 0.92}


def item(name, size=256, cat="lures"):
    def deco(fn):
        ITEMS[name] = (cat, fn, size)
        return fn
    return deco


# ---------------------------------------------------------------- paint

def ss(a, b, x):
    t = np.clip((np.asarray(x, dtype=float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, m):
    m = np.asarray(m, dtype=float)[..., None]
    return np.asarray(a, dtype=float) * (1 - m) + np.asarray(b, dtype=float) * m


def flat(col):
    return lambda A, C: np.broadcast_to(np.array(col, dtype=float), A.shape + (3,)).copy()


def fuzz(shape, cell, seed):
    """Smooth noise, 0..1, about `cell` pixels to a lump."""
    h, w = shape
    rng = np.random.default_rng(seed)
    gh, gw = max(2, int(h / cell) + 2), max(2, int(w / cell) + 2)
    g = rng.random((gh, gw))
    g[:, -1] = g[:, 0]
    y, x = np.linspace(0, gh - 1.001, h), np.linspace(0, gw - 1.001, w)
    yi, xi = y.astype(int), x.astype(int)
    fy, fx = ss(0, 1, y - yi)[:, None], ss(0, 1, x - xi)[None, :]
    a, b = g[yi][:, xi], g[yi][:, xi + 1]
    c, d = g[yi + 1][:, xi], g[yi + 1][:, xi + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def flakes(img, col, count, seed, r=1.0):
    """Glitter and pepper moulded into the plastic."""
    rng = np.random.default_rng(seed)
    h, w = img.shape[:2]
    for _ in range(count):
        y, x = rng.integers(0, h), rng.integers(0, w)
        k = int(max(1, round(r * (0.6 + rng.random()))))
        img[y:y + k, x:x + k] = np.array(col) * (0.75 + 0.5 * rng.random())
    return img


def metal(col, waves=0.0):
    """Polished metal: the sky, the dark bank and the bottom, painted as its shine."""
    def fn(A, C):
        v = np.cos(TAU * A)
        k = 0.78 + 0.30 * ss(0.1, 0.9, v) - 0.26 * ss(0.05, -0.35, v) + 0.24 * ss(-0.45, -1.0, v)
        if waves:
            k = k + 0.13 * np.cos(C * waves) + 0.10 * np.cos(A * TAU * 2 + C * waves * 0.5)
        return np.clip(np.array(col) * k[..., None], 0, 1)
    return fn


def hair(cols, seed=1, dark=0.45):
    """Streaks along the strand; cols run from the root (c 0) to the tip."""
    def fn(A, C):
        rng = np.random.default_rng(seed)
        img = np.zeros(A.shape + (3,))
        n = len(cols) - 1
        for k in range(3):
            img[..., k] = np.interp(C * n, range(n + 1), [c[k] for c in cols]) if n else cols[0][k]
        return np.clip(img * (1 - dark / 2 + dark * rng.random((1, A.shape[1], 1))), 0, 1)
    return fn


# ---------------------------------------------------------------- mesh

class Lure:
    def __init__(self, name, size):
        self.name, self.n = name, size
        self.tex = np.full((size, size, 3), 0.5)
        self.x = self.y = self.row = 0
        self.parts = {}
        self.pivot = {}
        self.tie = (0.5, 0, 0)
        self.spine = 0.0           # height of the Soft part's middle line
        self.foot = None           # stand the model on this height instead of centring it

    def tile(self, w, h, paint, seed=None):
        """A patch of the texture. paint(A, C): A runs round (0 the back, 0.5 the belly), C along."""
        if self.x + w > self.n:
            self.x, self.y, self.row = 0, self.y + self.row, 0
        assert self.y + h <= self.n, self.name + ": texture is full"
        x, y = self.x, self.y
        self.x += w
        self.row = max(self.row, h)
        A, C = np.meshgrid((np.arange(w) - 1) / (w - 3), (np.arange(h) - 1) / (h - 3))
        self.tex[y:y + h, x:x + w] = np.clip(paint(A, C), 0, 1)
        n = self.n
        return lambda a, c: ((x + 1.5 + a * (w - 3)) / n, (y + 1.5 + c * (h - 3)) / n)

    def add(self, part, mat, verts, faces, uvs):
        P = self.parts.setdefault(part, {"v": [], "f": [], "uv": [], "m": []})
        o = len(P["v"])
        P["v"].extend(tuple(map(float, v)) for v in verts)
        P["f"].extend(tuple(i + o for i in f) for f in faces)
        P["uv"].extend(uvs)
        P["m"].extend([mat] * len(faces))

    def loft(self, path, radii, uv, n=18, part="Body", mat="gloss", up=UP, axis=None, e=1.0):
        """A tube along `path`; radii: r or (up, side) at each point. uv: a tile."""
        path = np.asarray(path, dtype=float)
        m = len(path)
        d = np.gradient(path, axis=0)
        seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
        cs = seg / max(seg[-1], 1e-9)
        verts, faces, uvs = [], [], []
        for i in range(m):
            t = np.asarray(axis, dtype=float) if axis is not None else d[i] / max(np.linalg.norm(d[i]), 1e-9)
            u = np.asarray(up, dtype=float) - t * np.dot(up, t)
            u /= max(np.linalg.norm(u), 1e-9)
            s = np.cross(t, u)
            r = radii[i]
            ru, rs = r if isinstance(r, (tuple, list)) else (r, r)
            for j in range(n):
                a = TAU * j / n
                ca, sa = math.cos(a), math.sin(a)
                ca, sa = math.copysign(abs(ca) ** e, ca), math.copysign(abs(sa) ** e, sa)
                verts.append(path[i] + u * ru * ca + s * rs * sa)
        for i in range(m - 1):
            for j in range(n):
                k = (j + 1) % n
                faces.append((i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j))
                a0, a1 = j / n, (j + 1) / n
                uvs.append([uv(a0, cs[i]), uv(a1, cs[i]), uv(a1, cs[i + 1]), uv(a0, cs[i + 1])])
        for i, c in ((0, 0.0), (m - 1, 1.0)):
            faces.append(tuple(i * n + j for j in range(n)))
            uvs.append([uv(j / n, c) for j in range(n)])
        self.add(part, mat, verts, faces, uvs)

    def body(self, prof, uv, n=28, part="Body", mat="gloss", steps=40, e=1.0):
        """A moulded body along X from smooth profile points (x, up, side[, centre z])."""
        P = np.array([tuple(p) + (0.0,) * (4 - len(p)) for p in prof], dtype=float)
        t = np.linspace(0, len(P) - 1, steps)
        Q = np.array([cat(P, s) for s in t])
        self.loft(np.c_[Q[:, 0], np.zeros(steps), Q[:, 3]], [(max(q[1], 1e-4), max(q[2], 1e-4)) for q in Q], uv, n, part, mat, axis=FWD, e=e)

    def ball(self, c, r, uv, part="Body", mat="gloss", n=16, squash=(1, 1, 1)):
        th = np.linspace(0, math.pi, 11)
        self.loft([(c[0] - r * squash[0] * math.cos(t), c[1], c[2]) for t in th],
                  [(max(1e-4, r * squash[2] * math.sin(t)), max(1e-4, r * squash[1] * math.sin(t))) for t in th], uv, n, part, mat, axis=FWD)

    def sheet(self, fn, uv, nu=20, nv=10, thick=0.008, part="Body", mat="metal"):
        """A thin plate: fn(u, v) is its middle, u along 0..1, v across 0..1."""
        U, V = np.linspace(0, 1, nu + 1), np.linspace(0, 1, nv + 1)
        e = 1e-3
        verts, faces, uvs = [], [], []
        for side in (1, -1):
            for u in U:
                for v in V:
                    p = np.array(fn(u, v), dtype=float)
                    uc, vc = np.clip(u, 0.02, 0.98), np.clip(v, 0.02, 0.98)
                    q = np.cross(np.array(fn(uc + e, vc)) - np.array(fn(uc - e, vc)), np.array(fn(uc, vc + e)) - np.array(fn(uc, vc - e)))
                    edge = min(1.0, 5 * min(u, 1 - u, v, 1 - v)) * 0.7 + 0.3
                    verts.append(p + q / max(np.linalg.norm(q), 1e-12) * thick / 2 * side * edge)
        w, half = nv + 1, (nu + 1) * (nv + 1)
        for s in (0, 1):
            for i in range(nu):
                for j in range(nv):
                    k = s * half + i * w + j
                    faces.append((k, k + 1, k + w + 1, k + w))
                    uvs.append([uv(V[j], U[i]), uv(V[j + 1], U[i]), uv(V[j + 1], U[i + 1]), uv(V[j], U[i + 1])])
        rim = [i * w for i in range(nu)] + [nu * w + j for j in range(nv)] + [i * w + nv for i in range(nu, 0, -1)] + [j for j in range(nv, 0, -1)]
        for a, b in zip(rim, rim[1:] + rim[:1]):
            faces.append((a, b, b + half, a + half))
            uvs.append([uv(0.02, 0.5)] * 4)
        self.add(part, mat, verts, faces, uvs)

    # -- tackle
    def wire(self, pts, r, uv, part="Body", n=8, smooth=0, mat="metal"):
        pts = np.asarray(pts, dtype=float)
        if smooth:
            pts = np.array([cat(pts, s) for s in np.linspace(0, len(pts) - 1, smooth)])
        t = pts[-1] - pts[0]
        up = SIDE if np.ptp(pts[:, 1]) < 1e-6 else (UP if np.ptp(pts[:, 2]) < 1e-6 else (0.31, 0.42, 0.85))
        self.loft(pts, [r] * len(pts), uv, n, part, mat, up=up)

    def ring(self, c, r, w, uv, normal="y", part="Body"):
        a = np.linspace(0, TAU, 17)
        o, z = np.cos(a) * r, np.sin(a) * r
        q = {"y": np.c_[o, o * 0, z], "z": np.c_[o, z, o * 0], "x": np.c_[o * 0, o, z]}[normal]
        self.wire(q + np.asarray(c), w, uv, part)

    def hook(self, eye, shank, gap, uv, M=None, w=None, part="Body", eye_r=None, bend=1.0):
        """A round-bend hook: the eye at `eye`, the shank running back along -X, the point
        coming up under it. M turns it about the eye."""
        w = w or gap * 0.085
        r = gap / 2
        pts = [(-shank * t, 0, 0) for t in np.linspace(0, 1, 5)]
        for t in np.linspace(0, math.pi * 1.04, 15)[1:]:
            pts.append((-shank - math.sin(t) * r * bend, 0, -r + math.cos(t) * r))
        x, _, z = pts[-1]
        L = gap * 0.55
        pts += [(x + L * 0.5, 0, z + L * 0.05), (x + L, 0, z + L * 0.13)]
        rad = [w] * (len(pts) - 2) + [w * 1.0, w * 0.12]
        M = np.eye(3) if M is None else M
        q = np.array(pts) @ M.T + np.asarray(eye)
        self.loft(q, rad, uv, 8, part, "metal", up=M @ SIDE)
        b = np.array([(x + L * 0.42, 0, z + L * 0.05), (x + L * 0.25, 0, z + L * 0.30)]) @ M.T + np.asarray(eye)     # the barb
        self.loft(b, [w * 0.7, w * 0.1], uv, 6, part, "metal", up=M @ SIDE)
        er = eye_r or w * 2.3
        a = np.linspace(0, TAU, 13)
        e = np.c_[er + np.cos(a) * er, np.sin(a) * er, a * 0] @ M.T + np.asarray(eye)
        self.loft(e, [w * 0.8] * 13, uv, 6, part, "metal", up=M @ UP)

    def treble(self, eye, s, uv, down=True, part="Body"):
        """Three hooks back to back on a split ring. down: hanging, else trailing."""
        base = roty(-90) if down else np.eye(3)
        self.ring(np.asarray(eye), s * 0.22, s * 0.045, uv, "y")
        at = np.asarray(eye) + base @ np.array((-s * 0.40, 0, 0))
        for k in range(3):
            self.hook(at, s * 0.75, s * 0.62, uv, M=base @ rotx(k * 120 + 60), part=part, w=s * 0.05)

    def eye(self, x, y, z, r, col=(0.96, 0.84, 0.25), out=0.45):
        """A stuck-on 3D eye on both sides."""
        def paint(A, C):
            d = np.hypot(A - 0.5, C - 0.5)
            img = mix(np.array(col) * 1.05, np.array(col) * 0.65, ss(0.2, 0.5, d))
            img = mix(img, BLACK, ss(0.27, 0.23, d) + ss(0.45, 0.49, d))
            return mix(img, (1, 1, 1), ss(0.075, 0.045, np.hypot(A - 0.40, C - 0.60)))
        uv = self.tile(24, 24, paint)
        for s in (-1, 1):
            verts, faces, uvs = [], [], []
            R, N = 6, 18
            for i in range(R + 1):
                q = i / R
                for j in range(N):
                    a = TAU * j / N
                    verts.append((x + r * q * math.cos(a), s * (y + r * out * (math.sqrt(max(0, 1 - q * q)) - 0.25)), z + r * q * math.sin(a)))
            def puv(i, j):
                q, a = i / R * 0.5, TAU * j / N
                return uv(0.5 + q * math.cos(a), 0.5 + q * math.sin(a))
            for i in range(R):
                for j in range(N):
                    k = (j + 1) % N
                    faces.append((i * N + j, i * N + k, (i + 1) * N + k, (i + 1) * N + j))
                    uvs.append([puv(i, j), puv(i, j + 1), puv(i + 1, j + 1), puv(i + 1, j)])
            faces.append(tuple(R * N + j for j in range(N)))
            uvs.append([uv(0.5, 0.98)] * N)
            self.add("Body", "gloss", verts, faces, uvs)

    def strands(self, root, r0, x1, spread, uvs, count, w, seed, part="Soft", flat_=0.35, mat="matte", curve=1.0, short=0.25, droop=0.0, tip=0.25, up=1.0):
        """A tuft: strands leave a ring of radius r0 round `root` and run back to x1, flaring
        out to `spread`."""
        rng = np.random.default_rng(seed)
        root = np.asarray(root, dtype=float)
        for i in range(count):
            a = TAU * (i + rng.random() * 0.8) / count
            lay = rng.random() ** 0.6
            o = np.array((0, math.cos(a), math.sin(a) * up))
            end = root[0] + (x1 - root[0]) * (1 - short * rng.random())
            fl = spread * (0.35 + 0.65 * lay) * (0.85 + 0.3 * rng.random())
            k = rng.random() * TAU
            pts, rad = [], []
            for t in np.linspace(0, 1, 11):
                out = r0 * lay + (fl - r0 * lay) * (math.sin(t * math.pi * 0.62 * curve) if curve > 0 else t)
                wob = 0.012 * math.sin(t * 7 + k) * t
                pts.append((root[0] + (end - root[0]) * t, root[1] + o[1] * out + wob, root[2] + o[2] * out + wob - droop * t * t))
                rr = w * (0.75 + 0.25 * math.sin(math.pi * t)) * (1 - (1 - tip) * t ** 3)
                rad.append((rr * flat_, rr))
            self.loft(pts, rad, uvs[i % len(uvs)], 6, part, mat, up=o)

    # -- out
    def save(self, cat):
        """Centres everything together and writes the .glb."""
        allv = np.array([v for P in self.parts.values() for v in P["v"]])
        c = (allv.min(0) + allv.max(0)) / 2
        if self.foot is not None:
            c[2] = self.foot
        img = bpy.data.images.new("tex", self.n, self.n, alpha=False)
        px = np.ones((self.n, self.n, 4), dtype=np.float32)
        px[..., :3] = self.tex
        img.pixels.foreach_set(px.ravel())
        img.update()
        img.pack()
        mats = {}
        obs = []
        for name, P in self.parts.items():
            pv = np.asarray(self.pivot.get(name, c), dtype=float)
            me = bpy.data.meshes.new(name)
            me.from_pydata([tuple(np.array(v) - pv) for v in P["v"]], [], P["f"])
            used = sorted(set(P["m"]))
            for m in used:
                if m not in mats:
                    mats[m] = make_material(m, img)
                me.materials.append(mats[m])
            me.polygons.foreach_set("material_index", [used.index(m) for m in P["m"]])
            me.polygons.foreach_set("use_smooth", [True] * len(P["f"]))
            lay = me.uv_layers.new(name="UVMap")
            lay.data.foreach_set("uv", np.array([q for f in P["uv"] for q in f], dtype=np.float32).ravel())
            bm = bmesh.new()
            bm.from_mesh(me)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.to_mesh(me)
            bm.free()
            ob = bpy.data.objects.new(name, me)
            ob.location = pv - c
            bpy.context.scene.collection.objects.link(ob)
            obs.append(ob)
        marks = [("Tie", self.tie)] + ([("Spine", (c[0], 0, self.spine))] if "Soft" in self.parts else [])
        for name, at in marks:
            e = bpy.data.objects.new(name, None)
            e.location = np.asarray(at, dtype=float) - c
            bpy.context.scene.collection.objects.link(e)
            obs.append(e)
        bpy.ops.object.select_all(action="DESELECT")
        for o in obs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        os.makedirs(os.path.join(OUT, cat), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, cat, self.name + ".glb"), export_format="GLB", use_selection=True,
                                  export_animations=False, export_yup=True, export_image_format="AUTO")
        tris = sum(len(f) - 2 for P in self.parts.values() for f in P["f"])
        for o in obs:
            d = o.data
            bpy.data.objects.remove(o, do_unlink=True)
            if d:
                bpy.data.meshes.remove(d)
        for m in mats.values():
            bpy.data.materials.remove(m)
        bpy.data.images.remove(img)
        ext = allv.max(0) - allv.min(0)
        print("%-18s %5d tris  %.2f x %.2f x %.2f" % (self.name, tris, *ext))


def make_material(kind, img):
    m = bpy.data.materials.new(kind)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = img
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = ROUGH[kind]
    bsdf.inputs["Metallic"].default_value = 0.0
    return m


def cat(P, s):
    """Catmull-Rom through the rows of P at s."""
    i = min(int(s), len(P) - 2)
    f = s - i
    a, b, c, d = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
    return 0.5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f * f + (3 * b - a - 3 * c + d) * f ** 3)


def rotx(d):
    c, s = math.cos(math.radians(d)), math.sin(math.radians(d))
    return np.array(((1, 0, 0), (0, c, -s), (0, s, c)))


def roty(d):
    c, s = math.cos(math.radians(d)), math.sin(math.radians(d))
    return np.array(((c, 0, s), (0, 1, 0), (-s, 0, c)))


def plastic(col, seed, pepper=(), belly=1.18, rings=0):
    """Soft plastic: lighter where the light comes through its edges, flake all through it."""
    def fn(A, C):
        v = np.cos(TAU * A)
        k = 0.92 + 0.16 * ss(0.2, 1.0, v) + (belly - 1) * ss(-0.2, -1.0, v) + 0.10 * (fuzz(A.shape, 18, seed) - 0.5)
        if rings:
            k = k * (0.86 + 0.20 * (0.5 + 0.5 * np.cos(C * rings * TAU)))
        img = np.array(col) * k[..., None]
        for n, (c, count, r) in enumerate(pepper):
            flakes(img, c, count, seed + n + 1, r)
        return img
    return fn


# ---------------------------------------------------------------- soft plastics

@item("texas_worm")
def texas_worm(L):
    """A ribbon-tail worm on a wide-gap hook, a bullet weight pegged to its nose."""
    col = (0.27, 0.09, 0.31)
    body = L.tile(96, 160, plastic(col, 3, [((0.75, 0.25, 0.75), 60, 1), ((0.25, 0.35, 0.85), 45, 1), (BLACK, 60, 1)]))
    m = 150
    pts, rad = [], []
    for i in range(m):                                    # the ringed body
        t = i / (m - 1)
        x = 0.40 - 0.62 * t
        r = 0.038 * (1 - 0.34 * ss(0.45, 1.0, t)) * (1 - (1 - min(1, t / 0.035)) ** 2 * 0.6)
        band = ss(0.20, 0.23, t) * ss(0.36, 0.33, t)
        ring = (0.5 + 0.5 * math.cos(t * 30 * TAU)) ** 0.7
        r *= 1.0 + float(band) * 0.10 - (0.15 * (1 - ring)) * (1 - float(band))
        pts.append((x, 0, 0))
        rad.append((r, r))
    L.loft(pts, rad, body, 20, "Soft", "soft")
    tail = L.tile(64, 96, plastic(mul(col, 1.25), 9, [((0.75, 0.25, 0.75), 26, 1), ((0.25, 0.35, 0.85), 16, 1)]))
    pts, rad = [], []
    for t in np.linspace(0, 1, 48):                       # the ribbon: thin, wide, curling under at the end
        a = 0.35 - 3.3 * t ** 1.5                         # (which way it heads: back, then down and round)
        pts.append((pts[-1][0] - 0.0078 * math.cos(a), 0, pts[-1][2] + 0.0078 * math.sin(a)) if pts else (-0.200, 0, 0))
        w = 0.023 + 0.030 * float(ss(0.05, 0.40, t)) * float(1 - ss(0.45, 1.0, t))
        w *= math.sqrt(max(0.01, 1 - ((t - 0.75) / 0.25) ** 2)) if t > 0.75 else 1.0
        rad.append((0.023 * (1 - float(ss(0.0, 0.20, t))) + 0.0065, w))
    L.loft(pts, rad, tail, 14, "Soft", "soft", up=SIDE)
    lead = L.tile(40, 24, lambda A, C: metal((0.34, 0.33, 0.37))(A, C) * (0.92 + 0.12 * fuzz(A.shape, 5, 4))[..., None])
    L.body([(0.385, 0.004, 0.004), (0.388, 0.040, 0.040), (0.42, 0.041, 0.041), (0.47, 0.030, 0.030), (0.515, 0.017, 0.017), (0.53, 0.007, 0.007)], lead, steps=30)
    st = L.tile(24, 24, metal(DARK_STEEL))
    # Texas rigged: out under the chin, a wide gap below, the point skinned back into the belly
    L.wire([(0.37, 0, -0.02), (0.34, 0, -0.052), (0.27, 0, -0.056), (0.16, 0, -0.064), (0.085, 0, -0.088), (0.035, 0, -0.130),
            (-0.03, 0, -0.140), (-0.075, 0, -0.105), (-0.070, 0, -0.055), (-0.035, 0, -0.012)], 0.0085, st, smooth=44)
    L.tie = (0.53, 0, 0)


def mul(c, k):
    return tuple(min(1.0, v * k) for v in c)


@item("stick_worm")
def stick_worm(L):
    """A salty stick bait, hooked wacky style through an O-ring at its middle."""
    skin = L.tile(96, 200, plastic(PUMPKIN, 5, [(BLACK, 230, 2), ((0.55, 0.42, 0.16), 50, 1)], belly=1.35))
    m = 170
    pts, rad = [], []
    for i in range(m):
        t = i / (m - 1)
        r = 0.045 * (0.80 + 0.20 * math.sin(math.pi * min(1, t * 1.15)) ** 0.7)
        r *= math.sqrt(max(0.004, 1 - (1 - min(1, t / 0.05)) ** 2)) * math.sqrt(max(0.004, 1 - (1 - min(1, (1 - t) / 0.09)) ** 2))
        fine = 1 - float(ss(0.34, 0.36, t)) * float(ss(0.47, 0.45, t))          # (ringed but for the smooth collar)
        r *= 1 - 0.075 * fine * (0.5 - 0.5 * math.cos(t * 46 * TAU))
        pts.append((0.5 - t, 0, 0))
        rad.append((r, r))
    L.loft(pts, rad, skin, 20, "Soft", "soft")
    rub = L.tile(16, 16, flat((0.10, 0.10, 0.11)))
    a = np.linspace(0, TAU, 25)
    L.wire(np.c_[a * 0, np.cos(a) * 0.047, np.sin(a) * 0.047], 0.0075, rub, mat="soft")
    st = L.tile(24, 24, metal(DARK_STEEL))
    L.hook((0.006, 0, 0.150), 0.155, 0.125, st, M=roty(-90), w=0.008)
    L.tie = (0.006, 0, 0.175)


@item("tube_jig")
def tube_jig(L):
    """A hollow tube, its end cut to tentacles, on an inside jig head."""
    pep = [(BLACK, 130, 2), ((0.85, 0.55, 0.18), 40, 1), ((0.25, 0.5, 0.25), 30, 1)]
    skin = L.tile(120, 100, plastic(PUMPKIN, 7, pep, belly=1.45))
    prof = [(0.44, 0.004), (0.436, 0.028), (0.415, 0.054), (0.37, 0.071), (0.28, 0.078), (0.1, 0.077), (0.0, 0.074), (-0.03, 0.073), (-0.036, 0.064), (0.0, 0.060)]
    L.body([(x, r, r) for x, r in prof], skin, 28, "Soft", "soft", 46)
    te = [L.tile(16, 60, plastic(mul(PUMPKIN, k), 11 + n, [(BLACK, 14, 1), ((0.85, 0.55, 0.18), 5, 1)])) for n, k in enumerate((0.92, 1.1, 1.25))]
    L.strands((-0.015, 0, 0), 0.069, -0.50, 0.120, te, 22, 0.0125, 4, mat="soft", flat_=0.5, short=0.12, tip=0.45)
    L.strands((-0.015, 0, 0), 0.058, -0.46, 0.060, te, 9, 0.0115, 6, mat="soft", flat_=0.5, short=0.2, tip=0.45)
    st = L.tile(24, 24, metal(STEEL))
    L.wire([(0.335, 0, 0.06), (0.335, 0, 0.098)], 0.009, st)
    L.ring((0.335, 0, 0.116), 0.019, 0.0065, st, "y")
    L.hook((0.12, 0, -0.01), 0.27, 0.21, st, M=rotx(180), w=0.0095)
    L.tie = (0.335, 0, 0.135)


@item("crappie_jig")
def crappie_jig(L):
    """A pink ball head, a chenille body and a breathing marabou tail."""
    def head(A, C):
        img = np.array((0.95, 0.36, 0.58)) * (0.92 + 0.16 * ss(-0.4, 1, np.cos(TAU * A)))[..., None]
        return img
    L.ball((0.36, 0, 0), 0.078, L.tile(48, 32, head), n=24)
    L.eye(0.385, 0.066, 0.012, 0.027, col=(0.98, 0.96, 0.75))
    ch = L.tile(64, 48, lambda A, C: np.array(CHART) * (0.62 + 0.6 * fuzz(A.shape, 2.2, 3))[..., None])
    pts = np.linspace(0.29, 0.02, 60)
    L.loft(np.c_[pts, pts * 0, pts * 0], [0.043 * (0.80 + 0.22 * abs(math.sin(i * 0.52))) * (1 - 0.3 * max(0, i - 48) / 12) for i in range(60)], ch, 18, "Body", "matte")
    f1 = L.tile(16, 72, hair([(0.98, 0.98, 0.95), (0.95, 0.96, 0.90), (1, 1, 0.98)], 1, 0.25))
    f2 = L.tile(16, 72, hair([(0.92, 0.95, 0.75), CHART, (0.85, 0.93, 0.45)], 2, 0.3))
    L.strands((0.04, 0, 0), 0.030, -0.50, 0.100, [f1, f1, f2], 40, 0.0125, 3, flat_=0.25, short=0.40, tip=0.12, curve=1.15)
    L.strands((0.04, 0, 0), 0.020, -0.54, 0.040, [f1, f2], 16, 0.0125, 5, flat_=0.25, short=0.25, tip=0.12, curve=1.15)
    st = L.tile(24, 24, metal(GOLD))
    L.wire([(0.345, 0, 0.06), (0.345, 0, 0.098)], 0.0095, st)
    L.ring((0.345, 0, 0.118), 0.021, 0.0075, st, "y")
    L.hook((0.28, 0, 0.0), 0.36, 0.20, st, M=rotx(180), w=0.0095)
    L.tie = (0.345, 0, 0.138)


# ---------------------------------------------------------------- hard baits

def hard(back, side, belly, bars=None, scales=True, gill=None, seed=1, spots=None, x_eye=0.86, orange_throat=None):
    """Airbrushed paint under clear coat. C runs tail (0) to nose (1)."""
    def fn(A, C):
        v = np.cos(TAU * A)
        h, w = A.shape
        soft = 0.05 * (fuzz(A.shape, 9, seed) - 0.5)
        img = np.broadcast_to(np.array(side, dtype=float), A.shape + (3,)).copy()
        if scales:
            y, x = np.mgrid[0:h, 0:w]
            s = 7.0
            row = np.floor(y / (s * 0.5))
            d = np.hypot(((x + (row % 2) * s / 2) % s) - s / 2, (y % (s * 0.5)) * 1.3 - s * 0.1)
            net = ss(2.6, 4.0, d) * ss(0.75, 0.45, np.abs(v)) * ss(0.80, 0.72, C) * ss(0.02, 0.1, C)
            img = img * (1 + 0.07 - 0.30 * net[..., None])
        if bars:
            col, n, wd = bars
            b = ss(wd, wd - 0.12, np.abs(((C * n + 0.12 * v) % 1) - 0.5) * 2) * ss(-0.45, 0.2, v) * ss(0.76, 0.70, C)
            img = mix(img, col, b * 0.85)
        img = mix(img, back, ss(0.30, 0.66, v + soft))
        img = mix(img, belly, ss(-0.30, -0.70, v + soft))
        img = img * (1.0 + 0.22 * ss(0.10, 0.0, np.abs(v - 0.22)))[..., None]     # a flash line down the side
        if spots:
            col, count, r = spots
            rng = np.random.default_rng(seed)
            for _ in range(count):
                a0, c0 = rng.random(), 0.06 + 0.62 * rng.random()
                if math.cos(TAU * a0) < -0.3:
                    continue
                img = mix(img, col, ss(r, r * 0.55, np.hypot((A - a0) * w, (C - c0) * h)))
        if gill is not None:
            g = x_eye - 0.13 - 0.035 * (1 - v ** 2)
            img = img * (1 - 0.35 * ss(0.012, 0.0, np.abs(C - g - 0.012)) * ss(0.75, 0.5, np.abs(v)))[..., None]
            img = mix(img, gill, ss(0.022, 0.008, np.abs(C - g + 0.012)) * ss(0.55, 0.4, np.abs(v + 0.1)))
        return img
    return fn


def lip(L, at, length, width, pitch, square=True):
    """A clear diving bill."""
    uv = L.tile(24, 24, lambda A, C: mix((0.80, 0.88, 0.92), (0.95, 0.98, 1.0), ss(0.30, 0.5, np.abs(A - 0.5)) + ss(0.8, 1.0, C)))
    M = roty(pitch)

    def fn(u, v):
        w = width * (0.62 + 0.38 * float(ss(0, 0.5, u))) if square else width * (0.7 + 0.3 * math.sin(math.pi * min(0.72, u + 0.2)))
        x = u * length - (0 if square else 0.35 * length * (2 * v - 1) ** 2 * u)
        return M @ np.array((x, (v - 0.5) * w, -0.012 * (2 * v - 1) ** 2)) + np.asarray(at)
    L.sheet(fn, uv, 10, 12, 0.012, mat="gloss")


@item("squarebill_crank", 512)
def squarebill(L):
    skin = L.tile(320, 256, hard((0.20, 0.10, 0.06), (0.74, 0.34, 0.12), (0.97, 0.62, 0.20), bars=((0.18, 0.09, 0.06), 7.5, 0.42), gill=BLACK, seed=2))   # a crayfish, as its shop card says
    L.body([(-0.36, 0.012, 0.010), (-0.345, 0.030, 0.022, 0.0), (-0.26, 0.085, 0.050, 0.0), (-0.12, 0.142, 0.085, 0.0), (0.04, 0.172, 0.104, 0.0), (0.17, 0.158, 0.102, -0.002),
            (0.27, 0.112, 0.080, -0.006), (0.335, 0.060, 0.048, -0.014), (0.36, 0.012, 0.012, -0.018)], skin, 36, steps=60)
    L.eye(0.225, 0.080, 0.040, 0.036)
    lip(L, (0.285, 0, -0.080), 0.19, 0.165, 36)
    st = L.tile(24, 24, metal(STEEL))
    L.ring((0.372, 0, -0.022), 0.018, 0.006, st, "y")
    L.treble((0.07, 0, -0.185), 0.135, st)
    L.treble((-0.375, 0, 0), 0.125, st, down=False)
    L.tie = (0.39, 0, -0.022)


@item("jerkbait", 512)
def jerkbait(L):
    skin = L.tile(256, 400, hard((0.10, 0.18, 0.40), (0.80, 0.84, 0.88), (0.96, 0.95, 0.92), gill=RED, seed=4, x_eye=0.90))
    L.body([(-0.47, 0.008, 0.007), (-0.455, 0.024, 0.018), (-0.36, 0.050, 0.034), (-0.15, 0.076, 0.050), (0.10, 0.086, 0.057), (0.28, 0.076, 0.054),
            (0.39, 0.052, 0.042), (0.455, 0.024, 0.022, -0.006), (0.47, 0.006, 0.006, -0.008)], skin, 32, steps=70)
    L.eye(0.355, 0.043, 0.014, 0.024)
    lip(L, (0.425, 0, -0.022), 0.115, 0.080, 32, square=False)
    st = L.tile(24, 24, metal(STEEL))
    L.ring((0.483, 0, -0.008), 0.013, 0.0045, st, "y")
    L.treble((0.20, 0, -0.092), 0.095, st)
    L.treble((-0.11, 0, -0.088), 0.095, st)
    L.treble((-0.485, 0, 0), 0.090, st, down=False)
    L.tie = (0.496, 0, -0.008)


@item("chug_popper", 512)
def chug_popper(L):
    paint = hard((0.14, 0.28, 0.12), (0.88, 0.80, 0.26), (0.95, 0.94, 0.88), spots=((0.10, 0.17, 0.08), 34, 7), seed=6, x_eye=0.80, scales=False)
    skin = L.tile(256, 300, paint)
    L.body([(-0.33, 0.006, 0.006), (-0.32, 0.026, 0.024), (-0.22, 0.056, 0.052), (-0.05, 0.080, 0.076), (0.12, 0.094, 0.089), (0.25, 0.112, 0.105), (0.302, 0.121, 0.113)], skin, 36, steps=60)
    cup = L.tile(48, 32, lambda A, C: mix(RED, mul(RED, 0.42), ss(0.35, 1.0, C)))
    L.loft([(x, 0, 0) for x in (0.300, 0.309, 0.310, 0.300, 0.278, 0.258, 0.248, 0.245)],
           [(r, r * 0.935) for r in (0.121, 0.118, 0.108, 0.099, 0.080, 0.054, 0.024, 0.001)], cup, 36, axis=FWD)
    L.eye(0.185, 0.086, 0.040, 0.030)
    st = L.tile(24, 24, metal(STEEL))
    L.ring((0.262, 0, 0.0), 0.016, 0.006, st, "y")
    L.wire([(0.27, 0, 0), (0.325, 0, 0)], 0.007, st)
    L.ring((0.338, 0, 0.0), 0.016, 0.006, st, "y")
    L.treble((0.03, 0, -0.098), 0.115, st)
    L.treble((-0.335, 0, 0), 0.105, st, down=False)
    q = [L.tile(16, 60, hair([WHITE, (0.97, 0.95, 0.9)], 3, 0.25)), L.tile(16, 60, hair([RED, (0.88, 0.18, 0.12)], 4, 0.4))]
    L.strands((-0.375, 0, 0), 0.014, -0.66, 0.062, q, 26, 0.0125, 8, flat_=0.25, short=0.3, tip=0.2, curve=1.2)
    L.tie = (0.354, 0, 0)


@item("hollow_frog", 512)
def hollow_frog(L):
    """A soft hollow frog that rides on its belly, a double hook tucked up its back, legs
    of rubber strands."""
    green, cream = (0.27, 0.48, 0.14), (0.95, 0.91, 0.66)

    def skin(A, C):
        v = np.cos(TAU * A)
        h, w = A.shape
        img = mix(np.array(green) * 0.85, np.array(green) * 1.2, fuzz(A.shape, 14, 5))
        rng = np.random.default_rng(12)
        for _ in range(46):                                # leopard spots, each with a pale rim
            a0, c0, r = (rng.random() * 0.5 - 0.25) % 1, 0.05 + 0.85 * rng.random(), 7 + 9 * rng.random()
            d = np.hypot(((A - a0 + 0.5) % 1 - 0.5) * w, (C - c0) * h)
            img = mix(img, (0.62, 0.72, 0.28), ss(r + 3, r + 1, d) * 0.7)
            img = mix(img, (0.08, 0.16, 0.06), ss(r, r - 2, d))
        for a0 in (0.13, 0.87):
            img = mix(img, (0.80, 0.72, 0.28), ss(0.018, 0.010, np.abs(A - a0)) * ss(0.95, 0.85, C))
        return mix(img, cream, ss(-0.05, -0.35, v + 0.12 * (fuzz(A.shape, 10, 8) - 0.5)))
    L.body([(-0.30, 0.010, 0.014, 0.0), (-0.285, 0.035, 0.055, 0.0), (-0.20, 0.080, 0.125, 0.002), (-0.05, 0.103, 0.170, 0.004), (0.10, 0.098, 0.160, 0.004),
            (0.23, 0.072, 0.112, 0.002), (0.32, 0.040, 0.062, -0.002), (0.355, 0.010, 0.014, -0.004)], L.tile(320, 256, skin), 40, mat="soft", steps=56)
    lid = L.tile(24, 24, flat(mul(green, 1.05)))
    for s in (-1, 1):
        L.ball((0.205, s * 0.068, 0.066), 0.040, lid, mat="soft", squash=(1.1, 0.95, 0.9))
    L.eye(0.212, 0.096, 0.074, 0.027, col=(0.95, 0.78, 0.18), out=0.8)
    rub = [L.tile(16, 90, hair([mul(green, 1.1), green, mul(green, 0.8)], 5, 0.25)), L.tile(16, 90, hair([cream, (0.80, 0.80, 0.35)], 6, 0.25)),
           L.tile(16, 90, hair([(0.10, 0.18, 0.07), (0.12, 0.2, 0.08)], 7, 0.3))]
    for s in (-1, 1):
        L.strands((-0.255, s * 0.052, -0.004), 0.018, -0.70, 0.066, [rub[0], rub[1], rub[0], rub[2]], 15, 0.0115, 20 + s, mat="soft", flat_=0.7, short=0.22, tip=0.7)
    st = L.tile(24, 24, metal(STEEL))
    for s in (-1, 1):                                       # the double hook, points up beside the back
        L.wire([(-0.255, s * 0.012, -0.012), (-0.325, s * 0.045, 0.004), (-0.348, s * 0.085, 0.050), (-0.315, s * 0.110, 0.098), (-0.24, s * 0.112, 0.112),
                (-0.15, s * 0.105, 0.112)], 0.0095, st, smooth=26)
    L.wire([(0.34, 0, -0.004), (0.375, 0, -0.004)], 0.008, st)
    L.ring((0.392, 0, -0.004), 0.018, 0.0065, st, "y")
    L.tie = (0.41, 0, -0.004)


# ---------------------------------------------------------------- blades and spoons

def leaf(length, width, dish, fat=0.0, power=0.75):
    """A dished blade lying along -X from its hole at the origin."""
    def fn(u, v):
        w = width * (math.sin(math.pi * (0.04 + 0.92 * u) ** (1 - fat)) ** power)
        q = 2 * v - 1
        return (-u * length + 0.015, q * w / 2, dish * math.sin(math.pi * u) * (1 - q * q) + dish * 0.25 * math.sin(math.pi * u))
    return fn


def bladeuv(L, col, w=40, h=64, waves=30.0, hammer=False):
    def fn(A, C):
        q = 2 * A - 1
        k = 0.80 + 0.34 * ss(-0.9, 0.3, q + 0.4 * np.sin(C * 5)) - 0.22 * ss(0.3, 1.0, q)
        k = k + 0.09 * np.cos(np.hypot(q * 0.8, (C - 0.5) * 2) * waves)
        if hammer:
            k = k + 0.30 * (fuzz(A.shape, 5.5, 9) - 0.5)
        return np.array(col) * k[..., None]
    return L.tile(w, h, fn)


def blade(L, name, pivot, turn, *args, **kw):
    """A blade part hung at `pivot`, swung `turn` degrees off the wire."""
    f = leaf(*args)
    M = roty(turn)
    L.sheet(lambda u, v: M @ np.array(f(u, v)) + np.asarray(pivot), kw["uv"], 22, 12, 0.009, part=name)
    L.pivot[name] = pivot


@item("inline_spinner")
def inline_spinner(L):
    st, br, rd = L.tile(24, 24, metal(STEEL)), L.tile(32, 48, metal(BRASS, 26)), L.tile(24, 24, metal(RED))
    L.wire([(0.48, 0, 0), (-0.27, 0, 0)], 0.0085, st)
    L.ring((0.50, 0, 0), 0.022, 0.0075, st, "y")
    L.ring((0.28, 0, 0), 0.020, 0.008, st, "y")                     # the clevis
    L.ball((0.235, 0, 0), 0.024, rd, mat="gloss")
    L.body([(0.205, 0.010, 0.010), (0.195, 0.022, 0.022), (0.17, 0.028, 0.028), (0.15, 0.024, 0.024), (0.12, 0.040, 0.040), (0.05, 0.053, 0.053), (-0.05, 0.050, 0.050),
            (-0.11, 0.032, 0.032), (-0.125, 0.036, 0.036), (-0.14, 0.012, 0.012)], br, 24, mat="metal", steps=60)
    L.ball((-0.165, 0, 0), 0.026, rd, mat="gloss")
    blade(L, "Blade", (0.28, 0, 0.016), 24, 0.36, 0.155, 0.040, 0.18, uv=bladeuv(L, (0.88, 0.89, 0.91), waves=34))
    L.treble((-0.285, 0, 0), 0.150, st, down=False)
    q = [L.tile(16, 60, hair([(0.30, 0.18, 0.09), (0.45, 0.29, 0.15), (0.24, 0.15, 0.08), (0.80, 0.70, 0.52)], k, 0.5)) for k in (1, 2)]
    L.strands((-0.33, 0, 0), 0.016, -0.60, 0.080, q, 46, 0.0085, 9, flat_=0.6, short=0.28, tip=0.15, curve=1.0)
    L.tie = (0.52, 0, 0)


@item("bucktail_spinner")
def bucktail_spinner(L):
    st, br, rd = L.tile(24, 24, metal(STEEL)), L.tile(32, 32, metal(BRASS, 18)), L.tile(24, 24, metal(RED))
    L.wire([(0.48, 0, 0), (-0.40, 0, 0)], 0.009, st)
    L.ring((0.502, 0, 0), 0.024, 0.008, st, "y")
    L.ring((0.31, 0, 0), 0.021, 0.0085, st, "y")
    L.ball((0.262, 0, 0), 0.027, rd, mat="gloss")
    L.ball((0.21, 0, 0), 0.027, br, mat="metal")
    L.body([(0.18, 0.012, 0.012), (0.17, 0.036, 0.036), (0.09, 0.046, 0.046), (0.03, 0.036, 0.036), (0.02, 0.012, 0.012)], br, 24, mat="metal")
    thr = L.tile(32, 16, lambda A, C: np.array(RED) * (0.7 + 0.4 * np.cos(C * 40) ** 2)[..., None])
    L.body([(0.045, 0.030, 0.030), (0.03, 0.043, 0.043), (0.0, 0.043, 0.043), (-0.02, 0.030, 0.030)], thr, 20, mat="matte", steps=14)
    blade(L, "Blade", (0.31, 0, 0.018), 26, 0.36, 0.215, 0.048, 0.15, uv=bladeuv(L, GOLD, 48, 64, 30))
    bk, yl = (0.09, 0.08, 0.08), (0.94, 0.68, 0.12)
    q = [L.tile(16, 72, hair([bk, bk, (0.14, 0.12, 0.10)], 1, 0.6)), L.tile(16, 72, hair([bk, bk, yl, yl], 2, 0.45)), L.tile(16, 72, hair([bk, (0.5, 0.34, 0.1), yl], 3, 0.5))]
    L.strands((0.01, 0, 0), 0.036, -0.56, 0.120, q, 76, 0.0095, 14, flat_=0.6, short=0.35, tip=0.15)
    L.strands((0.01, 0, 0), 0.030, -0.62, 0.060, q[1:], 34, 0.0095, 15, flat_=0.6, short=0.22, tip=0.15)
    L.treble((-0.415, 0, 0), 0.155, st, down=False)
    L.tie = (0.525, 0, 0)


@item("spinnerbait", 256)
def spinnerbait(L):
    st = L.tile(24, 24, metal(STEEL))
    L.wire([(-0.12, 0, 0.300), (0.12, 0, 0.180), (0.29, 0, 0.060), (0.345, 0, 0.012), (0.350, 0, -0.012), (0.315, 0, -0.030), (0.20, 0, -0.090), (0.09, 0, -0.145)], 0.0085, st, smooth=46)

    def hd(A, C):
        img = mix((0.96, 0.96, 0.93), CHART, ss(0.0, 0.7, np.cos(TAU * A)))
        return img * (1 - 0.4 * ss(0.02, 0.0, np.abs(C - 0.26)))[..., None]
    L.body([(-0.09, 0.022, 0.022, -0.160), (-0.05, 0.030, 0.030, -0.160), (-0.035, 0.046, 0.042, -0.160), (0.02, 0.060, 0.052, -0.158), (0.08, 0.048, 0.042, -0.152), (0.125, 0.016, 0.016, -0.128)],
           L.tile(48, 48, hd), 26)
    L.eye(0.040, 0.044, -0.148, 0.024, col=(0.95, 0.25, 0.15))
    q = [L.tile(16, 72, hair([c, c, mul(c, 0.94)], k, 0.2)) for k, c in enumerate(((0.96, 0.96, 0.93), CHART, (0.98, 0.98, 0.96), (0.85, 0.92, 0.45)))]
    L.strands((-0.055, 0, -0.160), 0.032, -0.55, 0.105, q, 44, 0.0105, 22, flat_=0.45, short=0.2, tip=0.7, mat="soft")
    L.strands((-0.055, 0, -0.160), 0.032, 0.055, 0.080, q, 14, 0.0095, 23, flat_=0.45, short=0.4, tip=0.7, mat="soft")   # the collar, flared forward
    L.hook((-0.02, 0, -0.160), 0.36, 0.20, st, M=rotx(180), w=0.0105)
    L.ring((-0.135, 0, 0.306), 0.018, 0.006, st, "y")
    L.ball((0.085, 0, 0.198), 0.018, L.tile(16, 16, metal(RED)))
    blade(L, "Blade1", (-0.155, 0, 0.310), -8, 0.34, 0.105, 0.026, 0.0, 0.9, uv=bladeuv(L, GOLD, 40, 72, 40))
    blade(L, "Blade2", (0.055, 0, 0.205), -16, 0.16, 0.125, 0.030, 0.2, 0.7, uv=bladeuv(L, (0.88, 0.89, 0.91), 40, 40, 20))
    L.tie = (0.352, 0, 0.0)
    L.spine = -0.160


@item("weedless_spoon")
def weedless_spoon(L):
    def fn(u, v):
        w = 0.255 * (math.sin(math.pi * (0.02 + 0.96 * u)) ** 0.62) * (0.62 + 0.50 * u)
        q = 2 * v - 1
        return (0.34 - 0.68 * u, q * w / 2, -0.075 * math.sin(math.pi * u) * (1 - 0.65 * q * q) + 0.02 * u)
    L.sheet(fn, bladeuv(L, GOLD, 96, 160, 10, hammer=True), 34, 18, 0.013)
    st = L.tile(24, 24, metal(STEEL))
    L.ring((0.35, 0, 0), 0.026, 0.007, st, "y")
    L.hook((0.09, 0, -0.048), 0.40, 0.20, st, M=roty(-7) @ rotx(180), w=0.012)
    L.ball((0.06, 0, -0.052), 0.022, st, mat="metal", squash=(1.4, 1, 0.8))
    L.wire([(0.075, 0, -0.045), (-0.02, 0, 0.055), (-0.16, 0, 0.150), (-0.265, 0, 0.198)], 0.0055, st, smooth=16)
    L.tie = (0.375, 0, 0)


@item("casting_spoon")
def casting_spoon(L):
    """Red and white, the pike lure."""
    def fn(u, v):
        w = 0.275 * (math.sin(math.pi * (0.02 + 0.96 * u) ** 0.86) ** 0.62) * (0.60 + 0.52 * u)
        q = 2 * v - 1
        return (0.35 - 0.70 * u, q * w / 2, -0.080 * math.sin(math.pi * u) * (1 - 0.6 * q * q) + 0.035 * u * u)

    def paint(A, C):
        q = 2 * A - 1
        s = q + 0.30 * np.sin(C * 7.0 - 0.6)
        img = mix((0.80, 0.09, 0.08), (0.96, 0.95, 0.92), ss(0.27, 0.23, np.abs(s)))
        return img * (0.90 + 0.18 * ss(-0.8, 0.4, q) - 0.12 * ss(0.5, 1, np.abs(q)))[..., None]
    L.sheet(fn, L.tile(96, 160, paint), 34, 18, 0.014, mat="gloss")
    st = L.tile(24, 24, metal(STEEL))
    L.ring((0.365, 0, 0), 0.027, 0.0075, st, "y")
    L.ring((-0.365, 0, 0.034), 0.024, 0.007, st, "y")
    L.treble((-0.395, 0, 0.034), 0.165, st, down=False)
    L.tie = (0.392, 0, 0)


# ---------------------------------------------------------------- baits

def lump(L, r, uv, seed, squash, at=(0, 0, 0), mat="matte", rough=0.12):
    """A hand-pinched ball of something."""
    rng = np.random.default_rng(seed)
    dirs = rng.normal(size=(9, 3))
    dirs /= np.linalg.norm(dirs, axis=1)[:, None]
    amp = rng.uniform(-1, 1, 9)
    R, N = 22, 28
    verts, faces, uvs = [], [], []
    for i in range(R + 1):
        for j in range(N):
            th, a = math.pi * i / R, TAU * j / N
            d = np.array((-math.cos(th), math.sin(th) * math.sin(a), math.sin(th) * math.cos(a)))
            k = 1 + rough * float(np.sum(amp * np.exp(-((1 - dirs @ d) / 0.22))))
            verts.append(np.asarray(at) + d * r * k * np.array(squash))
    for i in range(R):
        for j in range(N):
            k = (j + 1) % N
            faces.append((i * N + j, i * N + k, (i + 1) * N + k, (i + 1) * N + j))
            uvs.append([uv(j / N, i / R), uv((j + 1) / N, i / R), uv((j + 1) / N, (i + 1) / R), uv(j / N, (i + 1) / R)])
    L.add("Body", mat, verts, faces, uvs)


def bait_hook(L, s=1.0):
    """The eye standing out of the top, the bend and point showing below."""
    L.hook((0, 0, 0.42 * s), 0.52 * s, 0.30 * s, L.tile(24, 24, metal(BRASS)), M=roty(-90), w=0.015 * s)
    L.tie = (0, 0, 0.49 * s)


@item("trout_dough")
def trout_dough(L):
    def paint(A, C):
        img = np.array((0.96, 0.47, 0.15)) * (0.84 + 0.30 * fuzz(A.shape, 9, 2))[..., None]
        flakes(img, (1.0, 0.86, 0.35), 150, 3, 2)
        flakes(img, (0.97, 0.98, 1.0), 90, 4, 1)
        return flakes(img, (0.95, 0.35, 0.55), 60, 5, 1)
    lump(L, 0.26, L.tile(128, 96, paint), 3, (1.0, 0.92, 1.12), (0.01, 0, -0.02), "soft")
    bait_hook(L)


@item("bread_ball")
def bread_ball(L):
    """A pinch of bread squeezed round a hook (the loaf itself is scripts/ui/bread_loaf.gd)."""
    def paint(A, C):
        n = 0.6 * fuzz(A.shape, 6, 2) + 0.4 * fuzz(A.shape, 2.5, 3)
        img = np.array((0.97, 0.93, 0.82)) * (0.80 + 0.24 * n)[..., None]
        return mix(img, (0.74, 0.50, 0.26), ss(0.62, 0.78, fuzz(A.shape, 22, 7)) * 0.75)
    lump(L, 0.25, L.tile(128, 96, paint), 8, (1.12, 0.90, 0.88), (0.01, 0, -0.03), "matte", 0.42)
    lump(L, 0.10, L.tile(48, 32, paint), 9, (1.2, 0.9, 0.8), (0.16, 0.03, 0.14), "matte", 0.25)
    bait_hook(L)


@item("nightcrawlers")
def nightcrawlers(L):
    """Two of them, the same worm as on the hook in the side view (assets/shaders/worm.gdshader)."""
    a, b = np.array((0.72, 0.39, 0.42)), np.array((0.54, 0.27, 0.31))
    def paint(A, C):
        ring = 0.5 + 0.5 * np.cos(C * 34 * TAU)
        img = mix(b, a, 0.30 + 0.70 * ring) * (1.06 - 0.16 * ss(-0.2, 1, np.cos(TAU * A)))[..., None]
        band = ss(0.20, 0.23, C) * ss(0.35, 0.32, C)
        return mix(img, (0.86, 0.58, 0.52), band * 0.85)
    uv = L.tile(64, 250, paint)
    ways = ([(0.47, 0.02, 0.0), (0.30, 0.13, 0.0), (0.10, 0.10, 0.015), (-0.06, -0.05, 0.055), (-0.22, -0.14, 0.02), (-0.38, -0.06, 0.0), (-0.50, 0.04, 0.0)],
            [(0.36, -0.16, 0.0), (0.22, -0.06, 0.0), (0.08, -0.13, 0.0), (-0.06, 0.03, 0.0), (-0.20, 0.13, 0.0), (-0.34, 0.09, 0.0), (-0.41, 0.17, 0.0)])
    for w in ways:
        P = np.array(w)
        pts = np.array([cat(P, s) for s in np.linspace(0, len(P) - 1, 170)])
        rad = []
        for i in range(170):
            t = i / 169
            r = 0.037 * math.sqrt(max(0.003, 1 - (1 - min(1, t / 0.10)) ** 2)) * math.sqrt(max(0.003, 1 - (1 - min(1, (1 - t) / 0.28)) ** 2))
            r *= 1 + 0.06 * math.cos(t * 34 * TAU) + 0.15 * float(ss(0.20, 0.23, t) * ss(0.35, 0.32, t))
            rad.append(r)
        L.loft(pts, rad, uv, 16, "Body", "soft")
    L.tie = (0.47, 0.02, 0)


@item("crayfish", 512, "prey")
def crayfish(L):
    """A pond crayfish, claws out in front (+X). Its tail is the Soft part, so it can flick."""
    dark, mid, pale = (0.24, 0.14, 0.08), (0.46, 0.27, 0.14), (0.78, 0.56, 0.34)

    def shell(seed, tip=None):
        def fn(A, C):
            v = np.cos(TAU * A)
            img = mix(mid, dark, ss(0.35, 0.75, 0.55 * fuzz(A.shape, 7, seed) + 0.45 * ss(-0.2, 1, v)))
            img = mix(img, pale, ss(-0.25, -0.75, v))
            img = img * (0.9 + 0.25 * fuzz(A.shape, 2.5, seed + 1))[..., None]
            return mix(img, tip, ss(0.72, 0.95, C)) if tip else img
        return fn
    car = L.tile(128, 128, shell(1))
    L.body([(-0.10, 0.030, 0.050, 0.0), (-0.09, 0.066, 0.086), (0.00, 0.084, 0.100), (0.10, 0.080, 0.092), (0.13, 0.071, 0.084), (0.15, 0.072, 0.080), (0.22, 0.054, 0.058),
            (0.275, 0.026, 0.030, 0.010), (0.325, 0.004, 0.005, 0.018)], car, 28, mat="soft", steps=50)
    seg = L.tile(96, 64, shell(3))
    for i in range(6):                                      # the tail's overlapping plates
        x, r = -0.095 - 0.058 * i, 1 - 0.085 * i
        L.body([(x + 0.030, 0.050 * r, 0.064 * r, -0.004), (x + 0.012, 0.064 * r, 0.082 * r), (x - 0.026, 0.066 * r, 0.086 * r), (x - 0.042, 0.055 * r, 0.074 * r, -0.004)], seg, 24, "Soft", "soft", 10)
    fan = L.tile(48, 48, lambda A, C: mix(mix(mid, dark, ss(0.3, 0.8, fuzz(A.shape, 5, 6))), (0.70, 0.36, 0.18), ss(0.75, 0.95, C)))
    for k, ang in enumerate((0, -27, 27, -52, 52)):
        c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        z = -0.004 * (k + 1)

        def fn(u, v, c=c, s=s, z=z):
            w = 0.075 * math.sin(math.pi * (0.12 + 0.74 * u)) ** 0.7
            x, y = -u * 0.155, (2 * v - 1) * w / 2
            return (-0.405 + x * c - y * s, x * s + y * c, z - 0.02 * u + 0.008 * math.cos((2 * v - 1) * 1.5))
        L.sheet(fn, fan, 10, 8, 0.012, "Soft", "soft")
    claw = L.tile(96, 72, shell(5, (0.72, 0.30, 0.14)))
    limb = L.tile(32, 32, shell(7))
    for s in (-1, 1):
        def arm(pts, rad, uv=limb, n=12):
            P = np.array([(x, s * y, z) for x, y, z in pts], dtype=float)
            Q = np.array([cat(P, t) for t in np.linspace(0, len(P) - 1, 18)])
            rr = np.interp(np.linspace(0, len(rad) - 1, 18), range(len(rad)), rad)
            L.loft(Q, [(r * 0.75, r) for r in rr], uv, n, "Body", "soft")
        arm([(0.12, 0.070, -0.02), (0.18, 0.135, -0.01), (0.235, 0.150, 0.0)], [0.018, 0.024, 0.026])
        arm([(0.230, 0.148, 0.0), (0.285, 0.165, 0.004), (0.345, 0.150, 0.004), (0.420, 0.110, 0.002), (0.490, 0.080, 0.0)], [0.022, 0.046, 0.054, 0.030, 0.004], claw, 16)
        arm([(0.330, 0.105, 0.002), (0.385, 0.076, 0.002), (0.440, 0.062, 0.001), (0.480, 0.068, 0.0)], [0.022, 0.021, 0.014, 0.003], claw, 12)
        for k in range(4):                                  # walking legs
            x = 0.095 - 0.052 * k
            sw = 0.055 - 0.050 * k
            arm([(x, 0.070, -0.035), (x + sw * 0.4, 0.140, -0.008), (x + sw * 0.8, 0.190, -0.050), (x + sw, 0.215, -0.100)], [0.012, 0.011, 0.008, 0.002], limb, 8)
        arm([(0.265, 0.018, 0.014), (0.38, 0.060, 0.070), (0.46, 0.150, 0.095), (0.47, 0.260, 0.075)], [0.0065, 0.0045, 0.0035, 0.0015], limb, 6)     # antennae
        for y in (0.012, 0.024):
            arm([(0.285, y, 0.014), (0.34, y * 1.6, 0.034), (0.385, y * 2.4, 0.036)], [0.004, 0.003, 0.0012], limb, 6)
        L.ball((0.248, s * 0.036, 0.036), 0.0155, L.tile(16, 16, flat((0.03, 0.03, 0.04))))
    L.tie = (0.325, 0, 0.018)
    L.foot = -0.100                                          # (on its feet, for the ones crawling about)


def main(only=None):
    for name, (cat_, fn, size) in ITEMS.items():
        if only and name not in only:
            continue
        L = Lure(name, size)
        fn(L)
        L.save(cat_)


if globals().get("RUN", False) or __name__ == "__main__":
    main(globals().get("ONLY") or sys.argv[1:] if __name__ == "__main__" else globals().get("ONLY"))
