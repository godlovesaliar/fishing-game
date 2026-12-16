"""Builds the bait shop the store menu looks into (scripts/ui/shop_view.gd) and its
packaging (scripts/ui/shop_packs.gd), and exports it all to
assets/models/shop/shop.glb, one node per thing:

    SH_Board                one bay of pegboard wall with its frame, origin bottom middle
    SH_Counter              one bay of counter, origin at the back edge of the top
    SH_Shelf, SH_Rack       a display shelf (origin back, top face) and the rod rack
    SH_Peg                  a chrome hook, origin where it leaves the board
    SH_Register             the cash register, SH_Drawer its drawer (slides toward -Y)
    SH_Bell                 the counter bell
    SH_Tag                  a paper price tag, lying face up
    SH_Clam                 clear plastic box on a printed card (hard baits)
    SH_Blister              printed card with a clear bubble (spinners, spoons)
    SH_Pouch                zip pouch, SH_PouchFilm the clear bulge over its window
    SH_JigBag               clear bag stapled under a printed header card
    SH_LineBox              boxed line; SH_Spool a bulk spool (axis along Y, label to -Y)
    SH_Cup                  a foam bait cup with dirt in it; SH_WaterBag live bait in water

Packs stand at the origin with their backs at y 0 and their fronts toward -Y. Faces that
carry printing use the material "SH_label" with UVs 0..1 across the print (the game draws
the label); clear plastic is "SH_clear", line on spools is "SH_line".
Sizes are metres, with the small packs about 1.5 times life size so they read on screen.

    blender -b --factory-startup --python tools/blender/build_shop.py
"""
import os
ROOT = globals().get("ROOT", os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
# the painting and mesh helpers are build_pack.py's
exec(compile(open(os.path.join(ROOT, "tools", "blender", "build_pack.py")).read().rsplit("\nmain()", 1)[0], "build_pack.py", "exec"))
OUT = os.path.join(ROOT, "assets", "models", "shop", "shop.glb")
T = Matrix.Translation
BAY = 1.30


def tex_board():
    h, w = 720, 1024            # 0.90 x 1.28 m, holes every 2.5 cm
    t = shade("#b3a27e", 0.93 + 0.14 * clouds(h, w, 3, 5))
    t = mix(t, "#8f7d5b", np.clip((clouds(h, w, 4, 5) - 0.58) * 3, 0, 0.45))
    p = 20
    y, x = np.mgrid[0:h, 0:w]
    d = np.hypot(x % p - p / 2 + 0.5, y % p - p / 2 + 0.5)
    t = mix(t, "#d0c19b", np.clip(4.6 - np.hypot(x % p - p / 2 - 0.6, y % p - p / 2 - 0.6), 0, 1) * 0.5)
    return mix(t, "#3c3225", np.clip(3.7 - d, 0, 1) * 0.92)


def tex_counter():
    h, w = 512, 1024
    g = clouds(h, w, 2, 6, (9, 1))
    t = shade("#80603f", 0.80 + 0.36 * g)
    t = mix(t, "#4f3722", np.clip((0.42 - g) * 5, 0, 0.6))
    y, x = np.mgrid[0:h, 0:w]
    for k in range(1, 4):
        t = mix(t, "#2f2013", np.clip(2.2 - np.abs(y - k * h / 4), 0, 1) * 0.85)
    t = mix(t, "#a98a62", np.clip((clouds(h, w, 3, 4) - 0.55) * 3, 0, 0.4))     # worn pale by elbows
    r = np.abs(np.hypot(x - 270, y - 330) - 46)                                   # a coffee ring
    return mix(t, "#3d2817", np.clip(1 - r / 3.0, 0, 1) * 0.35 * clouds(h, w, 6, 3) * 2)


def shop_materials():
    for k, arr, rough, metal in (
            ("board", tex_board(), 0.9, 0), ("top", tex_counter(), 0.5, 0),
            ("frame", tex_wood("#6b4f35", "#3f2c1b"), 0.7, 0), ("shelf", tex_wood("#8a6a47", "#573d25"), 0.7, 0),
            ("chrome", tex_plain("#aeb0ae", 0.15, "#8a8c8a"), 0.3, 0.6), ("foam", tex_plain("#ddd8c8", 0.1, "#b9b19c"), 0.9, 0),
            ("dirt", tex_stone("#3b2a1c", "#1f150d"), 1.0, 0), ("black", tex_plain("#262523", 0.25, "#3d3a35"), 0.6, 0),
            ("enamel", tex_plain("#5d6a55", 0.16, "#49503f"), 0.45, 0), ("keys", tex_plain("#d8cfb6", 0.1, "#b5a985"), 0.5, 0),
            ("red", tex_plain("#8f4234", 0.15, "#6b3226"), 0.5, 0), ("glassy", tex_plain("#1d2a22", 0.1, "#151c17"), 0.2, 0),
            ("paper", tex_plain("#e6dcc0", 0.06, "#d2c5a2"), 0.95, 0), ("brassy", tex_plain("#b59347", 0.2, "#86682f"), 0.3, 0.6)):
        M[k] = material("SH_" + k, arr, rough, metal)
    for k, c in (("label", (1, 1, 1, 1)), ("clear", (0.9, 0.95, 1, 1)), ("line", (0.8, 0.85, 0.8, 1)), ("water", (0.6, 0.75, 0.75, 1)), ("rim", (0.93, 0.95, 0.95, 1))):
        m = bpy.data.materials.new("SH_" + k)
        m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = c
        b.inputs["Roughness"].default_value = 0.5
        M[k] = m


def quad(p, pts, mat, uv=((0, 0), (1, 0), (1, 1), (0, 1))):
    p.face([p.bm.verts.new(q) for q in pts], uv, mat, False)


def card(p, w, h, y, z0=0.0, mat="label", t=0.0016):
    """An upright printed card: its front at y - t, its plain back at y."""
    quad(p, [(-w / 2, y - t, z0), (w / 2, y - t, z0), (w / 2, y - t, z0 + h), (-w / 2, y - t, z0 + h)], mat)
    p.box((-w / 2, y - t * 0.9, z0), (w / 2, y, z0 + h), "paper")


def grid_sheet(p, fn, nx, nz, mat):
    """fn(u, v) -> point; UVs are u, v."""
    vs = [[p.bm.verts.new(fn(i / nx, j / nz)) for i in range(nx + 1)] for j in range(nz + 1)]
    for j in range(nz):
        for i in range(nx):
            p.face((vs[j][i], vs[j][i + 1], vs[j + 1][i + 1], vs[j + 1][i]),
                   ((i / nx, j / nz), ((i + 1) / nx, j / nz), ((i + 1) / nx, (j + 1) / nz), (i / nx, (j + 1) / nz)), mat)


def finish(p):
    """build(), without turning single sheets round."""
    me = bpy.data.meshes.new(p.name)
    p.bm.to_mesh(me)
    p.bm.free()
    for k in p.mats:
        me.materials.append(M[k])
    ob = bpy.data.objects.new(p.name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


# ------------------------------------------------------------ the shop

def build_board():
    p = Part("SH_Board")
    w, h = 1.28, 0.90
    quad(p, [(-w / 2, 0, 0), (w / 2, 0, 0), (w / 2, 0, h), (-w / 2, 0, h)], "board")
    p.box((-BAY / 2, -0.028, -0.4), (-BAY / 2 + 0.026, 0.02, h + 0.05), "frame")
    p.box((BAY / 2 - 0.026, -0.028, -0.4), (BAY / 2, 0.02, h + 0.05), "frame")
    p.box((-BAY / 2, -0.034, h - 0.01), (BAY / 2, 0.02, h + 0.06), "frame")
    p.box((-BAY / 2, -0.034, -0.05), (BAY / 2, 0.02, 0.012), "frame")
    p.box((-BAY / 2, -0.02, -0.5), (BAY / 2, 0.02, -0.05), "shelf")
    return finish(p)


def build_counter():
    p = Part("SH_Counter")
    d = 0.60
    quad(p, [(-BAY / 2, -d, 0), (BAY / 2, -d, 0), (BAY / 2, 0, 0), (-BAY / 2, 0, 0)], "top")
    n = 6           # the rounded front edge, then the front
    pr = [(-d - 0.018 * math.sin(a), -0.018 + 0.018 * math.cos(a)) for a in (math.pi / 2 * k / n for k in range(n + 1))] + [(-d - 0.018, -0.05), (-d + 0.01, -0.055), (-d + 0.01, -0.6)]
    p.loft([[(-BAY / 2, y, z), (BAY / 2, y, z)] for y, z in pr], "frame", 2.0, 5.0, closed=False)
    quad(p, [(-BAY / 2, 0, -0.5), (-BAY / 2, 0, 0), (BAY / 2, 0, 0), (BAY / 2, 0, -0.5)], "frame")
    return finish(p)


def build_shelf():
    p = Part("SH_Shelf")
    w, d = 1.24, 0.19
    p.box((-w / 2, -d, -0.018), (w / 2, 0, 0), "shelf", uvk=3)
    p.box((-w / 2, -d - 0.006, -0.026), (w / 2, -d, 0.012), "frame")
    for x in (-0.45, 0.45):
        p.tube([(x, -0.004, -0.11), (x, -d + 0.03, -0.022)], 0.005, "chrome", 6)
        p.tube([(x, -0.004, -0.12), (x, -0.004, -0.02)], 0.005, "chrome", 6)
    return p.build()


def build_rack():
    p = Part("SH_Rack")            # a notched rail, and a trough for the butts
    for z, y in ((0.62, 0.075), (0.03, 0.10)):
        p.box((-0.60, -y, z - 0.016), (0.60, 0, z), "shelf", uvk=3)
        for k in range(7):
            p.tube([(-0.57 + k * 0.19, -y, z), (-0.57 + k * 0.19, -y - 0.03, z + 0.008), (-0.57 + k * 0.19, -y - 0.034, z + 0.02)], 0.006, "brassy", 6)
    p.box((-0.60, -0.106, 0.0), (0.60, -0.10, 0.045), "frame")
    return p.build()


def build_peg():
    p = Part("SH_Peg")
    p.tube([(0, 0.002, 0.014), (0, -0.006, 0.012), (0, -0.012, 0.0), (0, -0.10, 0.004), (0, -0.112, 0.014)], 0.0032, "chrome", 8)
    p.tube([(-0.0125, 0, 0.012), (0.0125, 0, 0.012)], 0.003, "chrome", 6)
    return p.build()


def build_register():
    p = Part("SH_Register")
    w = 0.40
    # side profile (y, z): a sloped key deck, then the hood with the window
    prof = [(-0.20, 0.10), (-0.20, 0.135), (-0.02, 0.205), (0.0, 0.31), (0.03, 0.335), (0.15, 0.335), (0.175, 0.31), (0.18, 0.10)]
    rows = [[p.bm.verts.new((s * w / 2, y, z)) for y, z in prof] for s in (-1, 1)]
    for i in range(len(prof)):
        j = (i + 1) % len(prof)
        p.face((rows[0][i], rows[0][j], rows[1][j], rows[1][i]), ((0, 0), (0, 1), (1, 1), (1, 0)), "enamel", False)
    for r, flip in ((rows[0], False), (rows[1], True)):
        p.face(r if not flip else r[::-1], [(y * 3, z * 3) for y, z in (prof if not flip else prof[::-1])], "enamel", False)
    p.box((-w / 2 - 0.012, -0.19, 0.0), (w / 2 + 0.012, 0.19, 0.10), "black")
    slope = math.atan2(0.07, 0.18)
    for r in range(4):
        for c in range(7):
            red = c == 6 or (c == 5 and r == 3)
            y, x = -0.178 + r * 0.041, -0.162 + c * 0.047 + (0.018 if c == 6 else 0)
            z = 0.135 + (y + 0.20) * math.tan(slope)
            p.box((-0.017, -0.015, -0.004), (0.017, 0.015, 0.013), "red" if red else "keys", T((x, y, z)) @ Matrix.Rotation(slope, 4, "X"))
    p.box((-0.15, -0.006, 0.232), (0.15, 0.012, 0.302), "glassy", T((0, -0.010, 0)))
    for z in (0.228, 0.302):
        p.box((-0.158, -0.022, z), (0.158, 0.0, z + 0.006), "chrome")
    p.box((0.06, 0.04, 0.335), (0.15, 0.13, 0.352), "black")                 # the receipt roll
    p.box((0.07, 0.07, 0.352), (0.14, 0.073, 0.40), "paper")
    return p.build()


def build_drawer():
    p = Part("SH_Drawer")
    p.box((-0.19, -0.20, 0.012), (0.19, -0.192, 0.09), "enamel")
    p.box((-0.18, -0.192, 0.014), (0.18, 0.15, 0.02), "black")
    for x in (-0.18, -0.06, 0.06, 0.18):
        p.box((x - 0.002, -0.192, 0.02), (x + 0.002, 0.15, 0.075), "black")
    for i, x in enumerate((-0.12, 0.0, 0.12)):
        p.box((x - 0.045, -0.16, 0.02), (x + 0.045, 0.06, 0.034 + 0.006 * i), "paper")
    p.tube([(-0.03, -0.2, 0.05), (-0.028, -0.215, 0.05), (0.028, -0.215, 0.05), (0.03, -0.2, 0.05)], 0.005, "chrome", 6)
    return p.build()


def build_bell():
    p = Part("SH_Bell")
    p.revolve([(0.0001, 0.0), (0.046, 0.0), (0.048, 0.006), (0.040, 0.012), (0.0001, 0.014)], "black", 24)
    p.revolve([(0.041, 0.016)] + [(0.041 * math.cos(a), 0.018 + 0.032 * math.sin(a)) for a in (math.pi / 2 * k / 8 for k in range(8))] + [(0.004, 0.0502), (0.004, 0.058), (0.0075, 0.060), (0.0075, 0.065), (0.0001, 0.066)], "brassy", 28)
    return p.build()


def build_tag():
    p = Part("SH_Tag")
    w, d, c = 0.072, 0.042, 0.010
    pts = [(-w / 2, -d / 2 + c), (-w / 2 + c, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2 + c, d / 2), (-w / 2, d / 2 - c)]
    p.face([p.bm.verts.new((x, y, 0.002)) for x, y in pts], [(x * 8, y * 8) for x, y in pts], "paper", False)
    for i in range(6):
        a, b = pts[i], pts[(i + 1) % 6]
        p.face([p.bm.verts.new(q) for q in ((a[0], a[1], 0), (b[0], b[1], 0), (b[0], b[1], 0.002), (a[0], a[1], 0.002))], ((0, 0),) * 4, "paper", False)
    ring = [(-w / 2 + 0.009 + 0.0035 * math.cos(t), 0.0035 * math.sin(t), 0.0026) for t in circle(12)]
    p.tube(ring + [ring[0]], 0.0011, "brassy", 5, caps=False)
    return finish(p)


# ------------------------------------------------------------ packaging

def clear_box(p, w, d, z0, z1, y):
    """Five sides of clear plastic standing on a card at y, with its bright edges."""
    x0, x1, yf = -w / 2, w / 2, y - d
    quad(p, [(x0, yf, z0), (x1, yf, z0), (x1, yf, z1), (x0, yf, z1)], "clear")
    side = ((0.0, 0.0), (0.12, 0.0), (0.12, 1.0), (0.0, 1.0))
    quad(p, [(x0, y, z0), (x0, yf, z0), (x0, yf, z1), (x0, y, z1)], "clear", side)
    quad(p, [(x1, yf, z0), (x1, y, z0), (x1, y, z1), (x1, yf, z1)], "clear", side)
    quad(p, [(x0, yf, z1), (x1, yf, z1), (x1, y, z1), (x0, y, z1)], "clear", side)
    quad(p, [(x0, y, z0), (x1, y, z0), (x1, yf, z0), (x0, yf, z0)], "clear", side)
    c = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    for i in range(4):
        a, b = c[i], c[(i + 1) % 4]
        p.tube([(a[0], yf, a[1]), (b[0], yf, b[1])], 0.0009, "rim", 4, caps=False)
        p.tube([(a[0], yf, a[1]), (a[0], y, a[1])], 0.0007, "rim", 4, caps=False)


def build_clam():
    p = Part("SH_Clam")
    card(p, 0.112, 0.270, 0.0)
    clear_box(p, 0.104, 0.048, 0.004, 0.222, -0.0016)
    return finish(p)


def build_blister():
    p = Part("SH_Blister")
    card(p, 0.130, 0.250, 0.0)
    w, z0, z1, d = 0.112, 0.014, 0.160, 0.034

    def dome(u, v):
        k = (1 - (2 * u - 1) ** 6) * (1 - (2 * v - 1) ** 6)
        return Vector(((u - 0.5) * w, -0.002 - d * max(k, 0) ** 0.6, z0 + v * (z1 - z0)))
    grid_sheet(p, dome, 16, 18, "clear")
    ring = [(-w / 2, z0), (w / 2, z0), (w / 2, z1), (-w / 2, z1)]
    for i in range(4):
        a, b = ring[i], ring[(i + 1) % 4]
        p.tube([(a[0], -0.0028, a[1]), (b[0], -0.0028, b[1])], 0.001, "rim", 4, caps=False)
    return finish(p)


PW, PH = 0.215, 0.185


def pouch_y(u, v):
    """How far the pouch's front stands out: flat at the seals, fat round the window."""
    e = min(u, 1 - u) * PW
    a = min(1.0, e / 0.03) * min(1.0, v * PH / 0.03) * min(1.0, max(0.0, (0.80 - v)) * PH / 0.03)
    a = a * a * (3 - 2 * a)
    return -0.003 - 0.015 * a - 0.0012 * noise.noise(Vector((u * 7, v * 7, 3)))


def build_pouch():
    p = Part("SH_Pouch")
    def edge(u, v):
        return 0.0016 * noise.noise(Vector((v * 9, u * 2, 1)))
    grid_sheet(p, lambda u, v: Vector(((u - 0.5) * PW + edge(u, v), pouch_y(u, v), v * PH)), 30, 26, "label")
    grid_sheet(p, lambda u, v: Vector(((0.5 - u) * PW + edge(1 - u, v), -0.4 * pouch_y(1 - u, v) - 0.002, v * PH)), 12, 10, "black")
    for z in (0.800, 0.815):                                    # the zip
        p.tube([((u - 0.5) * PW * 0.97, pouch_y(u, z) - 0.0010, z * PH) for u in (k / 12 for k in range(13))], 0.0010, "rim", 5, caps=False)
    return finish(p)


def build_pouchfilm():
    """The clear front of the window: u 0.08..0.92, v 0.09..0.58 of the pouch."""
    p = Part("SH_PouchFilm")
    def film(u, v):
        uu, vv = 0.08 + u * 0.84, 0.09 + v * 0.49
        k = (1 - (2 * u - 1) ** 4) * (1 - (2 * v - 1) ** 4)
        return Vector(((uu - 0.5) * PW, pouch_y(uu, vv) - 0.001 - 0.016 * max(k, 0) ** 0.7, vv * PH))
    grid_sheet(p, film, 18, 12, "clear")
    return finish(p)


def build_jigbag():
    p = Part("SH_JigBag")
    w, h, hd = 0.130, 0.205, 0.066
    quad(p, [(-w / 2, -0.004, h - hd), (w / 2, -0.004, h - hd), (w / 2, -0.004, h), (-w / 2, -0.004, h)], "label")
    p.box((-w / 2, -0.0036, h - hd), (w / 2, 0.0, h), "paper")
    for x in (-0.034, 0.034):
        p.tube([(x - 0.008, -0.0045, h - hd + 0.009), (x + 0.008, -0.0045, h - hd + 0.009)], 0.0008, "chrome", 5)
    bh = h - hd + 0.004

    def film(side):
        def f(u, v):
            k = max(0.0, (1 - (2 * u - 1) ** 4) * (1 - (2 * v - 1) ** 4)) ** 0.7
            x = (u - 0.5) * w * (0.985 - 0.02 * math.sin(v * math.pi))
            return Vector((x if side > 0 else -x, -0.002 - side * 0.015 * k - 0.0012 * k * noise.noise(Vector((u * 8, v * 8, side))), v * bh))
        return f
    grid_sheet(p, film(1), 16, 16, "clear")
    grid_sheet(p, film(-0.12), 8, 8, "clear")
    for a, b in (((-1, 0), (1, 0)), ((-1, 0), (-1, 1)), ((1, 0), (1, 1))):
        p.tube([(a[0] * w * 0.49, -0.002, a[1] * bh), (b[0] * w * 0.49, -0.002, b[1] * bh)], 0.0009, "rim", 4, caps=False)
    return finish(p)


def build_linebox():
    p = Part("SH_LineBox")
    w, h, d, tab = 0.150, 0.150, 0.044, 0.028
    z = h + tab         # the print runs on up the tab
    quad(p, [(-w / 2, -d, 0), (w / 2, -d, 0), (w / 2, -d, h), (-w / 2, -d, h)], "label", ((0, 0), (1, 0), (1, h / z), (0, h / z)))
    quad(p, [(-w / 2, -0.002, h), (w / 2, -0.002, h), (w / 2, -0.002, z), (-w / 2, -0.002, z)], "label", ((0, h / z), (1, h / z), (1, 1), (0, 1)))
    s = ((0.01, 0.02), (0.05, 0.02), (0.05, 0.10), (0.01, 0.10))        # (plain colour from the print's corner)
    quad(p, [(-w / 2, 0, 0), (-w / 2, -d, 0), (-w / 2, -d, h), (-w / 2, 0, h)], "label", s)
    quad(p, [(w / 2, -d, 0), (w / 2, 0, 0), (w / 2, 0, h), (w / 2, -d, h)], "label", s)
    quad(p, [(-w / 2, -d, h), (w / 2, -d, h), (w / 2, 0, h), (-w / 2, 0, h)], "label", s)
    p.box((-w / 2, -0.0015, 0.0), (w / 2, 0, z), "paper")
    return finish(p)


def build_spool():
    p = Part("SH_Spool")                  # axis along Y, resting on its rims
    R, r, half = 0.078, 0.060, 0.052
    M4 = T((0, -half - 0.004, R)) @ Matrix.Rotation(math.pi / 2, 4, "X")       # +Z -> -Y
    p.revolve([(r, -half + 0.004), (r, half - 0.004)], "line", 40, 3.0, 8.0, M4)
    for s in (-1, 1):
        a, b = s * (half - 0.004), s * (half + 0.003)
        p.revolve([(0.016, a), (R - 0.003, a), (R, a + s * 0.0015), (R, b - s * 0.0015), (R - 0.003, b), (0.016, b), (0.016, a)], "black", 40, M4=M4)
    p.revolve([(0.016, -half), (0.016, half)], "black", 20, M4=M4)
    ob_ring = [(0.018, half + 0.0036), (R - 0.008, half + 0.0036)]
    rows = [[p.bm.verts.new(M4 @ Vector((q * math.cos(t), q * math.sin(t), z))) for t in circle(40)] for q, z in ob_ring]
    k = 0.5 / (R - 0.008)
    for j in range(40):
        j2 = (j + 1) % 40
        pts = [(rows[0][j], 0.018, j), (rows[1][j], R - 0.008, j), (rows[1][j2], R - 0.008, j2), (rows[0][j2], 0.018, j2)]
        p.face([q[0] for q in pts], [(0.5 + q[1] * k * math.cos(math.tau * q[2] / 40), 0.5 + q[1] * k * math.sin(math.tau * q[2] / 40)) for q in pts], "label", False)
    return finish(p)


def build_cup():
    p = Part("SH_Cup")
    h = 0.088
    c = T((0, -0.062, 0))
    p.revolve([(0.0001, 0.0), (0.044, 0.0), (0.046, 0.003), (0.058, h - 0.006), (0.062, h - 0.004), (0.062, h), (0.056, h), (0.054, h - 0.014), (0.0001, h - 0.014)], "foam", 32, M4=c)
    rings = [(0.053, h - 0.012), (0.036, h - 0.007), (0.018, h - 0.010), (0.0001, h - 0.006)]
    p.loft([[c @ Vector((r * math.cos(t), r * math.sin(t), z + 0.004 * noise.noise(Vector((r * 60 * math.cos(t), r * 60 * math.sin(t), 2))))) for t in circle(24)] for r, z in rings], "dirt", 2, 12)

    def wrap(u, v):                      # the sticker round the front
        a = -math.pi / 2 + (u - 0.5) * 2.1
        z = 0.014 + v * 0.052
        r = 0.0468 + (z - 0.003) / (h - 0.009) * 0.012 + 0.0008
        return c @ Vector((r * math.cos(a), r * math.sin(a), z))
    grid_sheet(p, wrap, 18, 2, "label")
    return finish(p)


def build_waterbag():
    p = Part("SH_WaterBag")
    c = T((0, -0.072, 0))
    prof = [(0.0001, 0.0), (0.045, 0.002), (0.064, 0.018), (0.070, 0.045), (0.066, 0.08), (0.052, 0.112), (0.026, 0.136), (0.009, 0.148), (0.008, 0.156), (0.020, 0.172), (0.030, 0.186)]

    def smooth(pr):                      # more rings, along a curve through these
        out = []
        for i in range(len(pr) - 1):
            a, b, d, e = (Vector(pr[min(max(j, 0), len(pr) - 1)]) for j in (i - 1, i, i + 1, i + 2))
            for t in (0, 0.25, 0.5, 0.75):
                q = 0.5 * (2 * b + (d - a) * t + (2 * a - 5 * b + 4 * d - e) * t * t + (3 * b - 3 * d + e - a) * t ** 3)
                out.append((max(q.x, 0.0001), q.y))
        return out + [pr[-1]]

    def ring(r, z):
        return [c @ Vector((r * (1 + 0.05 * math.sin(5 * t + z * 40) * min(1, z * 12)) * math.cos(t), r * (1 + 0.05 * math.cos(4 * t + z * 30) * min(1, z * 12)) * math.sin(t), z)) for t in circle(44)]
    p.loft([ring(r, z) for r, z in smooth(prof)], "clear", 1.0, 5.0)
    w = [(0.0001, 0.003), (0.043, 0.005), (0.061, 0.019), (0.067, 0.045), (0.063, 0.08), (0.055, 0.097), (0.0001, 0.098)]
    p.loft([ring(r, z) for r, z in smooth(w[:-1]) + w[-1:]], "water", 1.0, 5.0)
    p.revolve([(0.010, 0.149), (0.0125, 0.152), (0.010, 0.155)], "red", 12, M4=c)
    q = [(-0.034, 0.112), (0.034, 0.112), (0.034, 0.150), (-0.034, 0.150)]       # a tag on the tie
    quad(p, [(x, -0.150 + (z - 0.112) * 1.5, z) for x, z in q], "label")
    return finish(p)


def shop_main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    M["wire"] = None
    M.clear()
    shop_materials()
    obs = [f() for f in (build_board, build_counter, build_shelf, build_rack, build_peg, build_register, build_drawer, build_bell, build_tag,
                         build_clam, build_blister, build_pouch, build_pouchfilm, build_jigbag, build_linebox, build_spool, build_cup, build_waterbag)]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs:
        ob.select_set(True)
        print("%-14s %6d tris" % (ob.name, sum(len(q.vertices) - 2 for q in ob.data.polygons)))
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB", export_apply=True, export_yup=True, export_image_format="JPEG")
    print("exported", OUT, os.path.getsize(OUT) // 1024, "KB")


shop_main()
