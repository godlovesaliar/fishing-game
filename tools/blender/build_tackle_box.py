"""Builds the tackle box the tackle menu shows: a two-sided cantilever box in moulded
olive plastic. Exports assets/models/tackle_box/tackle_box.glb with separate nodes so
the game can open it:

    TB_Base     the box and its bait well, origin at the bottom centre
    TB_Lid_R    the +Y lid half, origin on its hinge (the box's +Y top edge); opens by
    TB_Lid_L    the -Y lid half       turning about X, outward and down over the side
    TB_Tray     one cantilever tray (4 x 2 compartments), origin at its bottom centre;
                the game places four copies (two tiers, two sides) and their arms
    TB_Handle   the carry handle over the top

Sizes are in real metres (the box is 40 cm long). Blender is Z up; glTF turns that into
Godot's Y up, so Blender (x, y, z) arrives as Godot (x, z, -y).

    blender -b --factory-startup --python tools/blender/build_tackle_box.py
"""
import bpy, bmesh, os, math
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "models", "tackle_box", "tackle_box.glb")

L, D, H = 0.40, 0.22, 0.13          # base: length (X), depth (Y), height (Z)
WALL = 0.005
LID_T = 0.022
TRAY = (0.388, 0.104, 0.028)        # one tray: length, depth, height
TRAY_WALL = 0.0028


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def material(name, hexcol, rough=0.75, metal=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*srgb(hexcol), 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


PLASTIC = material("TB_Plastic", "#5f684c", 0.7)
PLASTIC_DARK = material("TB_PlasticDark", "#4c543d", 0.75)
TRAY_MAT = material("TB_TrayPlastic", "#8b936f", 0.6)
TRAY_FLOOR = material("TB_TrayFloor", "#737b5d", 0.8)
HARD = material("TB_Hardware", "#3e4236", 0.6)
METAL = material("TB_Metal", "#9a9a92", 0.35, 0.8)


class Mesh:
    """Collects boxes and cylinders into one mesh, one material slot each."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def _slot(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def box(self, lo, hi, mat):
        lo, hi = Vector(lo), Vector(hi)
        r = bmesh.ops.create_cube(self.bm, size=1.0)
        for v in r["verts"]:
            v.co = Vector((lo.x + (v.co.x + 0.5) * (hi.x - lo.x), lo.y + (v.co.y + 0.5) * (hi.y - lo.y), lo.z + (v.co.z + 0.5) * (hi.z - lo.z)))
        s = self._slot(mat)
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f.material_index = s

    def frame(self, out, z0, z1, mat, inset=0.004):
        """A band round the outside of the base, from z0 to z1 (not a slab across it)."""
        hl, hd = L / 2 + out, D / 2 + out
        il, idp = L / 2 - inset, D / 2 - inset
        self.box((-hl, -hd, z0), (hl, -idp, z1), mat)
        self.box((-hl, idp, z0), (hl, hd, z1), mat)
        self.box((-hl, -hd, z0), (-il, hd, z1), mat)
        self.box((il, -hd, z0), (hl, hd, z1), mat)

    def cyl_x(self, x0, x1, y, z, r, mat, segs=12):
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=x1 - x0)
        M = Matrix.Translation(((x0 + x1) / 2, y, z)) @ Matrix.Rotation(math.radians(90), 4, "Y")
        bmesh.ops.transform(self.bm, matrix=M, verts=res["verts"])
        s = self._slot(mat)
        for f in {f for v in res["verts"] for f in v.link_faces}:
            f.material_index = s

    def build(self, bevel=0.0015, origin=(0, 0, 0)):
        bmesh.ops.translate(self.bm, vec=-Vector(origin), verts=self.bm.verts)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.location = Vector(origin)
        if bevel > 0:
            mod = ob.modifiers.new("bevel", "BEVEL")
            mod.width = bevel
            mod.segments = 2
            mod.limit_method = "ANGLE"
        for p in me.polygons:
            p.use_smooth = False
        return ob


def build_base():
    m = Mesh("TB_Base")
    hl, hd = L / 2, D / 2
    m.box((-hl, -hd, 0.006), (hl, hd, 0.006 + 0.006), PLASTIC)                 # floor
    m.box((-hl, -hd, 0.006), (hl, -hd + WALL, H), PLASTIC)                      # long walls
    m.box((-hl, hd - WALL, 0.006), (hl, hd, H), PLASTIC)
    m.box((-hl, -hd, 0.006), (-hl + WALL, hd, H), PLASTIC)                      # end walls
    m.box((hl - WALL, -hd, 0.006), (hl, hd, H), PLASTIC)
    # a moulded rib round the outside and a lip at the top
    m.frame(0.002, 0.045, 0.052, PLASTIC_DARK)
    m.frame(0.0025, H - 0.006, H, PLASTIC_DARK)
    # feet
    for x in (-hl + 0.03, hl - 0.05):
        for y in (-hd + 0.02, hd - 0.04):
            m.box((x, y, 0.0), (x + 0.02, y + 0.02, 0.007), HARD)
    # a divider in the bait well, and the hinge knuckles along both top edges
    m.box((-0.06, -hd, 0.006), (-0.06 + 0.004, hd, 0.055), PLASTIC)
    for s in (-1, 1):
        for x0 in (-hl + 0.02, -0.03, hl - 0.07):
            m.cyl_x(x0, x0 + 0.05, s * (hd + 0.004), H + 0.002, 0.005, PLASTIC_DARK)
        # latch keepers in the middle of each long side
        m.box((-0.025, s * hd - (0.004 if s > 0 else 0.0) + (0.0 if s > 0 else -0.004) * 0, H - 0.03), (0.025, s * (hd + 0.006), H - 0.02), HARD)
    # pivots the tray arms hang from, on the inside of the end walls
    for x in (-hl + WALL, hl - WALL - 0.006):
        for y in (-0.03, 0.03):
            m.box((x, y - 0.004, 0.05), (x + 0.006, y + 0.004, 0.058), HARD)
    return m.build(0.0018)


def build_lid(side):
    """Lid half on side +1 (R) or -1 (L), origin on its hinge line."""
    name = "TB_Lid_R" if side > 0 else "TB_Lid_L"
    m = Mesh(name)
    hl, hd = L / 2, D / 2
    y_out, y_in = side * (hd + 0.0025), side * 0.0008
    y0, y1 = min(y_out, y_in), max(y_out, y_in)
    m.box((-hl - 0.0025, y0, H + 0.001), (hl + 0.0025, y1, H + LID_T), PLASTIC)
    # raised panel and grip grooves on top
    yi0, yi1 = (0.02, hd - 0.012) if side > 0 else (-hd + 0.012, -0.02)
    m.box((-hl + 0.02, yi0, H + LID_T), (hl - 0.02, yi1, H + LID_T + 0.004), PLASTIC_DARK)
    for k in range(5):
        x = -0.05 + k * 0.025
        m.box((x, yi0 + 0.01, H + LID_T + 0.004), (x + 0.008, yi1 - 0.01, H + LID_T + 0.0055), PLASTIC)
    # hinge knuckles that interleave with the base's
    for x0 in (-hl + 0.07, hl - 0.13 + 0.01):
        m.cyl_x(x0, x0 + 0.04, side * (hd + 0.004), H + 0.002, 0.005, PLASTIC_DARK)
    return m.build(0.0018, origin=(0, side * (hd + 0.004), H + 0.002))


def build_tray():
    m = Mesh("TB_Tray")
    tl, td, th = TRAY
    hl, hd = tl / 2, td / 2
    m.box((-hl, -hd, 0), (hl, hd, 0.003), TRAY_FLOOR)
    m.box((-hl, -hd, 0), (hl, -hd + TRAY_WALL, th), TRAY_MAT)
    m.box((-hl, hd - TRAY_WALL, 0), (hl, hd, th), TRAY_MAT)
    m.box((-hl, -hd, 0), (-hl + TRAY_WALL, hd, th), TRAY_MAT)
    m.box((hl - TRAY_WALL, -hd, 0), (hl, hd, th), TRAY_MAT)
    for k in (1, 2, 3):                       # dividers: 4 across, 2 deep
        x = -hl + tl * k / 4.0
        m.box((x - 0.0012, -hd, 0), (x + 0.0012, hd, th * 0.85), TRAY_MAT)
    m.box((-hl, -0.0012, 0), (hl, 0.0012, th * 0.85), TRAY_MAT)
    for x in (-hl - 0.004, hl):              # arm lugs on the ends
        m.box((x, -0.012, th * 0.3), (x + 0.004, 0.012, th * 0.8), HARD)
    return m.build(0.0008)


def build_handle():
    m = Mesh("TB_Handle")
    hl = L / 2
    for s in (-1, 1):
        x0 = s * (hl + 0.002)
        m.box((min(x0, x0 + s * 0.008), -0.008, H - 0.04), (max(x0, x0 + s * 0.008), 0.008, H + 0.045), HARD)
    m.box((-hl - 0.01, -0.006, H + 0.04), (hl + 0.01, 0.006, H + 0.05), HARD)
    m.box((-0.06, -0.011, H + 0.036), (0.06, 0.011, H + 0.056), PLASTIC_DARK)
    return m.build(0.002)


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    obs = [build_base(), build_lid(1), build_lid(-1), build_tray(), build_handle()]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB", export_apply=True, export_yup=True)
    print("exported", OUT)


main()
