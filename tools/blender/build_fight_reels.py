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

    def lathe(self, axis, prof, centre, mat, segs=36):
        """A turned shape: prof is (along, radius) pairs, spun round the axis through centre."""
        rings = []
        for a, r in prof:
            row = []
            for k in range(segs):
                t = math.tau * k / segs
                u, v = max(r, 1e-5) * math.cos(t), max(r, 1e-5) * math.sin(t)
                p = {"X": (a, u, v), "Y": (u, a, v), "Z": (u, v, a)}[axis]
                row.append(self.bm.verts.new(Vector(p) + Vector([0 if i == "XYZ".index(axis) else centre[i] for i in range(3)])))
            rings.append(row)
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(segs):
                self.bm.faces.new((r0[k], r0[(k + 1) % segs], r1[(k + 1) % segs], r1[k]))
        self.bm.faces.new(rings[0][::-1])
        self.bm.faces.new(rings[-1])
        self._paint([v for rg in rings for v in rg], mat)

    def limb(self, pts, sizes, mat, side=(0, 1, 0), segs=14):
        """A cast arm along pts: rounded section, sizes = (width across `side`, depth) at each."""
        pts = [Vector(p) for p in pts]
        side = Vector(side).normalized()
        rings = []
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            n = t.cross(side).normalized()
            w, d = sizes[i] if isinstance(sizes, list) else sizes
            ring = []
            for k in range(segs):
                a = math.tau * k / segs
                c, q = math.cos(a), math.sin(a)
                ring.append(self.bm.verts.new(p + side * (w / 2 * math.copysign(abs(c) ** 0.6, c)) + n * (d / 2 * math.copysign(abs(q) ** 0.6, q))))
            rings.append(ring)
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(segs):
                self.bm.faces.new((r0[k], r0[(k + 1) % segs], r1[(k + 1) % segs], r1[k]))
        self.bm.faces.new(rings[0][::-1])
        self.bm.faces.new(rings[-1])
        self._paint([v for rg in rings for v in rg], mat)

    def screw(self, at, out, r, mat, slot):
        """A slotted screw head on a face looking along Y (out = +1 / -1)."""
        x, y, z = at
        self.lathe("Y", [(y, r), (y + out * r * 0.35, r), (y + out * r * 0.5, r * 0.8)], (x, 0, z), mat, 14)
        lo, hi = sorted((y + out * r * 0.45, y + out * r * 0.56))
        self.box((x - r * 0.75, lo, z - r * 0.12), (x + r * 0.75, hi, z + r * 0.12), slot)

    def build(self, origin=(0, 0, 0), smooth=True):
        bmesh.ops.translate(self.bm, vec=-Vector(origin), verts=self.bm.verts)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        for p in me.polygons:
            p.use_smooth = smooth
        if smooth:
            me.set_sharp_from_angle(angle=math.radians(38))     # crisp machined edges, round faces
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.location = Vector(origin)
        return ob


def round_x(x0, x1, r, k=0.003):
    """Lathe profile of a disc from x0 to x1 with its edges rounded over by k."""
    d = 1 if x1 > x0 else -1
    pts = [(x0, 1e-5)]
    for i in range(5):
        a = math.pi / 2 * i / 4
        pts.append((x0 + d * k * (1 - math.cos(a)), r - k * (1 - math.sin(a))))
    for i in range(5):
        a = math.pi / 2 * i / 4
        pts.append((x1 - d * k * (1 - math.sin(a)), r - k * (1 - math.cos(a))))
    return pts + [(x1, 1e-5)]


def palette(body_c, acc_c):
    return (material("R_Body", body_c, 0.38, 0.35), material("R_Accent", acc_c, 0.35, 0.35), material("R_Steel", (0.78, 0.78, 0.76), 0.25, 0.4),
            material("R_Dark", (0.10, 0.10, 0.11), 0.75), material("R_Line", (0.86, 0.88, 0.80), 0.5), material("R_Core", (0.16, 0.12, 0.10), 0.5, 0.2))


def wound(m, axis, a0, a1, mat):
    """Line laid on the spool: radius 1, with the ridges its turns make."""
    n = 26
    m.lathe(axis, [(a0, 1e-5)] + [(a0 + (a1 - a0) * k / n, 1.0 if k % 2 else 0.972) for k in range(n + 1)] + [(a1, 1e-5)], (0, 0, 0), mat, 40)


def spinning(body_c, acc_c):
    """Shaped after real spinning reels: a swept stem, a round gearbox with a screwed side
    cover, a cupped rotor with two arms, a thick bail wire with a line roller, a skirted
    spool with drilled holes, a ribbed drag knob and a crank with a round knob. Keep the
    foot, the spool's span along X (0.036 to 0.068) and the handle knob where they are:
    fishing_rod.gd leans on them."""
    body, acc, steel, dark, line, core = palette(body_c, acc_c)
    obs = []
    b = Mesh("Body")
    # foot: thin and long, feathered out at both ends to slide under the rod's hoods
    b.limb([(-0.036, 0, 0.0995), (-0.026, 0, 0.0990), (-0.008, 0, 0.0980), (0.006, 0, 0.0975), (0.020, 0, 0.0980), (0.038, 0, 0.0990), (0.049, 0, 0.0995)],
           [(0.010, 0.0018), (0.014, 0.004), (0.0155, 0.007), (0.016, 0.009), (0.0155, 0.007), (0.014, 0.004), (0.010, 0.0018)], body)
    # the stem: one swept arm from the foot down and back to the gearbox
    n = 12
    pts, sz = [], []
    for k in range(n + 1):
        t = k / n
        pts.append((0.006 - 0.030 * t + 0.011 * math.sin(t * math.pi), 0, 0.097 - 0.076 * t))
        flare = (2 * t - 1) ** 4
        sz.append((0.0095 + 0.006 * flare, 0.013 + 0.012 * flare))
    b.limb(pts, sz, body, segs=18)
    # gearbox: a round housing, a screwed cover each side, a nose running to the rotor
    b.lathe("Y", round_x(-0.0165, 0.0165, 0.029, 0.006), (-0.022, 0, -0.002), body, 48)
    for s_ in (-1, 1):
        b.lathe("Y", [(s_ * 0.0160, 0.0235), (s_ * 0.0185, 0.0235), (s_ * 0.0195, 0.0225), (s_ * 0.0195, 0.0175), (s_ * 0.0185, 0.0165), (s_ * 0.0185, 0.0115), (s_ * 0.0205, 0.0100), (s_ * 0.0235, 0.0095), (s_ * 0.0240, 0.0085), (s_ * 0.0240, 1e-5)], (-0.022, 0, -0.002), acc, 44)
        for k in range(3):
            a_ = math.tau * k / 3 + 0.5
            b.screw((-0.022 + 0.0203 * math.cos(a_), s_ * 0.0193, -0.002 + 0.0203 * math.sin(a_)), s_, 0.0019, steel, dark)
    b.lathe("X", [(-0.024, 0.023), (-0.010, 0.0225), (0.000, 0.0215), (0.006, 0.0215), (0.008, 0.0225), (0.012, 0.0225), (0.013, 0.021), (0.013, 1e-5)], (0, 0, 0), body, 40)
    b.lathe("X", [(-0.036, 0.0215), (-0.046, 0.0175), (-0.050, 0.0150), (-0.051, 0.0150), (-0.0515, 0.0135), (-0.056, 0.0115), (-0.058, 0.0085), (-0.0585, 1e-5)], (0, 0, -0.002), acc, 32)
    b.lathe("Y", [(-0.0335, 1e-5), (-0.0335, 0.0052), (-0.030, 0.0058), (-0.024, 0.0062), (0.024, 0.0062), (0.028, 0.0070), (0.031, 0.0070), (0.032, 0.0058), (0.032, 1e-5)], (-0.018, 0, 0), steel, 24)
    b.limb([(-0.034, 0.0, -0.027), (-0.038, 0.0, -0.032), (-0.040, 0.0, -0.034)], [(0.006, 0.005), (0.0055, 0.004), (0.007, 0.003)], dark)   # anti-reverse lever
    obs.append(b.build())
    r = Mesh("Rotor")
    r.lathe("X", [(0.0125, 1e-5), (0.0125, 0.0225), (0.014, 0.0250), (0.017, 0.0262), (0.026, 0.0262), (0.028, 0.0250), (0.028, 1e-5)], (0, 0, 0), acc, 44)
    # two arms reaching forward either side of the spool; they carry the bail
    for s_ in (-1, 1):
        r.limb([(0.015, 0, s_ * 0.0240), (0.024, 0, s_ * 0.0285), (0.034, 0, s_ * 0.0312), (0.044, 0, s_ * 0.0318), (0.053, 0, s_ * 0.0312)],
               [(0.020, 0.004), (0.017, 0.0055), (0.013, 0.0052), (0.011, 0.0048), (0.0095, 0.0040)], acc)
        r.lathe("Z", [(s_ * 0.0325, 1e-5), (s_ * 0.0325, 0.0052), (s_ * 0.0352, 0.0052), (s_ * 0.0362, 0.0042), (s_ * 0.0362, 1e-5)], (0.050, 0, 0), steel, 20)
    arc = [(0.050, 0.0, 0.0345)]
    for k in range(25):
        a_ = math.pi * k / 24
        arc.append((0.054 + 0.016 * math.sin(a_), -0.0385 * math.sin(a_), 0.0345 * math.cos(a_)))   # (round the near side)
    arc.append((0.050, 0.0, -0.0345))
    r.sweep(arc, 0.0016, steel, 12)
    r.lathe("Y", [(-0.0085, 1e-5), (-0.0085, 0.0030), (-0.0075, 0.0040), (-0.0050, 0.0030), (-0.0025, 0.0040), (-0.0015, 0.0030), (-0.0015, 1e-5)], (0.0545, 0, 0.0335), steel, 18)   # line roller
    obs.append(r.build())
    sp = Mesh("Spool")
    sp.cyl("X", 0.036, 0.068, (0, 0, 0), SPIN_ARBOR, core, 32)   # dark core: shows when the line runs low
    sp.lathe("X", [(0.0285, 1e-5), (0.0285, 0.0235), (0.0295, 0.0245), (0.0385, 0.0245), (0.0395, 0.0252), (0.0405, 0.0252), (0.0410, 0.0243), (0.0410, 1e-5)], (0, 0, 0), acc, 48)   # skirt
    for k in range(12):                                                     # drilled round the skirt
        a_ = math.tau * k / 12
        c, q = math.cos(a_), math.sin(a_)
        sp.tube((0.034, 0.0235 * c, 0.0235 * q), (0.034, 0.02475 * c, 0.02475 * q), 0.0027, dark, 12)
    L = SPIN_LIP
    sp.lathe("X", [(0.0635, 1e-5), (0.0635, L - 0.001), (0.0645, L + 0.0012), (0.0660, L + 0.0016), (0.0675, L + 0.0005), (0.0690, L - 0.0040), (0.0690, 0.0150), (0.0675, 0.0140), (0.0675, 1e-5)], (0, 0, 0), steel, 48)
    obs.append(sp.build())
    ln = Mesh("Line")
    wound(ln, "X", 0.0410, 0.0635, line)
    obs.append(ln.build(smooth=True))
    dg = Mesh("Drag")
    dg.lathe("X", [(0.0675, 1e-5), (0.0675, 0.0128), (0.0700, 0.0132), (0.0765, 0.0122), (0.0790, 0.0105), (0.0795, 0.0080), (0.0795, 1e-5)], (0, 0, 0), dark, 36)
    dg.lathe("X", [(0.0790, 0.0072), (0.0806, 0.0068), (0.0812, 0.0050), (0.0812, 1e-5)], (0, 0, 0), acc, 28)
    for k in range(12):
        a_ = math.tau * k / 12
        c, q = math.cos(a_), math.sin(a_)
        dg.tube((0.0690, 0.0131 * c, 0.0131 * q), (0.0772, 0.0118 * c, 0.0118 * q), 0.0013, dark, 8)
    obs.append(dg.build())
    h = Mesh("Handle")
    hy = -0.034
    h.lathe("Y", [(hy + 0.0030, 1e-5), (hy + 0.0030, 0.0075), (hy - 0.0040, 0.0075), (hy - 0.0055, 0.0065), (hy - 0.0055, 1e-5)], (-0.018, 0, 0), body, 28)   # hub, on the end of the shaft
    h.lathe("Y", [(hy - 0.0055, 0.0040), (hy - 0.0070, 0.0036), (hy - 0.0074, 1e-5)], (-0.018, 0, 0), steel, 20)
    arm, asz = [], []
    for k in range(11):
        t = k / 10
        arm.append((-0.018, hy - 0.0010 - 0.0060 * t * t * (3 - 2 * t), 0.048 * t - 0.001))
        asz.append((0.0105 - 0.0035 * math.sin(t * math.pi), 0.0052 - 0.0014 * t))
    h.limb(arm, asz, body, side=(1, 0, 0), segs=16)
    h.lathe("Y", [(hy - 0.0040, 1e-5), (hy - 0.0040, 0.0050), (hy - 0.0105, 0.0050), (hy - 0.0105, 1e-5)], (-0.018, 0, 0.046), steel, 20)
    h.lathe("Y", [(hy - 0.0100, 1e-5), (hy - 0.0100, 0.0055), (hy - 0.0120, 0.0085), (hy - 0.0155, 0.0105), (hy - 0.0195, 0.0108), (hy - 0.0230, 0.0095), (hy - 0.0250, 0.0065), (hy - 0.0255, 1e-5)], (-0.018, 0, 0.046), dark, 32)   # round knob
    h.lathe("Y", [(hy - 0.0250, 0.0040), (hy - 0.0260, 0.0036), (hy - 0.0262, 1e-5)], (-0.018, 0, 0.046), acc, 20)
    obs.append(h.build(origin=(-0.018, hy, 0)))
    return obs


def baitcaster(body_c, acc_c):
    """A round baitcaster: domed, screwed side plates, a pillared frame, a level wind on
    its worm, a star drag and a double crank with turned knobs."""
    body, acc, steel, dark, line, core = palette(body_c, acc_c)
    obs = []
    b = Mesh("Body")
    for s in (-1, 1):
        b.lathe("Y", [(s * 0.0255, 1e-5), (s * 0.0255, 0.0285), (s * 0.0265, 0.0295), (s * 0.0300, 0.0295), (s * 0.0312, 0.0285), (s * 0.0312, 0.0265), (s * 0.0325, 0.0255), (s * 0.0345, 0.0225), (s * 0.0358, 0.0170), (s * 0.0362, 0.0110), (s * 0.0362, 1e-5)], (0, 0, 0), body, 52)
        b.lathe("Y", [(s * 0.0262, 0.0299), (s * 0.0262, 0.0303), (s * 0.0290, 0.0303), (s * 0.0290, 0.0299)], (0, 0, 0), steel, 52)
        for k in range(4):
            a_ = math.tau * k / 4 + 0.6
            b.screw((0.0252 * math.cos(a_), s * 0.0318, 0.0252 * math.sin(a_)), s, 0.0021, steel, dark)
    b.lathe("Y", [(-0.0360, 0.0130), (-0.0372, 0.0125), (-0.0376, 0.0100), (-0.0376, 1e-5)], (0, 0, 0), acc, 36)        # the palm side's badge
    b.lathe("Y", [(-0.0374, 0.0055), (-0.0400, 0.0050), (-0.0404, 1e-5)], (0, 0, 0), steel, 24)                          # spool tension cap
    for x, z in ((0.0235, -0.0165), (-0.0245, -0.0120), (-0.0200, 0.0205)):                                                # the frame's pillars
        b.tube((x, -0.0265, z), (x, 0.0265, z), 0.0026, steel, 16)
    b.limb([(-0.0235, -0.0262, 0.0225), (-0.0240, 0, 0.0235), (-0.0235, 0.0262, 0.0225)], (0.0125, 0.0055), acc, side=(1, 0, 0.45))  # thumb bar
    # level wind: a worm and its guard across the front, the carriage with its eye
    worm = [(-0.0262 + 0.0524 * k / 40, 0.0027 if k % 2 else 0.0019) for k in range(41)]
    b.lathe("Y", [(-0.0262, 1e-5)] + worm + [(0.0262, 1e-5)], (0.0325, 0, -0.0040), steel, 14)
    b.tube((0.0345, -0.0265, 0.0060), (0.0345, 0.0265, 0.0060), 0.0014, steel, 10)
    for s in (-1, 1):
        b.limb([(0.018, s * 0.0285, 0.002), (0.028, s * 0.0280, 0.002), (0.0365, s * 0.0275, 0.001)], [(0.0045, 0.024), (0.0042, 0.018), (0.0035, 0.010)], body)
    b.limb([(0.0335, 0.004, -0.0090), (0.0340, 0.004, 0.0), (0.0350, 0.004, 0.0110)], [(0.0090, 0.0065), (0.0085, 0.0060), (0.0070, 0.0040)], dark)
    b.lathe("X", [(0.0350, 0.0016), (0.0350, 0.0034), (0.0392, 0.0034), (0.0392, 0.0016)], (0, 0.004, 0.0080), steel, 18)
    # foot: curved to the rod seat, on a short riveted stand
    b.limb([(-0.034, 0, -0.0345), (-0.022, 0, -0.0335), (0.0, 0, -0.0320), (0.024, 0, -0.0335), (0.042, 0, -0.0345)], [(0.011, 0.0016), (0.0165, 0.0030), (0.019, 0.0040), (0.0165, 0.0030), (0.011, 0.0016)], steel)
    b.limb([(0.002, 0, -0.0330), (0.002, 0, -0.0250), (0.002, 0, -0.0215)], [(0.018, 0.020), (0.030, 0.015), (0.053, 0.013)], body)
    b.lathe("Y", [(0.0355, 0.0090), (0.0378, 0.0085), (0.0378, 0.0052), (0.0480, 0.0048), (0.0480, 1e-5)], (0, 0, 0), steel, 26)   # handle shaft
    obs.append(b.build())
    sp = Mesh("Spool")
    sp.cyl("Y", -0.025, 0.025, (0, 0, 0), CAST_ARBOR, core, 28)   # dark core: shows when the line runs low
    for s in (-1, 1):
        sp.lathe("Y", [(s * 0.0217, 1e-5), (s * 0.0217, CAST_LIP), (s * 0.0225, CAST_LIP + 0.0016), (s * 0.0240, CAST_LIP + 0.0016), (s * 0.0248, CAST_LIP), (s * 0.0248, 1e-5)], (0, 0, 0), acc, 40)
    for k in range(5):                                                      # spokes in the flange, so it reads as turning
        a = math.tau * k / 5
        sp.box((0.012 * math.cos(a) - 0.002, -0.0258, 0.012 * math.sin(a) - 0.002), (0.012 * math.cos(a) + 0.002, -0.0248, 0.012 * math.sin(a) + 0.002), dark)
    obs.append(sp.build())
    ln = Mesh("Line")
    wound(ln, "Y", -0.0215, 0.0215, line)
    obs.append(ln.build())
    dg = Mesh("Drag")
    dg.lathe("Y", [(0.0382, 1e-5), (0.0382, 0.0080), (0.0424, 0.0070), (0.0424, 1e-5)], (0, 0, 0), steel, 24)
    for k in range(5):                                                      # the star: five curved arms with a ball at each tip
        a = math.tau * k / 5
        dg.limb([(q * math.cos(a), 0.0400 + 0.10 * (q - 0.005) , q * math.sin(a)) for q in (0.005, 0.010, 0.015, 0.0185)], [(0.0030, 0.0080), (0.0026, 0.0052), (0.0026, 0.0042), (0.0030, 0.0050)], steel, side=(0, 1, 0), segs=12)
    obs.append(dg.build())
    h = Mesh("Handle")
    arm, asz = [], []
    for k in range(17):
        t = k / 8 - 1
        arm.append((0.034 * t, 0.0440 + 0.0050 * t * t, 0))
        asz.append((0.0075 + 0.0030 * math.exp(-(t * 4) ** 2) - 0.0012 * abs(t), 0.0030))
    h.limb(arm, asz, steel, side=(0, 0, 1), segs=14)
    h.lathe("Y", [(0.0425, 1e-5), (0.0425, 0.0062), (0.0475, 0.0062), (0.0490, 0.0048), (0.0490, 1e-5)], (0, 0, 0), acc, 6)     # the nut
    for s in (-1, 1):
        x = s * 0.0315
        h.cyl("Y", 0.0470, 0.0520, (x, 0, 0), 0.0026, steel, 14)
        h.lathe("Y", [(0.0510, 1e-5), (0.0510, 0.0048), (0.0530, 0.0070), (0.0560, 0.0078), (0.0600, 0.0066), (0.0640, 0.0074), (0.0665, 0.0068), (0.0675, 0.0045), (0.0675, 1e-5)], (x, 0, 0), dark, 28)
        h.lathe("Y", [(0.0672, 0.0030), (0.0680, 0.0026), (0.0681, 1e-5)], (x, 0, 0), acc, 16)
    obs.append(h.build(origin=(0, 0.044, 0)))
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
