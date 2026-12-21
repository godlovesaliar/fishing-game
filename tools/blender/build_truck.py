"""Builds the old pickup truck from the Turner woods and exports two .glb files to
assets/models/props/:

    truck_wreck.glb   how you find it: faded and rusting, tires flat, the front-left wheel
                      gone (the axle up on a cinder block), moss on the roof, leaves in the bed
    truck.glb         after Joe's had it: the same truck running again (paint still old)

An '85 Toyota 4WD pickup (Booker's reference: regular cab, short bed, blue with the gray
slatted side and tailgate stripes, small lift, square headlights, orange corner lights, chrome
bumpers, white spoked wheels on chunky tires). No real badge on it. One game unit is a map tile (an angler is 0.78 tall), Z up here,
Y up in the file, origin on the ground at the middle, front along +X. Flat colors, no
textures: the painterly pass does the rest. The body color is its own material ("paint")
so the game could tint it later. Run inside Blender, or headless with the bpy module:

    exec(open(r".../tools/blender/build_truck.py").read(), {"ROOT": r"C:\\...\\fishing-game"})
    python tools/blender/build_truck.py            (with bpy installed: pip install bpy)
"""
import bpy, bmesh, math, os, random
from mathutils import Vector

ROOT = globals().get("ROOT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
                     if "__file__" in globals() else r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "props")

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


def torus(parts, material, R, r, loc, rot=(0, 0, 0), seg=14, ring=6, name="torus"):
    bm = bmesh.new()
    verts = []
    for i in range(seg):
        a = math.tau * i / seg
        row = []
        for j in range(ring):
            b = math.tau * j / ring
            row.append(bm.verts.new(((R + r * math.cos(b)) * math.cos(a), (R + r * math.cos(b)) * math.sin(a), r * math.sin(b))))
        verts.append(row)
    for i in range(seg):
        for j in range(ring):
            bm.faces.new((verts[i][j], verts[(i + 1) % seg][j], verts[(i + 1) % seg][(j + 1) % ring], verts[i][(j + 1) % ring]))
    ob = _obj(name, bm, material, parts)
    ob.rotation_euler = rot
    ob.location = loc
    return ob


def finish(name, parts):
    """Joins the parts into one object (one material slot per color) and exports it."""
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


WHEEL_XF = 0.60     # front axle
WHEEL_XR = -0.56    # rear axle
WHEEL_Y = 0.335
WHEEL_R = 0.165
FRONT = 1.0         # grille face
REAR = -1.0         # tailgate
HALF_W = 0.37
BELT = 0.53         # top of the doors, fenders and bed sides
FLOOR = 0.40        # bed floor


def stripe(P, gray, slat, x0, x1, z0, z1, side, slant=0.05, n=4):
    """The '85 side graphic: stacked gray bars with thin body-color gaps, each lower bar a bit
    shorter at the back (the raked edge). slat is unused now (kept so the calls read the same)."""
    y = side * (HALF_W + 0.004)
    h = (z1 - z0) / n
    for i in range(n):
        z = z1 - h * (i + 0.5)
        cut = slant * i / max(1, n - 1)
        box(P, gray, (x1 - x0 - cut, 0.006, h * 0.72), ((x0 + cut + x1) / 2, y, z), name="stripe")


def build_truck(wreck):
    rng = random.Random(1985)
    P = []
    if wreck:
        paint = mat("paint_wreck", (0.33, 0.40, 0.52))       # the blue, sun-chalked
        gray = mat("stripe_wreck", (0.58, 0.58, 0.56))
    else:
        paint = mat("paint", (0.15, 0.26, 0.55))              # the blue
        gray = mat("stripe", (0.64, 0.65, 0.68))
    slat = mat("slat", (0.30, 0.31, 0.34))
    chrome = mat("chrome_dull" if wreck else "chrome", (0.55, 0.53, 0.50) if wreck else (0.80, 0.80, 0.80), 0.4, 0.7)
    glass = mat("glass_dirty" if wreck else "glass", (0.30, 0.33, 0.30) if wreck else (0.16, 0.22, 0.27), 0.25)
    rubber = mat("rubber", (0.07, 0.07, 0.07), 0.95)
    dark = mat("under", (0.06, 0.06, 0.06))
    trimb = mat("trim_black", (0.10, 0.10, 0.11), 0.7)
    rocker = mat("rocker", (0.22, 0.24, 0.30))
    wheel_m = mat("wheel_dull" if wreck else "wheel", (0.60, 0.58, 0.55) if wreck else (0.86, 0.86, 0.84), 0.5, 0.3)
    lamp = mat("lamp", (0.92, 0.90, 0.78), 0.3)
    amber = mat("amber", (0.95, 0.55, 0.12), 0.4)
    tail = mat("taillight", (0.72, 0.08, 0.06), 0.4)
    bedm = mat("bed", (0.13, 0.20, 0.40) if not wreck else (0.25, 0.30, 0.38))
    rust = mat("rust", (0.46, 0.28, 0.15))
    rust2 = mat("rust_dark", (0.29, 0.17, 0.10))
    moss = mat("moss", (0.22, 0.34, 0.12))
    leaf = mat("leaves", (0.45, 0.30, 0.16))
    block = mat("cinder", (0.52, 0.51, 0.48))

    LOW = 0.335        # bottom of the body panels (the lift: daylight under them)
    # frame, the front diff and skid, the rear diff, the fuel tank
    box(P, dark, (1.80, 0.50, 0.08), (0, 0, 0.27), name="frame")
    box(P, dark, (0.14, 0.18, 0.10), (WHEEL_XF, 0.05, 0.17), name="front_diff")
    box(P, dark, (0.16, 0.20, 0.10), (WHEEL_XR, -0.05, 0.17), name="rear_diff")
    for x in (WHEEL_XF, WHEEL_XR):
        cyl(P, dark, 0.028, 2 * WHEEL_Y - 0.08, (x, 0, WHEEL_R), rot=(math.pi / 2, 0, 0), seg=6, name="axle")
    box(P, dark, (0.26, 0.16, 0.08), (-0.10, -0.20, 0.27), name="tank")

    # front end: fenders + nose, the hood sloping a touch to the front
    box(P, paint, (FRONT - 0.47, 2 * HALF_W, BELT - LOW), ((FRONT + 0.47) / 2, 0, (BELT + LOW) / 2), bevel=0.01, name="front")
    hood_rot = (0, -0.12, 0.04) if wreck else (0, 0.03, 0)
    box(P, paint, (FRONT - 0.50, 2 * HALF_W - 0.06, 0.022), ((FRONT + 0.50) / 2, 0, BELT + 0.012 + (0.025 if wreck else 0)), rot=hood_rot, name="hood")
    # grille (chrome frame, black, horizontal bars) between square headlights
    gz0, gz1 = 0.405, 0.505
    box(P, trimb, (0.02, 0.40, gz1 - gz0), (FRONT + 0.005, 0, (gz0 + gz1) / 2), name="grille")
    box(P, chrome, (0.022, 0.42, 0.012), (FRONT + 0.008, 0, gz1), name="grille_top")
    box(P, chrome, (0.022, 0.42, 0.012), (FRONT + 0.008, 0, gz0), name="grille_bot")
    for i in range(4):
        box(P, chrome, (0.012, 0.40, 0.008), (FRONT + 0.012, 0, gz0 + 0.02 + i * 0.021), name="grille_bar")
    for s in (-1, 1):
        box(P, chrome, (0.016, 0.115, 0.075), (FRONT + 0.004, s * 0.265, 0.465), name="lamp_bezel")
        box(P, lamp, (0.012, 0.095, 0.058), (FRONT + 0.011, s * 0.265, 0.465), name="headlamp")
        # orange corner light, wrapping round the fender, and the amber turn signal under it
        box(P, amber, (0.012, 0.045, 0.05), (FRONT + 0.004, s * 0.35, 0.465), name="corner")
        box(P, amber, (0.06, 0.01, 0.05), (FRONT - 0.03, s * (HALF_W + 0.002), 0.465), name="corner_side")
        box(P, amber, (0.012, 0.07, 0.025), (FRONT + 0.004, s * 0.25, 0.39), name="turn")
    # black valance, the chrome bumper on its brackets, the front tow hooks
    box(P, trimb, (0.03, 2 * HALF_W - 0.04, 0.05), (FRONT - 0.005, 0, 0.36), name="valance")
    box(P, chrome, (0.07, 2 * HALF_W + 0.03, 0.065), (FRONT + 0.035, 0, 0.33), bevel=0.008, name="bumper")
    for s in (-1, 1):
        box(P, dark, (0.05, 0.03, 0.03), (FRONT + 0.03, s * 0.20, 0.285), name="hook")

    # cab: doors, the greenhouse (glass box with painted pillars), roof, raked windshield
    CAB_B, CAB_F = -0.06, 0.47
    box(P, paint, (CAB_F - CAB_B, 2 * HALF_W, BELT - LOW), ((CAB_F + CAB_B) / 2, 0, (BELT + LOW) / 2), bevel=0.01, name="doors")
    box(P, rocker, (CAB_F - CAB_B - 0.04, 2 * HALF_W + 0.006, 0.035), ((CAB_F + CAB_B) / 2, 0, LOW + 0.017), name="rocker")
    GTOP = 0.735
    box(P, glass, (0.36, 2 * HALF_W - 0.05, GTOP - BELT), (CAB_B + 0.20, 0, (GTOP + BELT) / 2), name="glass")
    box(P, paint, (0.40, 2 * HALF_W - 0.03, 0.03), (CAB_B + 0.19, 0, GTOP + 0.012), bevel=0.008, name="roof")
    box(P, paint, (0.03, 2 * HALF_W - 0.03, GTOP - BELT), (CAB_B + 0.015, 0, (GTOP + BELT) / 2), name="cab_back")
    box(P, glass, (0.006, 0.40, 0.10), (CAB_B - 0.002, 0, 0.64), name="back_window")
    box(P, trimb, (0.007, 0.012, 0.10), (CAB_B - 0.003, 0, 0.64), name="slider")
    ws_tilt = -0.55
    box(P, glass, (0.02, 2 * HALF_W - 0.06, 0.24), (CAB_F - 0.06, 0, (GTOP + BELT) / 2), rot=(0, ws_tilt, 0), name="windshield")
    for s in (-1, 1):
        y = s * (HALF_W - 0.02)
        box(P, paint, (0.03, 0.03, 0.24), (CAB_F - 0.06, y, (GTOP + BELT) / 2), rot=(0, ws_tilt, 0), name="a_pillar")
        box(P, paint, (0.06, 0.03, GTOP - BELT), (CAB_B + 0.05, y, (GTOP + BELT) / 2), name="b_pillar")
        box(P, paint, (0.30, 0.03, 0.02), (CAB_B + 0.20, y, GTOP - 0.005), name="drip_rail")
        # the little front corner of the side window, up to the raked windshield (glass too)
        gy = s * (HALF_W - 0.025)
        quad = [(CAB_B + 0.38, BELT), (CAB_B + 0.38, GTOP), (0.347, GTOP), (0.473, BELT)]
        bm = bmesh.new()
        vs = [bm.verts.new((x, gy + d, z)) for d in (-0.003, 0.003) for (x, z) in quad]
        bm.faces.new(vs[:4])
        bm.faces.new(vs[4:][::-1])
        for k in range(4):
            bm.faces.new((vs[k], vs[(k + 1) % 4], vs[4 + (k + 1) % 4], vs[4 + k]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        _obj("vent_glass", bm, glass, P)
        box(P, trimb, (0.30, 0.006, 0.012), (CAB_B + 0.20, s * (HALF_W - 0.004), BELT + 0.005), name="belt_trim")
        sy = s * (HALF_W + 0.003)
        box(P, dark, (0.004, 0.006, BELT - LOW - 0.02), (CAB_B + 0.02, sy, (BELT + LOW) / 2), name="door_gap")
        box(P, dark, (0.004, 0.006, BELT - LOW - 0.02), (CAB_F - 0.01, sy, (BELT + LOW) / 2), name="door_gap2")
        box(P, chrome, (0.04, 0.012, 0.01), (CAB_B + 0.08, s * (HALF_W + 0.006), BELT - 0.03), name="handle")
        box(P, trimb, (0.012, 0.03, 0.012), (CAB_F - 0.04, s * (HALF_W + 0.015), BELT + 0.03), name="mirror_arm")
        box(P, trimb, (0.025, 0.035, 0.06), (CAB_F - 0.04, s * (HALF_W + 0.04), BELT + 0.07), name="mirror")
        # the slatted gray stripe on the door
        stripe(P, gray, slat, CAB_B + 0.04, CAB_B + 0.34, 0.41, 0.505, s)
    if wreck:   # a crack across the windshield
        box(P, mat("crack", (0.75, 0.78, 0.74), 0.3), (0.024, 0.40, 0.006), (CAB_F - 0.055, 0.06, 0.64), rot=(0.5, ws_tilt, 0), name="crack")

    # bed: floor, sides, front wall, tailgate, taillights, the chrome step bumper
    BED_F = -0.09
    blen = BED_F - REAR
    bmid = (BED_F + REAR) / 2
    box(P, bedm, (blen, 2 * HALF_W - 0.04, 0.02), (bmid, 0, FLOOR), name="bed_floor")
    for s in (-1, 1):
        box(P, paint, (blen, 0.03, BELT - LOW), (bmid, s * (HALF_W - 0.015), (BELT + LOW) / 2), bevel=0.006, name="bed_side")
        box(P, paint, (blen, 0.06, 0.012), (bmid, s * (HALF_W - 0.03), BELT), name="bed_cap")
        box(P, rocker, (0.22, 0.006, 0.035), (-0.20, s * (HALF_W + 0.003), LOW + 0.017), name="bed_rocker")
        stripe(P, gray, slat, REAR + 0.05, REAR + 0.34, 0.41, 0.505, s)
        box(P, tail, (0.012, 0.06, 0.07), (REAR - 0.006, s * 0.33, 0.45), name="taillight")
        box(P, amber, (0.012, 0.06, 0.025), (REAR - 0.006, s * 0.33, 0.50), name="tail_amber")
        box(P, lamp, (0.012, 0.06, 0.02), (REAR - 0.006, s * 0.33, 0.405), name="reverse")
    box(P, paint, (0.03, 2 * HALF_W, BELT - LOW), (BED_F + 0.015, 0, (BELT + LOW) / 2), name="bed_front")
    box(P, paint, (0.03, 2 * HALF_W - 0.16, BELT - LOW - 0.02), (REAR + 0.01, 0, (BELT + LOW) / 2 + 0.005), name="tailgate")
    # tailgate graphic: the gray block on the right with slats, a plain badge plate on the left
    for i in range(4):
        box(P, gray, (0.006, 0.20 - i * 0.015, 0.014), (REAR - 0.007, -0.17 - i * 0.0075, 0.495 - i * 0.02), name="gate_stripe")
    box(P, gray, (0.006, 0.10, 0.03), (REAR - 0.007, 0.15, 0.49), name="gate_badge")
    box(P, chrome, (0.07, 2 * HALF_W + 0.02, 0.06), (REAR - 0.035, 0, 0.32), bevel=0.008, name="rear_bumper")
    box(P, chrome, (0.05, 0.20, 0.012), (REAR - 0.05, 0, 0.355), name="step")
    box(P, mat("plate", (0.92, 0.90, 0.80)), (0.008, 0.10, 0.045), (REAR - 0.072, 0, 0.32), name="plate")

    # wheels: chunky tires on white spoked steel wheels, black flares over them
    for (x, y) in ((WHEEL_XF, WHEEL_Y), (WHEEL_XF, -WHEEL_Y), (WHEEL_XR, WHEEL_Y), (WHEEL_XR, -WHEEL_Y)):
        s = 1 if y > 0 else -1
        # dark wheel well (the hole in the body) and the black flare arc
        box(P, dark, (0.36, 0.006, 0.08), (x, s * (HALF_W + 0.002), LOW + 0.02), name="well")
        for k in range(7):
            a = math.pi * (0.08 + 0.84 * k / 6)
            fx, fz = x + math.cos(a) * 0.205, WHEEL_R + math.sin(a) * 0.205
            box(P, trimb, (0.07, 0.03, 0.014), (fx, s * (HALF_W + 0.012), fz), rot=(0, -(a - math.pi / 2), 0), name="flare")
        if wreck and x > 0 and y > 0:
            box(P, block, (0.16, 0.10, 0.12), (x, y - 0.04, 0.06), name="cinder_block")
            cyl(P, rust2, 0.07, 0.06, (x, y - 0.0, 0.15), rot=(math.pi / 2, 0, 0), seg=10, name="hub_bare")
            continue
        flat = 0.72 if wreck else 1.0
        r = WHEEL_R
        cz = r * flat
        if not wreck:
            continue   # (the running truck's wheels are their own model, truck_wheel.glb, so they can turn)
        t = cyl(P, rubber, r, 0.12, (x, y, cz), rot=(math.pi / 2, 0, 0), seg=16, name="tire")
        t.scale = (1, flat, 1)
        if not wreck:   # tread blocks round the tire
            for k in range(14):
                a = math.tau * k / 14
                box(P, rubber, (0.03, 0.11, 0.012), (x + math.cos(a) * (r + 0.003), y, cz + math.sin(a) * (r + 0.003)), rot=(0, -a, 0), name="lug")
        cyl(P, (rust if wreck else wheel_m), r * 0.58, 0.125, (x, y, cz), rot=(math.pi / 2, 0, 0), seg=14, name="wheel")
        cyl(P, chrome, r * 0.18, 0.13, (x, y, cz), rot=(math.pi / 2, 0, 0), seg=8, name="hub")
        for k in range(6):   # the slots between the spokes
            a = math.tau * k / 6 + 0.3
            box(P, dark, (0.022, 0.128, 0.022), (x + math.cos(a) * r * 0.38, y, cz + math.sin(a) * r * 0.38), rot=(0, -a, 0), name="spoke_slot")

    if wreck:
        # rust coming through: hood front, door bottoms, bed sides, round the arches, the roof
        for (sz, at) in (((0.20, 0.30, 0.01), (0.86, -0.10, 0.55)), ((0.12, 0.16, 0.01), (0.62, 0.18, 0.548)),
                         ((0.28, 0.012, 0.05), (0.18, HALF_W + 0.005, 0.37)), ((0.24, 0.012, 0.05), (0.24, -HALF_W - 0.005, 0.37)),
                         ((0.30, 0.012, 0.07), (-0.62, HALF_W + 0.005, 0.40)), ((0.18, 0.012, 0.06), (-0.86, -HALF_W - 0.005, 0.47)),
                         ((0.20, 0.012, 0.05), (0.70, HALF_W + 0.005, 0.42)),
                         ((0.22, 0.24, 0.012), (0.12, 0.08, 0.752))):
            box(P, rust if rng.random() < 0.6 else rust2, sz, at, name="rust")
        # moss on the roof and the hood, leaves drifted in the bed
        box(P, moss, (0.22, 0.26, 0.012), (0.10, -0.12, 0.756), rot=(0, 0, 0.3), name="moss")
        box(P, moss, (0.16, 0.14, 0.012), (0.80, 0.16, 0.565), rot=(0, -0.10, 0.6), name="moss2")
        for k in range(14):
            at = (rng.uniform(-0.94, -0.16), rng.uniform(-0.30, 0.30), FLOOR + 0.015 + rng.uniform(0, 0.02))
            box(P, leaf, (0.09, 0.07, 0.012), at, rot=(0, 0, rng.random() * math.tau), name="leaf")
        # a sapling come up through the bed
        cyl(P, mat("bark", (0.33, 0.26, 0.19)), 0.012, 0.40, (-0.70, 0.12, 0.60), seg=6, name="sapling")
        box(P, mat("sapling_leaves", (0.30, 0.45, 0.16)), (0.16, 0.14, 0.10), (-0.70, 0.12, 0.82), rot=(0.2, 0.1, 0.7), name="sapling_top")
        # the whole thing sits down toward the missing wheel
        for o in P:
            if o.name.startswith("cinder") or o.name.startswith("hub_bare"):
                continue
            dx = (o.location.x + 1.0) / 2.0
            dy = 1.0 if o.location.y > -0.05 else 0.35
            o.location.z -= 0.05 * dx * dy
    finish("truck_wreck" if wreck else "truck", P)
    if not wreck:
        build_wheel(rubber, wheel_m, chrome, dark)


def build_wheel(rubber, wheel_m, chrome, dark):
    """One wheel of the running truck, centred on its hub, axle along Y (Z in Godot): the
    game puts four on the truck (TruckProps.WHEELS), spins them as it rolls and steers the
    front pair."""
    W = []
    r = WHEEL_R
    cyl(W, rubber, r, 0.12, (0, 0, 0), rot=(math.pi / 2, 0, 0), seg=16, name="tire")
    for k in range(14):   # tread blocks
        a = math.tau * k / 14
        box(W, rubber, (0.03, 0.11, 0.012), (math.cos(a) * (r + 0.003), 0, math.sin(a) * (r + 0.003)), rot=(0, -a, 0), name="lug")
    cyl(W, wheel_m, r * 0.58, 0.125, (0, 0, 0), rot=(math.pi / 2, 0, 0), seg=14, name="wheel")
    cyl(W, chrome, r * 0.18, 0.13, (0, 0, 0), rot=(math.pi / 2, 0, 0), seg=8, name="hub")
    for k in range(6):   # the slots between the spokes
        a = math.tau * k / 6 + 0.3
        box(W, dark, (0.022, 0.128, 0.022), (math.cos(a) * r * 0.38, 0, math.sin(a) * r * 0.38), rot=(0, -a, 0), name="spoke_slot")
    finish("truck_wheel", W)


if __name__ == "__main__" or globals().get("RUN", True):
    for ob in list(bpy.context.scene.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    build_truck(True)
    build_truck(False)
