"""Builds the things you can wear (scripts/core/wear.gd), one .glb each in
assets/models/items/gear/: the shop hangs them up and the angler puts on the same file.

    waders, rain_jacket   the angler's own clothes (angler_m_normal.glb), arms let down,
                          coloured as they come from the shop; worn, the angler uses its
                          fitted meshes instead
    rod_quiver            three rod sleeves on a canvas back panel. Z runs up the rods and
                          z 0 is where a rod's grip sits (see FishingRod), 7.5 cm apart
    big_pack              a frame-sized rucksack with a bedroll; origin at the bottom of
                          the side that lies on the back
    fanny_pack            a pouch on a belt, origin in the middle of the belt's loop, which
                          is 2 x 1 m half sizes BELT below (the game stretches it to fit)

Real metres, Z up. The parts below are made facing +X and turned as they are exported, so
in the game they face +Z, toward someone looking at the shop wall.

    blender -b --factory-startup --python tools/blender/build_wear.py
"""
import bpy, os, math
import numpy as np
from mathutils import Vector, Matrix, noise

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
K = {"RUN": False, "ROOT": ROOT, "__file__": os.path.join(HERE, "build_pack.py")}
exec(compile(open(K["__file__"], encoding="utf-8").read(), "build_pack.py", "exec"), K)
Part, squircle, circle, M = K["Part"], K["squircle"], K["circle"], K["M"]
OUT = os.path.join(ROOT, "assets", "models", "items", "gear")
ANGLER = os.path.join(ROOT, "assets", "models", "angler")
BELT = (0.13, 0.17)           # the fanny pack's loop: half depth (X), half width (Y)
TO_X = Matrix.Rotation(math.pi / 2, 4, "Z")     # front -Y -> +X


def clear():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)


def export(name, obs, turn=Matrix()):
    turn = Matrix.Rotation(-math.pi / 2, 4, "Z") @ turn      # +X -> -Y, which is +Z in Godot
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        bpy.context.view_layer.update()
        ob.data.transform(turn @ ob.matrix_world)
        ob.matrix_world = Matrix()
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_apply=True, export_yup=True, export_skins=False, export_animations=False)
    print("exported", name, sum(len(p.vertices) - 2 for p in ob.data.polygons), "tris", os.path.getsize(path) // 1024, "KB", [round(d, 2) for d in ob.dimensions])
    clear()


# ------------------------------------------------------------ the angler's own clothes

def cloth_image(tex, tint, n=512):
    """The painted texture with a cloth colour put on it, the way angler_cloth.gdshader does."""
    im = bpy.data.images.load(os.path.join(ANGLER, "tex", tex + ".png"))
    im.scale(n, n)
    px = np.empty(n * n * 4, np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(n, n, 4)
    lin = lambda c: np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    srgb = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055)
    c, a = lin(px[:, :, :3]), px[:, :, 3:]
    own = np.clip((a - 0.7) / 0.2, 0, 1)
    out = np.ones((n, n, 4), np.float32)
    out[:, :, :3] = np.clip(srgb(c * lin(np.array(tint)) * (1 - own) + c * own), 0, 1)
    out[:, :, 3] = (a[:, :, 0] > 0.3) * 1.0
    new = bpy.data.images.new("wear_" + tex, n, n, alpha=True)
    new.pixels.foreach_set(out.ravel())
    new.pack()
    return new


def garment(name, mesh, tex, tint, arms):
    bpy.ops.import_scene.gltf(filepath=os.path.join(ANGLER, "angler_m_normal.glb"))
    ob = bpy.data.objects[mesh]
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for side, s in (("Left", 1), ("Right", -1)):
        if arms:
            pb = arm.pose.bones["mixamorig:%sArm" % side]
            h = arm.matrix_world @ pb.head
            turn = Matrix.Translation(h) @ Matrix.Rotation(s * math.radians(arms), 4, "Y") @ Matrix.Translation(-h)
            pb.matrix = arm.matrix_world.inverted() @ turn @ arm.matrix_world @ pb.matrix
    bpy.context.view_layer.update()
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = bpy.data.meshes.new_from_object(ev)
    new = bpy.data.objects.new(name, me)
    mw = ob.matrix_world.copy()
    bpy.context.scene.collection.objects.link(new)
    new.matrix_world = mw
    while len(me.uv_layers) > 1:
        me.uv_layers.remove(me.uv_layers[-1])
    m = bpy.data.materials.new("wear_" + name)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = cloth_image(tex, tint)
    cut = nt.nodes.new("ShaderNodeMath")       # (a hard edge: exported as an alpha mask)
    cut.operation = "GREATER_THAN"
    cut.inputs[1].default_value = 0.5
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(t.outputs["Alpha"], cut.inputs[0])
    nt.links.new(cut.outputs[0], b.inputs["Alpha"])
    b.inputs["Roughness"].default_value = 0.95
    me.materials.clear()
    me.materials.append(m)
    for o in list(bpy.data.objects):
        if o is not new:
            bpy.data.objects.remove(o, do_unlink=True)
    # thin it out: the fitted mesh is finer than something on a hanger needs
    dec = new.modifiers.new("thin", "DECIMATE")
    dec.ratio = 0.35
    bpy.context.view_layer.update()
    pts = [new.matrix_world @ Vector(c) for c in new.bound_box]
    mid = sum(pts, Vector()) / 8
    export(name, [new], TO_X @ Matrix.Translation(-mid))


# ------------------------------------------------------------ carried gear

def quiver():
    p = Part("rod_quiver")
    # the panel against the back, gently padded
    rings = []
    for z, w, d in ((-0.35, 0.001, 0.001), (-0.345, 0.20, 0.016), (-0.33, 0.232, 0.024), (-0.2, 0.236, 0.026), (0.0, 0.226, 0.026), (0.14, 0.205, 0.024), (0.17, 0.19, 0.018), (0.175, 0.001, 0.001)):
        rings.append([Vector((x, y, z)) + noise.noise_vector(Vector((x, y, z)) * 18) * 0.003 for y, x in squircle(w, d, 32, 5)])
    p.loft(rings, "canvas", 2.0, 3.2)
    for y in (-0.075, 0.0, 0.075):          # the sleeves the rod butts drop into
        r = 0.031
        prof = [(0.001, -0.338), (r * 0.85, -0.336), (r, -0.325), (r * 1.03, -0.2), (r, -0.095), (r * 1.08, -0.085), (r * 1.08, -0.07)]
        p.revolve(prof, "canvas", 16, 0.8, 3.2, Matrix.Translation((0.030, y, 0)))
        p.revolve([(r * 1.08, -0.07), (r * 0.9, -0.07), (r * 0.8, -0.12), (0.001, -0.14)], "inside", 16, 0.8, 3.2, Matrix.Translation((0.030, y, 0)))
        p.revolve([(r * 0.8, -0.342), (r * 1.06, -0.334), (r * 1.06, -0.30), (r * 0.98, -0.298)], "leather", 16, 0.8, 5.0, Matrix.Translation((0.030, y, 0)))
        ring = [Vector((0.028 + 0.019 * math.cos(t), y + 0.019 * math.sin(t), 0.125)) for t in circle(14)]
        p.tube(ring + [ring[0]], 0.0045, "leather", 6, caps=False)      # and the loops that hold the blanks
    p.box((0.008, -0.105, 0.112), (0.014, 0.105, 0.138), "leather")
    p.box((0.060, -0.112, -0.215), (0.065, 0.112, -0.193), "leather")
    K["buckle"](p, 0.0, 0.0, 0.0, 0.0001, 0.0001)                      # (keeps brass in the set)
    return p.build()


def big_pack():
    bag, flap = K["build_bag"](), K["build_flap"]()
    flap.location = (0, K["BD"] / 2 * 0.94, K["BH"])
    p = Part("extras")
    BW, BD, BH = K["BW"], K["BD"], K["BH"]
    # a bedroll strapped on top
    L, R = 0.40, 0.062
    z, y = BH + 0.03 + R, 0.005
    rings = []
    for k in range(13):
        x = -L / 2 + L * k / 12
        pinch = 1.0 - 0.10 * (math.exp(-((x - 0.11) / 0.018) ** 2) + math.exp(-((x + 0.11) / 0.018) ** 2))
        rings.append([(x, y + math.cos(t) * R * pinch, z + math.sin(t) * R * pinch) for t in circle(20)])
    p.loft(rings, "blanket", 1.0, 3.0, ("roll", "roll"))
    for x in (-0.11, 0.11):
        ring = [(x, y + math.cos(t) * R * 0.95, z + math.sin(t) * R * 0.95) for t in circle(18)]
        K["strap"](p, ring + [ring[0]], 0.02, t=0.003)
    # taller side pockets over the small ones, and a wider front one above the pouch
    for s in (-1, 1):
        K["pod"](p, (s * (BW / 2 + 0.03), 0.0, 0.17), 0.085, 0.14, 0.19, "canvas", 21 + s)
        p.box((s * (BW / 2 + 0.073) - 0.003, -0.012, 0.23), (s * (BW / 2 + 0.073) + 0.003, 0.012, 0.35), "leather")
    ex = p.build()
    return [bag, flap, ex]


def fanny_pack():
    p = Part("fanny_pack")
    a, b = BELT
    rings = []
    for t in circle(48):
        c, s = math.cos(t), math.sin(t)
        o = Vector((c * b, s * a, 0)).normalized()
        q = Vector((c * a, s * b, 0))
        rings.append([q + o * 0.002 + Vector((0, 0, 0.018)), q - o * 0.002 + Vector((0, 0, 0.018)), q - o * 0.002 - Vector((0, 0, 0.018)), q + o * 0.002 - Vector((0, 0, 0.018))])
    p.loft(rings + [rings[0]], "leather", 0.3, 5.0, smooth=False)
    # the pouch: a half moon, bowed round the hips, with a zip and a small front pocket
    def pouch(x0, w, h, d, zc, mat, seed):
        rs = []
        for f, k in ((0, 0.9), (0.12, 1.0), (0.5, 1.02), (0.8, 0.94), (0.95, 0.78), (1.0, 0.5), (1.0, 0.001)):
            ring = []
            for yy, zz in squircle(w * k, h * k, 32, 2.8):
                q = Vector((x0 + d * f - 0.9 * yy * yy, yy, zc + zz - (0.10 * w if zz < 0 else 0) * (1 - (2 * yy / w) ** 2) * 0.5))
                ring.append(q + noise.noise_vector(q * 25 + Vector((seed, 0, 0))) * 0.003)
            rs.append(ring)
        p.loft(rs, mat, 2.0, 5.0)
    pouch(a - 0.004, 0.24, 0.115, 0.062, -0.005, "canvas", 1)
    pouch(a + 0.050, 0.15, 0.062, 0.026, -0.022, "canvas", 5)
    for w, x, z in ((0.19, a + 0.057, 0.040), (0.12, a + 0.077, 0.006)):
        pts = [(x - 0.9 * yy * yy, yy, z - 1.2 * yy * yy) for yy in np.linspace(-w / 2, w / 2, 9)]
        p.tube(pts, 0.0026, "brass", 6)
        p.box((x - 0.9 * w * w / 4 - 0.001, w / 2 - 0.004, z - 0.034), (x - 0.9 * w * w / 4 + 0.003, w / 2 + 0.004, z - 0.008), "leather")
    return p.build()


def main():
    clear()
    garment("waders", "Bottom_Waders", "waders", (0.46, 0.49, 0.33), 0)
    garment("rain_jacket", "Jacket_Rain", "jacket", (0.28, 0.45, 0.30), 74)
    K["make_materials"]()
    M["blanket"] = K["material"]("PK_blanket", K["tex_canvas"]("#5d3a30", "#70493c"), 0.95)
    roll = K["tex_endgrain"]()
    M["roll"] = K["material"]("PK_roll", np.clip(roll * K["rgb"]("#b8786a")[None, None, :], 0, 1), 0.95)
    export("rod_quiver", [quiver()])
    export("big_pack", big_pack(), TO_X @ Matrix.Translation((0, -K["BD"] / 2, 0)))
    export("fanny_pack", [fanny_pack()])


main()
