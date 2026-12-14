"""Builds the canoe and its paddle in Blender and exports
assets/models/boat/canoe.glb and assets/models/boat/paddle.glb.

Run inside Blender; it borrows build_angler.py's mesh and texture helpers, like
build_boat.py. Real-world metres. In the exported canoe the bow points down +X, up
is +Y, and the origin sits on the waterline amidships.

Canoe nodes: Canoe_Hull (hull, decks, seats, thwart and yoke) and Motor_Mount, an
empty on the port gunwale beside the stern seat where a trolling motor's bracket
will clamp on (the upgrade only has to hang its model there).

Paddle: a single-blade paddle. Its origin is the top of the grip, the shaft runs
down -Y (Godot) to the blade tip at -1.45, and the blade faces +/-Z.

Useful numbers for the game, in canoe metres (Godot axes):
    floor            y  0.11   (above the waterline and its ripples, as in the jon boat)
    seat tops        y  0.33   at x -1.30 (stern) and 1.15 (bow)
    thwart           x -0.62,  yoke x 0.35   (stand to fish between them)
    gunwale          y  0.40 amidships, 0.43 at the stern seat, half beam 0.30 there
"""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
_g = {"ROOT": ROOT, "__name__": "build_angler"}
exec(compile(open(os.path.join(ROOT, "tools", "blender", "build_angler.py")).read(), "build_angler.py", "exec"), _g)
Part, Tex, R, material, collection, export, mul = (_g[k] for k in ("Part", "Tex", "R", "material", "collection", "export", "mul"))

OUT = os.path.join(ROOT, "assets", "models", "boat")
GREEN = (0.15, 0.31, 0.23)       # old forest-green paint
INSIDE = (0.71, 0.64, 0.47)      # tan inside
WOOD = (0.66, 0.50, 0.30)        # ash gunwales, seats and thwarts
WEB = (0.80, 0.72, 0.52)         # woven seat
CREAM = (0.92, 0.89, 0.80)

FLOOR = 0.11                     # the floor sits above the waterline so the pond never shows inside the hull
WALL = 0.022
LIP = 0.036                      # width of the gunwale's top
SEATS = (-1.30, 1.15)
SEAT_TOP = 0.33
THWART, YOKE = -0.62, 0.35
DECK = 1.76                      # the ends are decked over past this
MOUNT = (-1.52, 0.27, 0.44)      # trolling motor bracket, port gunwale (Blender axes)
# |x|, half beam at the gunwale, gunwale height, keel height: the same fore and aft
STATIONS = [(0.00, 0.440, 0.400, -0.100), (0.60, 0.420, 0.400, -0.100), (1.10, 0.350, 0.415, -0.095),
            (1.50, 0.245, 0.445, -0.080), (1.75, 0.155, 0.475, -0.055), (1.90, 0.090, 0.500, -0.010),
            (2.00, 0.040, 0.535, 0.090), (2.05, 0.012, 0.560, 0.240)]
# the section from gunwale to keel as (share of the half beam, share of the depth): round amidships, a V at the ends
ROUND = [(1.00, 1.00), (0.98, 0.60), (0.86, 0.25), (0.55, 0.06)]
VEE = [(1.00, 1.00), (0.70, 0.62), (0.40, 0.30), (0.14, 0.08)]
XS = [-s[0] for s in reversed(STATIONS[1:])] + [s[0] for s in STATIONS]


def station(x):
    ax = abs(x)
    for a, b in zip(STATIONS, STATIONS[1:]):
        if ax <= b[0]:
            t = (ax - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3))
    return STATIONS[-1][1:]


def half_section(x):
    """Port side of the outer skin at x, gunwale first: [(y, z)] * 4."""
    hb, g, b = station(x)
    k = min(max((abs(x) - 1.0) / 0.9, 0.0), 1.0)
    return [(hb * (r[0] + (v[0] - r[0]) * k), b + (g - b) * (r[1] + (v[1] - r[1]) * k)) for r, v in zip(ROUND, VEE)]


def half_beam(x, z):
    """Inside half beam at height z."""
    pts = half_section(x)
    for (ya, za), (yb, zb) in zip(pts, pts[1:]):
        if z >= zb:
            return yb + (ya - yb) * (z - zb) / (za - zb) - WALL
    return pts[-1][0] - WALL


def ring(x):
    """Outer skin port gunwale to starboard gunwale (9 points), then the inner skin back
    again (9). Past DECK the inner skin closes up along the centre line, which decks the end."""
    hb, g, b = station(x)
    port = half_section(x)
    outer = [(x, y, z) for y, z in port] + [(x, 0.0, b)] + [(x, -y, z) for y, z in reversed(port)]
    if abs(x) > DECK:
        return outer + [(x, 0.0, g)] * 9
    inn = [(port[0][0] - LIP, g)] + [(max(y - WALL, 0.004), min(max(z + WALL, FLOOR), g - 0.02)) for y, z in port[1:]]
    inner = [(x, -y, z) for y, z in inn] + [(x, 0.0, FLOOR)] + [(x, y, z) for y, z in reversed(inn)]
    return outer + inner


def build_hull():
    t = Tex("tex_canoe", 256, GREEN)
    p = Part("Canoe_Hull")
    strip = t.strip(0, 0, 256, 196)
    # how much of the texture's width each face of the section gets, by its real width
    widths = [0.20, 0.18, 0.17, 0.24, 0.24, 0.17, 0.18, 0.20, 0.05, 0.20, 0.10, 0.13, 0.23, 0.23, 0.13, 0.10, 0.20, 0.05]
    A = [0.0]
    for w in widths:
        A.append(A[-1] + w / sum(widths))
    x0, x1 = XS[0], XS[-1]
    strip.keys, strip.ts = [x0, x1], [0.0, 1.0]
    N = t.n

    def uv(k, x):
        return ((strip.x0 + 0.25 + A[k] * (strip.w - 0.5)) / N, (strip.y0 + 0.5 + (x - x0) / (x1 - x0) * (strip.h - 1)) / N)

    rings = [ring(x) for x in XS]
    rows = [[p._add(q, {}) for q in r] for r in rings]
    for j in range(len(XS) - 1):
        xa, xb = XS[j], XS[j + 1]
        for k in range(18):
            k2 = (k + 1) % 18
            quad = [rings[j][k], rings[j + 1][k], rings[j + 1][k2], rings[j][k2]]
            if len({tuple(round(c, 5) for c in q) for q in quad}) < 3:
                continue                                                 # closed up under a deck
            p._face((rows[j][k], rows[j + 1][k], rows[j + 1][k2], rows[j][k2]), 0,
                    [uv(k, xa), uv(k, xb), uv(k + 1, xb), uv(k + 1, xa)])
    sw = t.strip(0, 240, 8, 8)
    p._face(tuple(rows[0][:9]), 0, [sw.uv(0.5, 0.5)] * 9)                 # the stems' narrow faces
    p._face(tuple(reversed(rows[-1][:9])), 0, [sw.uv(0.5, 0.5)] * 9)

    # seats: a woven panel in a wooden frame, hung just under the gunwales
    d = math.sqrt(2)
    seat = t.strip(0, 200, 128, 32)
    for sx in SEATS:
        half = half_beam(sx, SEAT_TOP) - 0.004
        p.loft([R((sx, -half, SEAT_TOP - 0.0125), 0.13 * d, 0.0125 * d), R((sx, half, SEAT_TOP - 0.0125), 0.13 * d, 0.0125 * d)],
               n=4, axis=(0, 1, 0), ref=(1, 0, 0), phase=math.pi / 4, strip=seat)
    # the thwart, and the carrying yoke amidships (wider, scooped for the shoulders)
    bar = t.strip(128, 200, 64, 32)
    g = station(THWART)[1]
    half = half_beam(THWART, g - 0.03)
    p.loft([R((THWART, -half, g - 0.03), 0.035 * d, 0.011 * d), R((THWART, half, g - 0.03), 0.035 * d, 0.011 * d)],
           n=4, axis=(0, 1, 0), ref=(1, 0, 0), phase=math.pi / 4, strip=bar)
    g = station(YOKE)[1]
    half = half_beam(YOKE, g - 0.03)
    p.loft([R((YOKE, y, g - 0.03), w * d, 0.012 * d) for y, w in
            ((-half, 0.04), (-0.22, 0.05), (-0.10, 0.075), (0.0, 0.05), (0.10, 0.075), (0.22, 0.05), (half, 0.04))],
           n=4, axis=(0, 1, 0), ref=(1, 0, 0), phase=math.pi / 4, strip=t.strip(192, 200, 64, 32))

    # --- paint. Faces 0..7 are the outside (port gunwale round to starboard), 8 and 17
    # the gunwale tops, 9..16 the inside.
    strip.fill(None, A[2], A[6], k=0.86)                                  # below the turn of the bilge: duller, scuffed
    strip.fill(None, A[3], A[5], k=0.88)
    for lo, hi in ((A[1], A[0]), (A[7], A[8])):                           # lo = lower edge, hi = gunwale edge
        strip.fill(WOOD, hi + (lo - hi) * 0.17, hi)                       # outwale
        strip.vline(hi + (lo - hi) * 0.19, k=0.6)
        strip.fill(CREAM, hi + (lo - hi) * 0.34, hi + (lo - hi) * 0.40)   # pinstripe
    for k in (8, 17):
        strip.fill(WOOD, A[k], A[k + 1])
    strip.fill(INSIDE, A[9], A[17])
    strip.fill(mul(INSIDE, 0.88), A[11], A[15])                           # floor
    x = x0 + 0.25
    while x < x1 - 0.2:                                                   # ribs inside
        strip.hline(x, A[9], A[17], k=0.80, w=2)
        strip.hline(x + 0.025, A[9], A[17], k=1.08)
        x += 0.22
    rng = np.random.default_rng(7)
    for i in range(22):                                                   # scratches along the bottom
        a = A[2] + (A[6] - A[2]) * rng.random()
        c = x0 + 0.3 + (x1 - x0 - 1.0) * rng.random()
        strip.vline(a, c, c + 0.1 + 0.3 * rng.random(), k=1.18)
    for dk in (x0, x1):                                                   # the decks are wood
        strip.fill(WOOD, A[8], A[9], min(dk, math.copysign(DECK - 0.02, dk)), max(dk, math.copysign(DECK - 0.02, dk)))
        strip.fill(WOOD, A[17], A[18], min(dk, math.copysign(DECK - 0.02, dk)), max(dk, math.copysign(DECK - 0.02, dk)))
    sw.fill(mul(GREEN, 0.9))
    # seat: `a` 0.5..0.75 is the top face, 0..0.25 the underside, the rest the frame's edges
    seat.plaid(4, WEB, 0.74)
    seat.fill(WOOD, 0.25, 0.5)
    seat.fill(WOOD, 0.75, 1.0)
    seat.fill(WOOD, 0.5, 0.535)
    seat.fill(WOOD, 0.715, 0.75)
    half = seat.keys[-1]
    seat.fill(WOOD, 0.0, 1.0, -half, -half + 0.07)
    seat.fill(WOOD, 0.0, 1.0, half - 0.07, half)
    for s in (bar, t.strip(192, 200, 64, 32)):
        s.fill(WOOD)
        for i in range(9):
            s.hline(s.keys[0] + (s.keys[-1] - s.keys[0]) * rng.random(), k=0.84 + 0.12 * rng.random())
    t.noise(0.07, 3)
    p.mats = [material("canoe_hull", image=t.image(), rough=0.65)]
    return p


def build_paddle():
    """Grip at the origin, shaft down -Z (Blender) to the blade tip, blade across X."""
    t = Tex("tex_paddle", 64, WOOD)
    p = Part("Paddle")
    Zax = (0, 0, -1)
    X = (1, 0, 0)
    s = t.strip(0, 0, 64, 64)
    p.loft([R((0, 0, 0.000), 0.030, 0.010), R((0, 0, -0.012), 0.050, 0.015), R((0, 0, -0.035), 0.046, 0.016),
            R((0, 0, -0.075), 0.020, 0.016), R((0, 0, -0.14), 0.0155, 0.0155), R((0, 0, -0.86), 0.0155, 0.0155),
            R((0, 0, -0.93), 0.024, 0.014), R((0, 0, -1.02), 0.062, 0.010), R((0, 0, -1.14), 0.088, 0.007),
            R((0, 0, -1.33), 0.092, 0.005), R((0, 0, -1.42), 0.074, 0.004), R((0, 0, -1.45), 0.040, 0.003)],
           n=8, axis=Zax, ref=X, strip=s)
    # keys run 0 (grip) to 1.45 (tip) along the axis
    s.shade(lambda Aa, C: 1.0 - 0.10 * np.clip((C - 0.9) / 0.5, 0, 1))
    s.fill(mul(WOOD, 1.12), 0, 1, 0.0, 0.08)                              # the grip, worn pale
    s.fill(GREEN, 0, 1, 1.30, 1.36)                                       # a band of the canoe's paint
    s.fill(mul(WOOD, 0.62), 0, 1, 1.415, None)                            # tip dark from the mud
    rng = np.random.default_rng(11)
    for i in range(10):
        s.vline(rng.random(), k=0.86 + 0.1 * rng.random())
    t.noise(0.06, 5)
    p.mats = [material("canoe_paddle", image=t.image(), rough=0.6)]
    return p


def main(do_export=True):
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    coll = collection("Canoe")
    hull = build_hull().build(None, coll)
    paddle = build_paddle().build(None, coll)
    mount = bpy.data.objects.new("Motor_Mount", None)
    mount.empty_display_size = 0.1
    mount.location = MOUNT
    coll.objects.link(mount)
    if do_export:
        os.makedirs(OUT, exist_ok=True)
        export([hull, mount], os.path.join(OUT, "canoe.glb"))
        export([paddle], os.path.join(OUT, "paddle.glb"))
    # for looking at it: the paddle laid across the gunwales
    paddle.rotation_euler = (math.radians(90), 0, 0)
    paddle.location = (-0.9, -0.72, 0.45)
    bpy.ops.object.select_all(action="DESELECT")
    return hull, paddle, mount


if __name__ == "__main__" or globals().get("RUN", False):
    main(globals().get("EXPORT", True))
