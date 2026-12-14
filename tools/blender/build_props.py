"""Builds Turner Pond's one-off props and exports one .glb each to assets/models/props/.

    jeep_rusted.glb   a 1960s jeep rusting away (one in the woods, one on the bottom of the
                      Swimming Hole where Bampy lives; the game tints the sunken one)
    spillway.glb      the dam's concrete outlet box with its pipe railing (Old Fall River Rd)
    caution_sign.glb  the yellow sign by the spillway (the words are just dark bars)

One game unit is a map tile (an angler is 0.78 tall), Z up here, Y up in the file, origin on
the ground at the middle, front along +X. Flat colors, no textures: the painterly pass does
the rest. Run inside Blender, or headless with the bpy module:

    exec(open(r".../tools/blender/build_props.py").read(), {"ROOT": r"C:\\...\\fishing-game"})
    python tools/blender/build_props.py            (with bpy installed: pip install bpy)
"""
import bpy, bmesh, math, os, random
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
                     if "__file__" in globals() else r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "props")
rng = random.Random(1966)

_mats = {}


def mat(name, rgb, rough=0.9, metal=0.0):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    lin = [c ** 2.2 for c in rgb]          # colors here are picked in sRGB; Blender wants linear
    b.inputs["Base Color"].default_value = (*lin, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    _mats[name] = m
    return m


def _obj(name, bm, material, parts):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(material)
    for p in me.polygons:
        p.use_smooth = False
    parts.append(ob)
    return ob


def box(parts, material, size, loc, rot=(0, 0, 0), bevel=0.0, name="box"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES")
    ob = _obj(name, bm, material, parts)
    ob.rotation_euler = rot
    ob.location = loc
    return ob


def cyl(parts, material, r, depth, loc, rot=(0, 0, 0), seg=12, r2=None, name="cyl"):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=r if r2 is None else r2, depth=depth)
    ob = _obj(name, bm, material, parts)
    ob.rotation_euler = rot
    ob.location = loc
    return ob


def torus(parts, material, R, r, loc, rot=(0, 0, 0), seg=14, ring=6, squash=1.0, name="torus"):
    bm = bmesh.new()
    verts = []
    for i in range(seg):
        a = math.tau * i / seg
        row = []
        for j in range(ring):
            b = math.tau * j / ring
            x = (R + r * math.cos(b)) * math.cos(a)
            y = (R + r * math.cos(b)) * math.sin(a)
            z = r * math.sin(b)
            row.append(bm.verts.new((x, y, z)))
        verts.append(row)
    for i in range(seg):
        for j in range(ring):
            bm.faces.new((verts[i][j], verts[(i + 1) % seg][j], verts[(i + 1) % seg][(j + 1) % ring], verts[i][(j + 1) % ring]))
    ob = _obj(name, bm, material, parts)
    ob.rotation_euler = rot
    ob.location = loc
    ob.scale = (1, 1, squash)
    return ob


def finish(name, parts):
    """Joins the parts into one object (keeps one material slot per color) and exports it."""
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_yup=True,
                              export_apply=True, export_materials="EXPORT")
    print("wrote", path)
    bpy.data.objects.remove(ob, do_unlink=True)


# ------------------------------------------------------------------ the jeep
def build_jeep():
    P = []
    rust = mat("rust", (0.46, 0.28, 0.15))
    rust2 = mat("rust_dark", (0.29, 0.17, 0.10))
    paint = mat("paint_faded", (0.33, 0.37, 0.24))      # what's left of the army green
    rubber = mat("rubber", (0.07, 0.07, 0.07), 0.95)
    hub = mat("hub", (0.30, 0.15, 0.08), 0.7, 0.3)
    seat = mat("seat", (0.14, 0.10, 0.08))
    moss = mat("moss", (0.22, 0.34, 0.12))
    glass = mat("chrome", (0.55, 0.52, 0.48), 0.4, 0.6)
    sag = -0.035                     # the front-left wheel is gone: the body leans into it
    z0 = 0.17
    # body tub (rear), cowl, hood
    box(P, rust, (0.92, 0.62, 0.27), (-0.28, 0, z0 + 0.135), bevel=0.02, name="tub")
    box(P, rust2, (0.86, 0.54, 0.05), (-0.28, 0, z0 + 0.03), name="floor")
    box(P, paint, (0.30, 0.60, 0.08), (0.13, 0, z0 + 0.25), bevel=0.015, name="cowl")
    box(P, paint, (0.50, 0.48, 0.06), (0.47, 0, z0 + 0.255), rot=(0, 0.06, 0), bevel=0.015, name="hood")
    box(P, rust, (0.46, 0.44, 0.17), (0.47, 0, z0 + 0.14), name="engine_bay")
    # grille with slots
    box(P, rust, (0.03, 0.46, 0.25), (0.735, 0, z0 + 0.14), name="grille")
    for i in range(7):
        y = -0.15 + i * 0.05
        box(P, rust2, (0.012, 0.022, 0.15), (0.752, y, z0 + 0.16), name="slot")
    for s in (-1, 1):
        cyl(P, glass, 0.04, 0.02, (0.75, s * 0.19, z0 + 0.19), rot=(0, math.pi / 2, 0), seg=10, name="lamp")
    # flat front fenders, sloping down to the bumper
    for s in (-1, 1):
        box(P, rust, (0.42, 0.11, 0.025), (0.50, s * 0.30, z0 + 0.19), rot=(0, 0, 0), name="fender")
        box(P, rust, (0.12, 0.11, 0.025), (0.74, s * 0.30, z0 + 0.15), rot=(0, 0.55, 0), name="fender_nose")
    box(P, rust2, (0.05, 0.70, 0.05), (0.79, 0, 0.11), bevel=0.01, name="bumper")
    box(P, rust2, (0.04, 0.64, 0.04), (-0.75, 0, 0.15), name="rear_crossmember")
    # windshield frame folded half down, glass long gone
    wf = []
    box(wf, rust, (0.025, 0.60, 0.025), (0, 0, 0), name="ws_bottom")
    box(wf, rust, (0.025, 0.60, 0.025), (0, 0, 0.26), name="ws_top")
    box(wf, rust, (0.025, 0.025, 0.26), (0, -0.29, 0.13), name="ws_l")
    box(wf, rust, (0.025, 0.025, 0.26), (0, 0.29, 0.13), name="ws_r")
    for o in wf:
        o.location = Matrix.Rotation(-0.75, 4, "Y") @ o.location + Vector((0.27, 0, z0 + 0.30))
        o.rotation_euler = (0, -0.75, 0)
        P.append(o)
    # seats (springs and rags), steering wheel
    for s in (-1, 1):
        box(P, seat, (0.17, 0.18, 0.05), (-0.10, s * 0.15, z0 + 0.17), name="seat")
        box(P, seat, (0.04, 0.18, 0.16), (-0.19, s * 0.15, z0 + 0.25), rot=(0, -0.2, 0), name="seat_back")
    cyl(P, rust2, 0.012, 0.22, (0.06, 0.15, z0 + 0.30), rot=(0, -1.0, 0), seg=6, name="column")
    torus(P, rubber, 0.07, 0.008, (-0.02, 0.15, z0 + 0.36), rot=(0, -1.0 + math.pi / 2, 0), seg=14, ring=4, name="wheel")
    # wheels: front-left gone, rear-right flat
    for (x, y, state) in ((0.50, 0.31, "ok"), (-0.50, -0.31, "ok"), (-0.50, 0.31, "flat"), (0.50, -0.31, "gone")):
        if state == "gone":
            cyl(P, rust2, 0.05, 0.10, (x, y * 0.9, 0.05), rot=(math.pi / 2, 0, 0), seg=8, name="brake_drum")
            continue
        sq = 0.62 if state == "flat" else 1.0
        r = 0.165
        torus(P, rubber, r * 0.68, r * 0.32, (x, y, r * sq), rot=(math.pi / 2, 0, 0), seg=16, ring=6, name="tire").scale = (1, sq, 1)
        cyl(P, hub, r * 0.42, 0.07, (x, y, r * sq), rot=(math.pi / 2, 0, 0), seg=10, name="hub")
    # spare on the back, moss on the hood and the tub's lip
    torus(P, rubber, 0.11, 0.05, (-0.79, 0, z0 + 0.20), rot=(0, math.pi / 2, 0), seg=14, ring=5, name="spare")
    box(P, moss, (0.22, 0.20, 0.012), (0.42, -0.08, z0 + 0.29), rot=(0, 0.06, 0.3), name="moss")
    box(P, moss, (0.30, 0.05, 0.012), (-0.45, 0.30, z0 + 0.275), name="moss2")
    for o in P:   # lean toward the missing wheel
        o.location.z += sag * ((o.location.x + 0.8) / 1.6) * (1.0 if o.location.y <= 0.05 else 0.4)
    finish("jeep_rusted", P)


# ------------------------------------------------------------------ dam spillway
def build_spillway():
    P = []
    conc = mat("concrete", (0.46, 0.45, 0.42))
    conc_d = mat("concrete_stained", (0.30, 0.30, 0.26))
    rail = mat("rail_rust", (0.36, 0.17, 0.09), 0.7, 0.2)
    dark = mat("intake", (0.05, 0.05, 0.05))
    wood = mat("stoplog", (0.32, 0.24, 0.16))
    # the box: walls up from the pond bottom, a slab deck over the back two thirds
    box(P, conc_d, (1.30, 0.95, 0.85), (0, 0, -0.30), name="footing")
    box(P, conc, (1.30, 0.95, 0.08), (0, 0, 0.16), bevel=0.01, name="deck")
    box(P, dark, (0.08, 0.55, 0.30), (0.63, 0, -0.02), name="intake")        # the opening on the pond side
    for i in range(3):
        box(P, wood, (0.05, 0.55, 0.07), (0.63, 0, -0.13 + i * 0.075), name="stoplog")
    # pipe railing around three sides (open toward the road)
    posts = [(-0.6, -0.42), (0, -0.42), (0.6, -0.42), (0.6, 0), (0.6, 0.42), (0, 0.42), (-0.6, 0.42)]
    for x, y in posts:
        cyl(P, rail, 0.018, 0.26, (x, y, 0.33), seg=6, name="post")
    for (a, b) in ((posts[0], posts[2]), (posts[2], posts[4]), (posts[4], posts[6])):
        for h in (0.45, 0.32):
            mid = Vector(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, h))
            d = Vector((b[0] - a[0], b[1] - a[1], 0))
            cyl(P, rail, 0.014, d.length, mid, rot=(0, math.pi / 2, math.atan2(d.y, d.x)), seg=6, name="rail")
    finish("spillway", P)


def build_caution_sign():
    P = []
    yellow = mat("sign_yellow", (0.85, 0.66, 0.08), 0.6)
    black = mat("sign_black", (0.04, 0.04, 0.04))
    post = mat("sign_post", (0.45, 0.45, 0.43), 0.5, 0.5)
    cyl(P, post, 0.014, 0.62, (0, 0, 0.31), seg=6, name="post")
    box(P, yellow, (0.012, 0.30, 0.24), (0.018, 0, 0.55), name="face")
    box(P, black, (0.004, 0.27, 0.21), (0.0255, 0, 0.55), name="border")
    box(P, yellow, (0.004, 0.25, 0.19), (0.027, 0, 0.55), name="inner")
    for i, w in enumerate((0.16, 0.20, 0.22, 0.18)):
        box(P, black, (0.004, w, 0.022), (0.0295, 0, 0.615 - i * 0.042), name="words")
    finish("caution_sign", P)


if __name__ == "__main__" or globals().get("RUN", True):
    for ob in list(bpy.context.scene.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    build_jeep()
    build_spillway()
    build_caution_sign()
