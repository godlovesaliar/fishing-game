"""Builds the reels the fight view shows in its corner, with the moving parts as
separate nodes so the game can work them. One .glb per reel id in data/reels/, to
assets/models/reels/<id>.glb:

    Body    the frame, foot and (spinning) gearbox
    Rotor   spinning only: the rotor and bail, turned by the handle (about the spool axis)
    Spool   the spool, which spins backward when the drag slips
    Line    the line wound on the spool: a unit-radius cylinder on the spool axis that
            the game scales out from the arbor (empty) to the lip (full)
    Drag    the drag knob (spinning, on the front of the spool) or star (baitcaster)
    Handle  the crank, its origin on the handle axis

Spinning reels hang under the rod, spool axis along X (toward the rod tip). Baitcasters
sit on top of it, spool axis across it along Y. Real size, metres. Blender is Z up; glTF
gives Godot (x, z, -y).

    blender -b --factory-startup --python tools/blender/build_fight_reels.py
"""
import bpy, bmesh, os, math
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "models", "reels")

# arbor and lip radii the game reads (keep in step with scripts/ui/reel_view.gd)
SPIN_ARBOR, SPIN_LIP = 0.0075, 0.0225
CAST_ARBOR, CAST_LIP = 0.0055, 0.0185


def srgb(c):
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def hexc(h):
    h = h.lstrip("#")
    return [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]


def material(name, rgb, rough=0.6, metal=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*srgb(rgb), 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


class Mesh:
    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def _paint(self, verts, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        s = self.mats.index(mat)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = s

    def box(self, lo, hi, mat):
        r = bmesh.ops.create_cube(self.bm, size=1.0)
        for v in r["verts"]:
            v.co = Vector(tuple(lo[i] + (v.co[i] + 0.5) * (hi[i] - lo[i]) for i in range(3)))
        self._paint(r["verts"], mat)

    def cyl(self, axis, a0, a1, centre, r, mat, segs=20, r2=None):
        """A cylinder (or cone, r2) along axis 'X' / 'Y' / 'Z' from a0 to a1, through centre."""
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r if r2 is None else r2, depth=abs(a1 - a0))
        rot = {"X": Matrix.Rotation(math.radians(90), 4, "Y"), "Y": Matrix.Rotation(math.radians(-90), 4, "X"), "Z": Matrix.Identity(4)}[axis]
        c = list(centre)
        c["XYZ".index(axis)] = (a0 + a1) / 2
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(c) @ rot, verts=res["verts"])
        self._paint(res["verts"], mat)

    def tube(self, p0, p1, r, mat, segs=8):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=d.length)
        q = Vector((0, 0, 1)).rotation_difference(d.normalized())
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation((p0 + p1) / 2) @ q.to_matrix().to_4x4(), verts=res["verts"])
        self._paint(res["verts"], mat)

    def star(self, a0, a1, r_out, r_in, mat, points=6):
        """A star wheel on the Y axis (a baitcaster's drag)."""
        n = points * 2
        ring0, ring1 = [], []
        for k in range(n):
            a = math.tau * k / n
            r = r_out if k % 2 == 0 else r_in
            ring0.append(self.bm.verts.new((r * math.cos(a), a0, r * math.sin(a))))
            ring1.append(self.bm.verts.new((r * math.cos(a), a1, r * math.sin(a))))
        faces = [self.bm.faces.new(ring0[::-1]), self.bm.faces.new(ring1)]
        for k in range(n):
            faces.append(self.bm.faces.new((ring0[k], ring0[(k + 1) % n], ring1[(k + 1) % n], ring1[k])))
        self._paint(ring0 + ring1, mat)

    def sweep(self, pts, r, mat, segs=10):
        """One smooth round wire along pts (no seams between pieces)."""
        pts = [Vector(p) for p in pts]
        rings = []
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            q = Vector((0, 0, 1)).rotation_difference(t).to_matrix()
            rings.append([self.bm.verts.new(p + q @ Vector((r * math.cos(a), r * math.sin(a), 0))) for a in [math.tau * k / segs for k in range(segs)]])
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(segs):
                self.bm.faces.new((r0[k], r0[(k + 1) % segs], r1[(k + 1) % segs], r1[k]))
        self.bm.faces.new(rings[0][::-1])
        self.bm.faces.new(rings[-1])
        self._paint([v for rg in rings for v in rg], mat)

    def prism_y(self, pts, y0, y1, mat):
        """A flat shape drawn in the XZ plane (pts: (x, z)), given thickness along Y."""
        a = [self.bm.verts.new((x, y0, z)) for x, z in pts]
        b = [self.bm.verts.new((x, y1, z)) for x, z in pts]
        self.bm.faces.new(a[::-1])
        self.bm.faces.new(b)
        n = len(pts)
        for k in range(n):
            self.bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
        self._paint(a + b, mat)

    def build(self, origin=(0, 0, 0), smooth=False):
        bmesh.ops.translate(self.bm, vec=-Vector(origin), verts=self.bm.verts)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        for p in me.polygons:
            p.use_smooth = smooth
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.location = Vector(origin)
        return ob


def spinning(body_c, acc_c):
    """Shaped after real spinning reels: a swept stem, a round gearbox with a side cover,
    a rotor with two stout arms, a thick bail wire with a line roller, a skirted spool,
    a big drag knob and a crank with a round knob. Keep the foot, the spool's span along
    X (0.036 to 0.068) and the handle knob where they are: fishing_rod.gd leans on them."""
    body = material("R_Body", body_c, 0.45, 0.3)
    acc = material("R_Accent", acc_c, 0.4, 0.3)
    steel = material("R_Steel", (0.72, 0.72, 0.70), 0.3, 0.9)
    dark = material("R_Dark", (0.10, 0.10, 0.11), 0.7)
    line = material("R_Line", (0.86, 0.88, 0.80), 0.5)
    core = material("R_Core", (0.16, 0.12, 0.10), 0.5, 0.2)
    obs = []
    b = Mesh("Body")
    b.box((-0.034, -0.0075, 0.096), (0.048, 0.0075, 0.102), body)        # foot on the rod
    # the stem: one swept, flat arm from the foot down and back to the gearbox
    prof = []
    for k in range(9):
        t = k / 8
        prof.append((0.012 - 0.030 * t + 0.010 * math.sin(t * math.pi), 0.097 - 0.072 * t))   # front edge
    for k in range(9):
        t = 1 - k / 8
        prof.append((-0.006 - 0.034 * t + 0.008 * math.sin(t * math.pi), 0.097 - 0.074 * t))  # back edge
    b.prism_y(prof, -0.0055, 0.0055, body)
    # gearbox: a round housing with side covers, a nose running forward to the rotor
    b.cyl("Y", -0.017, 0.017, (-0.022, 0, -0.002), 0.029, body, 32)
    for s_ in (-1, 1):
        b.cyl("Y", s_ * 0.017, s_ * 0.020, (-0.022, 0, -0.002), 0.024, acc, 32)
    b.cyl("X", -0.022, 0.014, (0, 0, 0), 0.021, body, 28)
    b.cyl("X", -0.056, -0.040, (0, 0, -0.002), 0.012, body, 20, r2=0.02)  # tail
    b.cyl("Y", -0.032, 0.032, (-0.018, 0, 0), 0.0065, steel, 12)         # handle shaft
    obs.append(b.build(smooth=True))
    r = Mesh("Rotor")
    r.cyl("X", 0.012, 0.038, (0, 0, 0), 0.026, acc, 28, r2=0.024)
    # two stout rotor arms reaching forward past the spool's rear, a bail wire between
    for s_ in (-1, 1):
        r.box((0.020, -0.0055, s_ * 0.022 - 0.004), (0.050, 0.0055, s_ * 0.022 + 0.004), acc)
        r.box((0.040, -0.0055, s_ * 0.026 - 0.0035), (0.052, 0.0055, s_ * 0.031 + 0.0035), acc)
    arc = [(0.050, 0.0, 0.031)]
    for k in range(17):
        a = math.pi * k / 16
        arc.append((0.055 + 0.014 * math.sin(a), -0.037 * math.sin(a), 0.031 * math.cos(a)))   # (round the near side)
    arc.append((0.050, 0.0, -0.031))
    r.sweep(arc, 0.0026, steel, 12)
    r.cyl("Y", -0.004, 0.004, (0.052, 0, 0.031), 0.0035, steel, 12)       # line roller
    obs.append(r.build(smooth=True))
    sp = Mesh("Spool")
    sp.cyl("X", 0.036, 0.068, (0, 0, 0), SPIN_ARBOR, core, 24)   # dark core: shows when the line runs low
    sp.cyl("X", 0.028, 0.040, (0, 0, 0), 0.0265, acc, 32)                 # skirt over the rotor's nose
    sp.cyl("X", 0.039, 0.041, (0, 0, 0), 0.025, steel, 32)
    sp.cyl("X", 0.064, 0.068, (0, 0, 0), SPIN_LIP + 0.0015, steel, 32, r2=SPIN_LIP)
    obs.append(sp.build(smooth=True))
    ln = Mesh("Line")
    ln.cyl("X", 0.0410, 0.0635, (0, 0, 0), 1.0, line, 32)
    obs.append(ln.build(smooth=True))
    dg = Mesh("Drag")
    dg.cyl("X", 0.068, 0.083, (0, 0, 0), 0.0135, dark, 24, r2=0.011)
    for k in range(8):
        a = math.tau * k / 8
        c = (0.076, 0.0128 * math.cos(a), 0.0128 * math.sin(a))
        dg.box((c[0] - 0.006, c[1] - 0.0016, c[2] - 0.0016), (c[0] + 0.006, c[1] + 0.0016, c[2] + 0.0016), dark)
    obs.append(dg.build())
    h = Mesh("Handle")
    hy = -0.034
    h.box((-0.0225, hy - 0.005, -0.006), (-0.0135, hy, 0.048), body)      # crank arm, up from the shaft
    h.cyl("Y", hy - 0.005, hy - 0.008, (-0.018, 0, 0.046), 0.003, steel, 10)
    h.cyl("Y", hy - 0.008, hy - 0.022, (-0.018, 0, 0.046), 0.010, dark, 20, r2=0.0085)   # round knob
    obs.append(h.build(origin=(-0.018, hy, 0), smooth=True))
    return obs


def baitcaster(body_c, acc_c):
    body = material("R_Body", body_c, 0.45, 0.3)
    acc = material("R_Accent", acc_c, 0.4, 0.3)
    steel = material("R_Steel", (0.72, 0.72, 0.70), 0.3, 0.9)
    dark = material("R_Dark", (0.10, 0.10, 0.11), 0.7)
    line = material("R_Line", (0.86, 0.88, 0.80), 0.5)
    core = material("R_Core", (0.16, 0.12, 0.10), 0.5, 0.2)
    obs = []
    b = Mesh("Body")
    for s in (-1, 1):
        b.cyl("Y", s * 0.026, s * 0.034, (0, 0, 0), 0.029, body, 28)       # side plates
    b.box((0.022, -0.028, -0.022), (0.030, 0.028, -0.014), body)           # front cross bar
    b.box((-0.026, -0.028, 0.020), (0.016, 0.028, 0.026), acc)             # thumb bar
    b.box((0.034, -0.026, -0.004), (0.038, 0.026, 0.0), steel)             # level wind
    b.box((0.036, -0.003, -0.006), (0.040, 0.003, 0.004), dark)
    b.box((-0.030, -0.008, -0.036), (0.040, 0.008, -0.030), steel)         # foot under it
    b.box((-0.006, -0.006, -0.032), (0.010, 0.006, -0.022), body)
    b.cyl("Y", 0.034, 0.046, (0, 0, 0), 0.0055, steel, 12)                # handle shaft
    obs.append(b.build(smooth=True))
    sp = Mesh("Spool")
    sp.cyl("Y", -0.025, 0.025, (0, 0, 0), CAST_ARBOR, core, 24)   # dark core: shows when the line runs low
    for s in (-1, 1):
        sp.cyl("Y", s * 0.022, s * 0.025, (0, 0, 0), CAST_LIP + 0.0015, acc, 28)
    for k in range(5):                                                      # spokes in the flange, so it reads as turning
        a = math.tau * k / 5
        sp.box((0.012 * math.cos(a) - 0.002, -0.0258, 0.012 * math.sin(a) - 0.002), (0.012 * math.cos(a) + 0.002, -0.0248, 0.012 * math.sin(a) + 0.002), dark)
    obs.append(sp.build(smooth=True))
    ln = Mesh("Line")
    ln.cyl("Y", -0.0215, 0.0215, (0, 0, 0), 1.0, line, 32)
    obs.append(ln.build(smooth=True))
    dg = Mesh("Drag")
    dg.star(0.037, 0.041, 0.019, 0.011, steel, 6)
    obs.append(dg.build())
    h = Mesh("Handle")
    h.box((-0.032, 0.042, -0.0035), (0.032, 0.046, 0.0035), steel)
    for s in (-1, 1):
        h.cyl("Y", 0.046, 0.062, (s * 0.030, 0, 0), 0.0065, dark, 14)
    obs.append(h.build(origin=(0, 0.044, 0), smooth=True))
    return obs


REELS = {
    "basic_spinning": ("spin", (0.36, 0.37, 0.40), (0.14, 0.14, 0.15)),
    "smooth_spinning": ("spin", (0.16, 0.26, 0.48), (0.80, 0.81, 0.83)),
    "basic_baitcast": ("cast", (0.13, 0.13, 0.14), (0.72, 0.16, 0.13)),
    "highspeed_baitcast": ("cast", (0.80, 0.63, 0.24), (0.12, 0.12, 0.13)),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for rid, (kind, body_c, acc_c) in REELS.items():
        for ob in list(bpy.data.objects):
            bpy.data.objects.remove(ob, do_unlink=True)
        for me in list(bpy.data.meshes):
            bpy.data.meshes.remove(me)
        for m in list(bpy.data.materials):
            bpy.data.materials.remove(m)
        obs = spinning(body_c, acc_c) if kind == "spin" else baitcaster(body_c, acc_c)
        bpy.ops.object.select_all(action="DESELECT")
        for ob in obs:
            ob.select_set(True)
        path = os.path.join(OUT, rid + ".glb")
        bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_apply=True, export_yup=True)
        print("exported", path)


main()
