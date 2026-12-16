"""Builds the fish log: a leather field journal that the fish log menu opens in 3D
(scripts/ui/book_view.gd). Exports assets/models/book/fish_log.glb with two nodes:

    Book_Back   back cover, the right-hand block of pages and the spine strip, lying
                open to the right of the spine (x >= 0), origin on the spine at the floor
    Book_Front  front cover and the left-hand block of pages, lying open to the left
                (x <= 0), origin on the spine at the height of the closed book's middle,
                so turning it half a turn about the spine shuts the book

The pages' writing is not in the model: book_view.gd lays the journal pages (drawn
live by the fish log menu) over the tops of the two page blocks. Sizes in metres; a
page is PAGE_W x PAGE_H. Blender Z up becomes Godot Y up (Blender (x, y, z) -> Godot
(x, z, -y)), so the spine runs along Blender Y.

    blender -b --factory-startup --python tools/blender/build_book.py
"""
import bpy, bmesh, os, math
from mathutils import Vector

ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "models", "book", "fish_log.glb")

PAGE_W, PAGE_H = 0.150, 0.158       # one page (216 x 228 canvas units, same shape)
COVER_W, COVER_H = 0.160, 0.172
COVER_T = 0.004
BLOCK_T = 0.0105                    # one half's stack of pages
TOP = COVER_T + BLOCK_T             # page surface height (keep in step with book_view.gd)
HINGE = TOP + 0.0004                # Book_Front's pivot height


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def material(name, hexcol, rough=0.8):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*srgb(hexcol), 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    return m


LEATHER = material("BK_Leather", "#4a3022", 0.75)
LEATHER_DARK = material("BK_LeatherDark", "#3f281c", 0.8)
STITCH = material("BK_Stitch", "#c9b48a", 0.9)
PAGES = material("BK_PageEdge", "#d3c8aa", 0.95)
PAGE_TOP = material("BK_PageTop", "#dcd2b6", 0.95)
BAND = material("BK_Band", "#2a2420", 0.6)
RIBBON = material("BK_Ribbon", "#6a2e24", 0.7)


class Mesh:
    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def box(self, lo, hi, mat):
        r = bmesh.ops.create_cube(self.bm, size=1.0)
        for v in r["verts"]:
            v.co = Vector(tuple(lo[i] + (v.co[i] + 0.5) * (hi[i] - lo[i]) for i in range(3)))
        if mat not in self.mats:
            self.mats.append(mat)
        s = self.mats.index(mat)
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f.material_index = s

    def build(self, origin=(0, 0, 0), bevel=0.0):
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
        return ob


def half(m, side):
    """One half of the open book: side +1 the back (right), -1 the front (left)."""
    def X(a, b):
        return (min(side * a, side * b), max(side * a, side * b))
    hh = COVER_H / 2
    x0, x1 = X(0.002, COVER_W)
    m.box((x0, -hh, 0.0), (x1, hh, COVER_T), LEATHER)
    # the pages: a stack set in from the cover's edges, the writing surface on top
    px0, px1 = X(0.004, 0.004 + PAGE_W)
    m.box((px0, -PAGE_H / 2, COVER_T), (px1, PAGE_H / 2, TOP - 0.0003), PAGES)
    m.box((px0, -PAGE_H / 2, TOP - 0.0003), (px1, PAGE_H / 2, TOP), PAGE_TOP)
    # stitching round the cover's outside (the face that's on top when the book's shut)
    for k in range(int(COVER_H / 0.008)):
        y = -hh + 0.006 + k * 0.008
        sx0, sx1 = X(COVER_W - 0.006, COVER_W - 0.004)
        m.box((sx0, y, -0.0003), (sx1, y + 0.004, 0.0002), STITCH)
    for k in range(int(COVER_W / 0.008) - 1):
        x = 0.008 + k * 0.008
        for yy in (-hh + 0.004, hh - 0.006):
            ax0, ax1 = X(x, x + 0.004)
            m.box((ax0, yy, -0.0003), (ax1, yy + 0.002, 0.0002), STITCH)


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    back = Mesh("Book_Back")
    half(back, 1)
    back.box((-0.006, -COVER_H / 2, 0.0), (0.006, COVER_H / 2, COVER_T * 0.8), LEATHER_DARK)   # spine
    for s in (-1, 1):   # the ribbon marker, out of the head and the tail of the spine
        back.box((-0.002, s * COVER_H / 2, TOP - 0.0002), (0.004, s * (COVER_H / 2 + 0.016), TOP + 0.0004), RIBBON)
    front = Mesh("Book_Front")
    half(front, -1)
    # an elastic band round the front cover, near its fore edge, that shows on the shut book
    front.box((-COVER_W + 0.016, -COVER_H / 2 - 0.0006, -0.0012), (-COVER_W + 0.024, COVER_H / 2 + 0.0006, 0.0), BAND)
    obs = [back.build(bevel=0.0009), front.build(origin=(0, 0, HINGE), bevel=0.0009)]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB", export_apply=True, export_yup=True)
    print("exported", OUT)


main()
