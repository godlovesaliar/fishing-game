"""Builds the jon boat in Blender and exports assets/models/boat/boat.glb.

Run inside Blender after (or without) build_angler.py; it borrows that script's
mesh and texture helpers. Real-world metres. In the exported file the bow points
down +X, up is +Y, and the origin sits on the waterline amidships.

Nodes: Boat_Hull (hull and benches), Outboard (pivot on top of the transom, so the
game can swing it to steer or tilt it up) and its child Prop (spins around X).

Useful numbers for the game, in boat metres (Godot axes):
    floor            y  0.11   (above the waterline and its ripples, so the lake never shows inside)
    bench tops       y  0.33   at x -1.15 (stern), 0.30, 1.10 (bow)
    tiller grip      (-1.60, 0.665, 0)   (short tiller: the grip sits where the seated hand closes)
"""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
_g = {"ROOT": ROOT, "__name__": "build_angler"}
exec(compile(open(os.path.join(ROOT, "tools", "blender", "build_angler.py")).read(), "build_angler.py", "exec"), _g)
Part, Tex, R, material, collection, export, mul = (_g[k] for k in ("Part", "Tex", "R", "material", "collection", "export", "mul"))

OUT = os.path.join(ROOT, "assets", "models", "boat")
HULL = (0.34, 0.42, 0.35)        # olive-drab paint
INSIDE = (0.52, 0.57, 0.52)      # bare aluminium, weathered
ALU = (0.68, 0.71, 0.68)
WOOD = (0.62, 0.47, 0.30)
COWL = (0.15, 0.16, 0.18)
CREAM = (0.92, 0.89, 0.80)

FLOOR = 0.11                     # the deck sits above the waterline so the lake never shows inside the hull
BENCHES = (-1.15, 0.30, 1.10)
WALL = 0.028
LIP = 0.05
# x, half beam at the gunwale, half beam at the chine, gunwale height, bottom height
STATIONS = [(-1.80, 0.68, 0.55, 0.45, -0.16), (-1.00, 0.70, 0.56, 0.45, -0.16), (0.00, 0.70, 0.56, 0.45, -0.16),
            (0.90, 0.68, 0.54, 0.46, -0.16), (1.30, 0.63, 0.49, 0.47, -0.06), (1.60, 0.58, 0.44, 0.48, 0.14),
            (1.80, 0.54, 0.40, 0.49, 0.33)]


def station(x):
    for a, b in zip(STATIONS, STATIONS[1:]):
        if x <= b[0]:
            t = (x - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in range(5))
    return STATIONS[-1]


def ring(st, xin=None):
    """Outer skin then inner skin of one section. `xin` pulls the inner skin in at
    the two ends, which gives the transom and the bow plate their thickness."""
    x, ht, hb, g, b = st
    xi = x if xin is None else xin
    zi = min(max(b + WALL, FLOOR), g - 0.02)
    return [(x, ht, g), (x, hb, b), (x, -hb, b), (x, -ht, g),
            (xi, -(ht - LIP), g), (xi, -(hb - WALL), zi), (xi, hb - WALL, zi), (xi, ht - LIP, g)]


def build_hull():
    t = Tex("tex_boat", 256, HULL)
    p = Part("Boat_Hull")
    strip = t.strip(0, 0, 256, 216)
    # how much of the texture's width each face of the section gets, by its real width
    widths = [0.48, 1.10, 0.48, 0.07, 0.46, 1.05, 0.46, 0.07]
    A = [0.0]
    for w in widths:
        A.append(A[-1] + w / sum(widths))
    x0, x1 = STATIONS[0][0], STATIONS[-1][0]
    strip.keys, strip.ts = [x0, x1], [0.0, 1.0]
    N = t.n

    def uv(k, x):
        return ((strip.x0 + 0.25 + A[k] * (strip.w - 0.5)) / N, (strip.y0 + 0.5 + (x - x0) / (x1 - x0) * (strip.h - 1)) / N)

    rows = []
    for i, st in enumerate(STATIONS):
        xin = st[0] + WALL if i == 0 else (st[0] - WALL if i == len(STATIONS) - 1 else None)
        rows.append([p._add(q, {}) for q in ring(st, xin)])
    for j in range(len(STATIONS) - 1):
        xa, xb = STATIONS[j][0], STATIONS[j + 1][0]
        for k in range(8):
            k2 = (k + 1) % 8
            p._face((rows[j][k], rows[j + 1][k], rows[j + 1][k2], rows[j][k2]), 0,
                    [uv(k, xa), uv(k, xb), uv(k + 1, xb), uv(k + 1, xa)])
    out_sw, in_sw = t.strip(0, 240, 8, 8), t.strip(8, 240, 8, 8)
    s, b = rows[0], rows[-1]
    p._face((s[0], s[1], s[2], s[3]), 0, [out_sw.uv(0.5, 0.5)] * 4)       # transom, outside and in
    p._face((s[4], s[5], s[6], s[7]), 0, [in_sw.uv(0.5, 0.5)] * 4)
    p._face((b[3], b[2], b[1], b[0]), 0, [out_sw.uv(0.5, 0.5)] * 4)       # bow plate
    p._face((b[7], b[6], b[5], b[4]), 0, [in_sw.uv(0.5, 0.5)] * 4)
    rim = [uv(3, x0)] * 4                                                 # top edges of the transom and bow plate
    p._face((s[3], s[4], s[7], s[0]), 0, rim)
    p._face((b[0], b[7], b[4], b[3]), 0, rim)

    # benches: planks across the beam, on a riser
    wood = t.strip(0, 216, 128, 24)
    riser = t.strip(16, 240, 8, 8)
    for bx in BENCHES:
        _, ht, hb, g, bz = station(bx)
        half = hb + (ht - hb) * ((0.33 - bz) / (g - bz)) - WALL - 0.005
        d = math.sqrt(2)
        p.loft([R((bx, -half, 0.31), 0.14 * d, 0.02 * d), R((bx, half, 0.31), 0.14 * d, 0.02 * d)],
               n=4, axis=(0, 1, 0), ref=(1, 0, 0), phase=math.pi / 4, strip=wood)
        p.box((bx, 0, (0.285 + FLOOR - 0.03) / 2), (0.20, 0.5, 0.285 - FLOOR + 0.03), {}, uv=riser.uv(0.5, 0.5))

    # --- paint: a 0..A[3] is the outside (port side, bottom, starboard side)
    strip.fill(mul(HULL, 0.72), A[1], A[2])                               # bottom
    for k in (0, 2):                                                      # sides: grime low, a cream stripe high
        lo, hi = (A[k + 1], A[k]) if k == 0 else (A[k], A[k + 1])         # lo = chine edge, hi = gunwale edge
        strip.fill(None, lo, lo + (hi - lo) * 0.35, k=0.82)
        s0 = lo + (hi - lo) * 0.74
        strip.fill(CREAM, s0, s0 + (hi - lo) * 0.09)
        strip.vline(lo + (hi - lo) * 0.93, k=0.75)
    for k in (3, 7):
        strip.fill(ALU, A[k], A[k + 1])
    strip.fill(INSIDE, A[4], A[7])
    strip.fill(mul(INSIDE, 0.9), A[5], A[6])
    x = x0 + 0.3
    while x < x1 - 0.05:                                                  # ribs inside, seams outside
        strip.hline(x, A[4], A[7], k=0.72, w=2)
        strip.hline(x + 0.03, A[4], A[7], k=1.12)
        strip.hline(x, A[0], A[3], k=0.88)
        x += 0.3
    for a in np.linspace(A[5], A[6], 7)[1:-1]:                            # pressed keels along the floor
        strip.vline(a, k=0.86)
    out_sw.fill(mul(HULL, 0.92))
    in_sw.fill(mul(INSIDE, 0.85))
    riser.fill(mul(INSIDE, 0.7))
    wood.fill(WOOD)
    rng = np.random.default_rng(4)
    for i in range(26):
        wood.vline(rng.random(), k=0.80 + 0.14 * rng.random())
    wood.vline(0.25, k=0.5)
    wood.vline(0.5, k=0.6)
    wood.vline(0.75, k=0.5)
    t.noise(0.07, 2)
    p.mats = [material("boat_hull", image=t.image(), rough=0.7)]
    return p


NINE = ["XXX...XXX", "X.X...X.X", "XXX...XXX", "..X.....X", "XXX.X.XXX"]


def build_outboard():
    """Local to the pivot on top of the transom: +X into the boat, -X astern."""
    t = Tex("tex_outboard", 128, COWL)
    p = Part("Outboard")
    Zax = (0, 0, 1)
    cx = -0.17
    cowl = p.loft([R((cx, 0, 0.10), 0.13, 0.09), R((cx, 0, 0.15), 0.18, 0.115), R((cx, 0, 0.38), 0.18, 0.115),
                   R((cx - 0.01, 0, 0.45), 0.15, 0.095), R((cx - 0.02, 0, 0.475), 0.08, 0.05)],
                  n=10, axis=Zax, e=0.6, strip=t.strip(0, 0, 128, 48))
    leg = p.loft([R((-0.16, 0, -0.64), 0.055, 0.030), R((-0.15, 0, -0.10), 0.060, 0.038), R((-0.15, 0, 0.11), 0.075, 0.05)],
                 n=8, axis=Zax, e=0.8, strip=t.strip(0, 48, 64, 32))
    grey, black, steel = (t.strip(64 + i * 8, 48, 8, 8) for i in range(3))
    p.box((-0.045, 0, -0.07), (0.07, 0.20, 0.24), {}, uv=grey.uv(0.5, 0.5))
    p.box((0.03, 0, 0.012), (0.12, 0.20, 0.03), {}, uv=grey.uv(0.5, 0.5))                # hooked over the transom            # clamp bracket
    p.box((0.072, 0.06, -0.08), (0.03, 0.03, 0.16), {}, uv=steel.uv(0.5, 0.5))        # clamp screws
    p.box((0.072, -0.06, -0.08), (0.03, 0.03, 0.16), {}, uv=steel.uv(0.5, 0.5))
    p.box((-0.22, 0, -0.58), (0.30, 0.14, 0.014), {}, uv=grey.uv(0.5, 0.5))           # cavitation plate
    p.loft([R((-0.02, 0, -0.67), 0.02), R((-0.08, 0, -0.67), 0.048), R((-0.24, 0, -0.67), 0.048), R((-0.31, 0, -0.67), 0.03)],
           n=8, axis=(-1, 0, 0), ref=(0, 1, 0), strip=grey)                           # gearcase
    p.box((-0.17, 0, -0.77), (0.13, 0.012, 0.13), {}, uv=grey.uv(0.5, 0.5))           # skeg
    tiller = p.loft([R((-0.02, 0, 0.20), 0.020), R((0.15, 0, 0.21), 0.016), R((0.15, 0, 0.21), 0.024),
                     R((0.29, 0, 0.22), 0.024), R((0.295, 0, 0.22), 0.014)],
                    n=8, ref=(0, 1, 0), strip=t.strip(96, 48, 32, 64))
    p.box((-0.30, 0, 0.30), (0.03, 0.05, 0.03), {}, uv=black.uv(0.5, 0.5))            # pull-start handle
    # --- paint: around the cowl a 0 = front, 0.25 = port, 0.5 = back, 0.75 = starboard
    cowl.shade(lambda Aa, C: 1.0 + 0.5 * np.clip((C - 0.38) / 0.1, 0, 1))
    cowl.fill((0.72, 0.19, 0.16), 0, 1, 0.165, 0.195)
    cowl.fill(CREAM, 0, 1, 0.195, 0.205)
    cowl.hline(0.15, 0, 1, k=0.5, w=2)
    for a in (0.25, 0.75):
        cowl.bitmap(a, 0.30, NINE, {"X": CREAM})
    leg.fill((0.26, 0.27, 0.29))
    leg.shade(lambda Aa, C: 1.0 - 0.25 * np.clip((-0.2 - C) / 0.3, 0, 1))
    grey.fill((0.30, 0.31, 0.33))
    black.fill((0.08, 0.08, 0.09))
    steel.fill((0.66, 0.66, 0.64))
    tiller.fill((0.30, 0.31, 0.33))
    tiller.fill((0.08, 0.08, 0.09), 0, 1, 0.172, None)
    t.noise(0.06, 6)
    p.mats = [material("boat_outboard", image=t.image(), rough=0.5)]

    prop = Part("Prop")
    hub_uv = steel.uv(0.5, 0.5)
    prop.loft([R((0.02, 0, 0), 0.026), R((-0.05, 0, 0), 0.022), R((-0.07, 0, 0), 0.008)], n=6, axis=(-1, 0, 0), ref=(0, 1, 0), strip=steel)
    for i in range(3):
        rot = Matrix.Rotation(i * 2 * math.pi / 3, 3, "X") @ Matrix.Rotation(math.radians(28), 3, "Z")
        prop.box(Matrix.Rotation(i * 2 * math.pi / 3, 3, "X") @ Vector((-0.02, 0.06, 0)), (0.06, 0.085, 0.008), {}, rot=rot, uv=hub_uv)
    prop.mats = p.mats
    return p, prop


def main(do_export=True):
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    coll = collection("Boat")
    hull = build_hull().build(None, coll)
    ob_part, prop_part = build_outboard()
    outboard = ob_part.build(None, coll)
    prop = prop_part.build(None, coll)
    outboard.location = (STATIONS[0][0] - 0.02, 0, STATIONS[0][3])
    prop.parent = outboard
    prop.location = (-0.33, 0, -0.67)
    if do_export:
        os.makedirs(OUT, exist_ok=True)
        export([hull, outboard, prop], os.path.join(OUT, "boat.glb"))
    bpy.ops.object.select_all(action="DESELECT")
    return hull, outboard, prop


if __name__ == "__main__" or globals().get("RUN", False):
    main(globals().get("EXPORT", True))
