"""Builds the angler's tent: a two-person A-frame in waxed green canvas (Booker,
2026-12-15: a defined door flap, tent poles, guy lines). Exports
assets/models/camp/tent.glb with three nodes:

    Tent_Canvas   the fly, back wall, door flaps (one tied back, one closed), the floor
                  and the dark inside, the ridge seam and the door's zip
    Tent_Poles    an upright pole at each end, poking through the ridge with a cap
    Tent_Lines    guy lines from the pole tips and the sides out to stakes, the stakes,
                  and the pegs at the corners

Sizes are in real metres (2.1 m long, 1.5 m wide, 1.05 m to the ridge); the origin is
on the ground in the middle. Blender is Z up; glTF turns that into Godot's Y up, so
Blender (x, y, z) arrives as Godot (x, z, -y): the door, at Blender -Y, faces Godot +Z.

    blender -b --factory-startup --python tools/blender/build_tent.py
"""
import bpy, bmesh, os, math
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "models", "camp", "tent.glb")

L, W, H = 2.1, 1.5, 1.05     # length (Y), width at the ground (X), ridge height
SAG = 0.045                  # the ridge dips this much between the poles
BELLY = 0.06                 # the panels sag in between ridge and ground
SEG_L, SEG_H = 8, 5          # panel subdivisions along the tent and up a side
WALL = 0.1                   # the floor's sewn-in "bathtub" lip, up the sides


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def material(name, hexcol, rough=0.85, metal=0.0, two_sided=True):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*srgb(hexcol), 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    m.use_backface_culling = not two_sided
    return m


CANVAS = material("Tent_Canvas", "#3e6648")
CANVAS_DARK = material("Tent_CanvasDark", "#2f5038")     # the door flaps, a shade off the fly
TRIM = material("Tent_Trim", "#b9ab82")                  # webbing tape on the seams and door edges
ZIP = material("Tent_Zip", "#232a22")                    # the zip and the tie-back
INSIDE = material("Tent_Inside", "#1c2a20", 1.0)        # the shadowed inside, seen through the door
FLOOR = material("Tent_Floor", "#4a4437", 0.9)           # tarp floor
POLE = material("Tent_Pole", "#8a8a84", 0.4, 0.7, False)
CAP = material("Tent_Cap", "#6e3b2a", 0.7, 0.0, False)
ROPE = material("Tent_Rope", "#e2dccb", 0.9, 0.0, False)
STAKE = material("Tent_Stake", "#a8a49a", 0.45, 0.6, False)


class Mesh:
    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def slot(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def face(self, pts, mat):
        vs = [self.bm.verts.new(Vector(p)) for p in pts]
        f = self.bm.faces.new(vs)
        f.material_index = self.slot(mat)
        return f

    def grid(self, fn, nu, nv, mat):
        """A sheet from fn(u, v) over u, v in 0..1."""
        rows = [[self.bm.verts.new(Vector(fn(i / nu, j / nv))) for i in range(nu + 1)] for j in range(nv + 1)]
        s = self.slot(mat)
        for j in range(nv):
            for i in range(nu):
                f = self.bm.faces.new((rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]))
                f.material_index = s

    def rod(self, a, b, r, mat, segs=6):
        a, b = Vector(a), Vector(b)
        d = b - a
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=d.length)
        q = Vector((0, 0, 1)).rotation_difference(d.normalized())
        M = Matrix.Translation((a + b) / 2) @ q.to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=M, verts=res["verts"])
        s = self.slot(mat)
        for f in {f for v in res["verts"] for f in v.link_faces}:
            f.material_index = s

    def cone(self, a, b, r0, r1, mat, segs=6):
        a, b = Vector(a), Vector(b)
        d = b - a
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r0, radius2=r1, depth=d.length)
        q = Vector((0, 0, 1)).rotation_difference(d.normalized())
        M = Matrix.Translation((a + b) / 2) @ q.to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=M, verts=res["verts"])
        s = self.slot(mat)
        for f in {f for v in res["verts"] for f in v.link_faces}:
            f.material_index = s

    def build(self, smooth=False):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=0.0005)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        for p in me.polygons:
            p.use_smooth = smooth
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def ridge_z(y):
    """The ridge line: full height at the poles, dipping between them."""
    t = y / (L / 2)
    return H - SAG * (1.0 - t * t)


def side(sx, u, v, inset=0.0):
    """A point on a roof panel: u along the tent (0 front .. 1 back), v from the ground
    (0) to the ridge (1); sx = -1 left, +1 right. The canvas bellies in a little."""
    y = -L / 2 + u * L
    top = ridge_z(y)
    x = sx * (W / 2) * (1.0 - v)
    z = WALL + (top - WALL) * v
    # sag inward, most in the middle of the panel; none at the poles, ridge or ground
    belly = BELLY * math.sin(math.pi * v) * math.sin(math.pi * u) ** 0.6
    x -= sx * belly
    z -= belly * 0.5
    x -= sx * inset
    return (x, y, z)


def build_canvas():
    m = Mesh("Tent_Canvas")
    for sx in (-1, 1):
        # the fly: from the bathtub lip to the ridge
        m.grid(lambda u, v, sx=sx: side(sx, u, v), SEG_L, SEG_H, CANVAS)
        # the bathtub lip of the floor, up the sides
        m.grid(lambda u, v, sx=sx: (sx * W / 2, -L / 2 + u * L, v * WALL), SEG_L, 1, FLOOR)
        # the same panels a hair inside, dark: what you see of the inside through the door
        m.grid(lambda u, v, sx=sx: side(sx, u, v, 0.012), SEG_L, SEG_H, INSIDE)
    # floor and its lip at the ends
    m.face(((-W / 2, -L / 2, 0.01), (W / 2, -L / 2, 0.01), (W / 2, L / 2, 0.01), (-W / 2, L / 2, 0.01)), FLOOR)
    for y in (-L / 2, L / 2):
        m.face(((-W / 2, y, 0.0), (W / 2, y, 0.0), (W / 2, y, WALL), (-W / 2, y, WALL)), FLOOR)
    # back wall: a triangle, a little slack
    yb = L / 2
    m.face(((-W / 2, yb, WALL), (W / 2, yb, WALL), (0.0, yb, ridge_z(yb))), CANVAS)
    m.face(((-W / 2 + 0.03, yb - 0.012, WALL), (W / 2 - 0.03, yb - 0.012, WALL), (0.0, yb - 0.012, ridge_z(yb) - 0.03)), INSIDE)
    # the door: two flaps meeting on a zip down the middle. The left flap hangs closed;
    # the right is rolled back and tied to the side of the fly.
    yf = -L / 2
    top = ridge_z(yf)
    m.face(((-W / 2, yf, WALL), (0.0, yf - 0.004, WALL + 0.01), (0.0, yf - 0.004, top - 0.02)), CANVAS_DARK)
    # the open doorway shows the inside: a dark triangle set back a little
    m.face(((0.0, yf + 0.25, WALL), (W / 2 - 0.05, yf + 0.25, WALL), (0.0, yf + 0.25, top - 0.06)), INSIDE)
    # the rolled flap: a fat roll running from the ridge down the right-hand door edge
    # to the ground, lying against the fly
    roll_top = Vector((0.06, yf - 0.02, top - 0.07))
    roll_bot = Vector((W / 2 - 0.02, yf - 0.03, WALL + 0.06))
    m.rod(roll_top, roll_bot, 0.045, CANVAS_DARK, 8)
    # its tie, round the middle of the roll
    mid = roll_top.lerp(roll_bot, 0.5)
    m.rod(mid + Vector((0.0, -0.05, 0.0)), mid + Vector((0.0, 0.05, 0.0)), 0.05, ZIP, 8)
    # the zip down the closed flap's edge, and the door's border tape
    m.rod((0.0, yf - 0.012, WALL + 0.01), (0.0, yf - 0.012, top - 0.02), 0.011, ZIP, 4)
    m.rod((W / 2, yf - 0.006, WALL), (0.02, yf - 0.006, top - 0.02), 0.009, TRIM, 4)   # tape round the open side
    m.rod((-W / 2, yf - 0.006, WALL), (0.0, yf - 0.006, top - 0.02), 0.009, TRIM, 4)
    # the ridge seam, and seams down the panels at the poles
    prev = None
    for i in range(SEG_L + 1):
        y = -L / 2 + L * i / SEG_L
        p = Vector((0.0, y, ridge_z(y) + 0.008))
        if prev is not None:
            m.rod(prev, p, 0.012, TRIM, 4)
        prev = p
    for sx in (-1, 1):
        for y in (-L / 2, L / 2):
            m.rod((sx * W / 2, y, WALL), (0.0, y, ridge_z(y)), 0.009, TRIM, 4)
        m.rod((sx * W / 2, -L / 2, WALL), (sx * W / 2, L / 2, WALL), 0.009, TRIM, 4)   # where the fly meets the floor
    return m.build(True)


def stake_at(m, x, y):
    m.cone((x, y, -0.12), (x, y, 0.07), 0.004, 0.012, STAKE, 5)
    m.rod((x - 0.03, y, 0.06), (x + 0.03, y, 0.06), 0.008, STAKE, 4)     # the hook


def build_poles():
    m = Mesh("Tent_Poles")
    for y in (-L / 2 - 0.01, L / 2 + 0.01):
        m.rod((0.0, y, 0.0), (0.0, y, H + 0.09), 0.014, POLE, 8)
        m.cone((0.0, y, H + 0.09), (0.0, y, H + 0.13), 0.02, 0.008, CAP, 8)   # the pin through the grommet
        m.rod((0.0, y, 0.0), (0.0, y, 0.03), 0.03, POLE, 8)                    # foot plate
    return m.build(True)


def build_lines():
    m = Mesh("Tent_Lines")
    r = 0.011
    # from each pole tip, two lines splayed out ahead of / behind the tent
    for sy in (-1, 1):
        tip = Vector((0.0, sy * (L / 2 + 0.01), H + 0.08))
        for sx in (-1, 1):
            s = Vector((sx * 0.45, sy * (L / 2 + 0.95), 0.06))
            m.rod(tip, s, r, ROPE, 4)
            stake_at(m, s.x, s.y)
    # from loops halfway up each side, straight out to a stake
    for sx in (-1, 1):
        for u in (0.3, 0.7):
            a = Vector(side(sx, u, 0.45))
            s = Vector((sx * (W / 2 + 0.6), a.y, 0.06))
            m.rod(a, s, r, ROPE, 4)
            stake_at(m, s.x, s.y)
    # pegs through the floor's corner loops and along the sides
    for sx in (-1, 1):
        for y in (-L / 2, 0.0, L / 2):
            x = sx * (W / 2 + 0.05)
            m.rod((sx * W / 2, y, 0.02), (x, y, 0.02), r, ROPE, 4)
            stake_at(m, x, y)
    return m.build()


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    obs = [build_canvas(), build_poles(), build_lines()]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB", export_apply=True, export_yup=True)
    print("exported", OUT)


main()
