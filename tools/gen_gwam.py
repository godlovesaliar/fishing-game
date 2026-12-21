"""Builds data/maps/agawam_mill_pond.txt (map two, "the 'Gwam") from a satellite screenshot.

Agawam Mill Pond + Spectacle Pond, Wareham, MA. Water, cranberry bogs, sand and woods are read
from the colors of docs/reference/gwam/gwam_overview.png (Booker's Google Maps shot, north up,
about 1.57 m per pixel: the 500 ft scale bar is ~97 px). Roads are traced by hand below, in
screenshot pixels. Depths follow the MassWildlife depth map (docs/reference/gwam/agawam_depth_map.png,
Nov 2018): Mill Pond averages 4 ft, an old river channel of 5-10 ft runs down the middle, and the
deepest water (13 ft) is in the small basin between Route 25 and the dam. Spectacle Pond has no
published depth map, so its depths are game design (a kettle pond, deeper in the middle of each lobe).

Things that are guesses (not seen in a photo or map) are marked INFERRED.

One tile here is about 8.6 m of real ground, so the map is compressed about 1:3.5 into 2.5 m game
tiles (Turner Pond is 1:2.4; this area is about twice as big). Shapes are kept.

Run from the repo root (needs Pillow):  python tools/gen_gwam.py
"""
import math
import os
import random
from collections import deque

from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..")
SHOT = os.path.join(ROOT, "docs", "reference", "gwam", "gwam_overview.png")
OUT = os.path.join(ROOT, "data", "maps", "agawam_mill_pond.txt")

X0, Y0, X1, Y1 = 640, 0, 2040, 1278      # crop of the screenshot, in screenshot pixels
S = 5.5                                  # screenshot pixels per tile
W = int((X1 - X0) / S)
H_SHOT = int((Y1 - Y0) / S)
EXTRA = 16                               # rows below the screenshot: Cranberry Hwy, the dam, the tidal river
H = H_SHOT + EXTRA
rng = random.Random(1832)                # the year the herring run became an official managed run


def tile_of(xs, ys):
    return (int((xs - X0) / S), int((ys - Y0) / S))


def to_tiles(pts):
    return [((xs - X0) / S, (ys - Y0) / S) for xs, ys in pts]


# ------------------------------------------------------------------ hand-traced lines (screenshot px)
# Route 25 (Blue Star Memorial Hwy), center of the two carriageways. Fenced; you cross it only
# where Glen Charlie Rd and Maple Springs Rd pass under it.
RT25 = [(560, 900), (760, 960), (900, 1020), (1100, 1100), (1300, 1132), (1600, 1158), (1800, 1110),
        (1950, 1010), (2100, 900)]
GLEN_CHARLIE = [(1030, 1290), (1050, 1180), (1070, 1100), (1100, 930), (1120, 770), (1160, 660),
                (1220, 600), (1300, 590), (1480, 588), (1600, 578), (1700, 540), (1790, 508),
                (1850, 430), (1885, 345), (1960, 305), (2060, 260)]
MAPLE_SPRINGS = [(955, 0), (955, 300), (952, 470), (935, 560), (895, 630), (800, 710), (700, 780), (560, 850)]
CRANBERRY_HWY = [(560, 1288), (800, 1290), (1000, 1292), (1200, 1294), (1500, 1296), (2100, 1298)]   # INFERRED below the shot
SPECTACLE_POND_RD = [(1110, 1070), (1200, 1080), (1300, 1075), (1420, 1035), (1520, 990)]
STATE_BOG_RD = [(1180, 1060), (1260, 1055), (1290, 1030)]
OLD_WOODS = [(1135, 740), (1210, 760), (1290, 790), (1330, 810)]
AGAWAM_DR = [(1160, 660), (1150, 620), (1170, 590), (1230, 560), (1300, 540)]
# (LAKE_SHORE removed 2026-12-20: traced into the water, it ended halfway across the lake)
LAKEVIEW = [(1090, 830), (1070, 900), (1060, 960)]
AMES_ISLAND = [(708, 1290), (710, 1200), (716, 1150)]          # dirt road beside the boatyard (Booker's zoom)
OUTPOST = [(1230, 0), (1250, 120), (1320, 220), (1450, 240), (1560, 260)]
ROADS = [   # (widened 2026-12-21 for the truck, Booker)
         ("road", 2.8, GLEN_CHARLIE), ("road", 2.8, MAPLE_SPRINGS), ("road", 3.0, CRANBERRY_HWY),
         ("road", 2.4, SPECTACLE_POND_RD), ("road", 2.2, STATE_BOG_RD), ("road", 2.2, OLD_WOODS),
         ("road", 2.2, AGAWAM_DR), ("road", 2.2, LAKEVIEW),
         ("dirt", 1.8, AMES_ISLAND), ("road", 2.2, OUTPOST)]
HIGHWAY = ("road", 5.0, RT25)

# The old river channel (5-10 ft on the depth map): from the NE inflow, along the main body,
# down the south arm, under Route 25, to the dam.
CHANNEL = [(1990, 30), (1900, 180), (1800, 330), (1700, 430), (1600, 455), (1450, 470), (1300, 470),
           (1200, 500), (1120, 560), (1070, 640), (1045, 760), (1010, 880), (930, 975), (895, 1025),
           (860, 1110), (840, 1200), (845, 1278)]
# The north arm up to Maple Springs Brook (shallow, the bowfin's home at its top).
NORTH_ARM_TIP = (1050, 115)
DEEP_HOLE = (850, 1230)                  # 13 ft, by the dam
# Where Route 25 crosses the water (a bridge: boats pass under).
UNDER_RT25 = [(905, 990), (885, 1050)]
# Spectacle Pond's outlet stream, toward the Agawam. INFERRED course (only "a small stream drains
# into the Agawam River" is known); a culvert under Glen Charlie Rd, too small for any boat.
SPECTACLE_STREAM = [(1290, 870), (1220, 880), (1150, 885), (1090, 895), (1045, 900)]

# The house peninsula that pinches Spectacle into two lobes (Old Woods Rd), drawn as land
# because the photo's shadows blur it.
PENINSULA = [(1285, 735), (1330, 748), (1362, 758), (1368, 772), (1340, 790), (1300, 812)]

# Seeds that pick which water areas belong to the map (screenshot px)
SEEDS = {"mill": (1300, 470), "spectacle": (1420, 820), "basin": (850, 1150)}

# Places (screenshot px)
RAMP = (790, 1240)                       # MassWildlife concrete ramp, 2844 Cranberry Hwy
BOATYARD = (690, 1205)                   # boat storage yard + rental shack (fictional business)
WHITLOCKS = (1422, 560)                  # Whitlock's Landing: gravel lot, kiosk, boulders, short path
SPECTACLE_ACCESS = (1445, 612)           # MassWildlife cartop launch on Spectacle's north shore
CAMP = (1000, 300)                       # INFERRED primitive campsite in the Maple Springs WMA pines
BUS_STOP = (850, 1286)                   # INFERRED: on Cranberry Hwy by the ramp


def dist_seg(p, a, b):
    ax, ay = a
    bx, by = b
    px, py = p
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def dist_line(p, pts):
    return min(dist_seg(p, a, b) for a, b in zip(pts, pts[1:]))


def line_tiles(pts_tiles, half):
    """Tiles within `half` tiles of a polyline given in tile coordinates."""
    out = set()
    for (xa, ya), (xb, yb) in zip(pts_tiles, pts_tiles[1:]):
        x_lo, x_hi = int(min(xa, xb) - half - 1), int(max(xa, xb) + half + 2)
        y_lo, y_hi = int(min(ya, yb) - half - 1), int(max(ya, yb) + half + 2)
        for y in range(max(0, y_lo), min(H, y_hi)):
            for x in range(max(0, x_lo), min(W, x_hi)):
                if dist_seg((x + 0.5, y + 0.5), (xa, ya), (xb, yb)) <= half:
                    out.add((x, y))
    return out


def classify():
    """Per-tile water mask and land class, read from the screenshot's colors."""
    img = Image.open(SHOT).convert("RGB")
    w, h = img.size
    px = img.load()
    water = Image.new("L", (w, h), 0)
    wp = water.load()
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if b - g >= 12 and b - r >= 22 and r + g + b < 230:
                wp[x, y] = 255
    # close small gaps (map labels over the water), then drop specks
    water = water.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9)).filter(ImageFilter.MedianFilter(7))
    wp = water.load()
    small = img.resize((int(w / S), int(h / S)), Image.BOX)
    sp = small.load()
    wet = {}
    land = {}
    near_roads = set()
    for _, width, pts in ROADS:
        near_roads |= line_tiles(to_tiles(pts), width / 2 + 5)
    for ty in range(H_SHOT):
        for tx in range(W):
            x0 = int(X0 + tx * S)
            y0 = int(Y0 + ty * S)
            n = c = 0
            for yy in range(y0, min(h, int(y0 + S))):
                for xx in range(x0, min(w, int(x0 + S))):
                    n += 1
                    c += wp[xx, yy] > 0
            wet[(tx, ty)] = n > 0 and c * 2 >= n
            sx = min(small.size[0] - 1, int((X0 + (tx + 0.5) * S) / S))
            sy = min(small.size[1] - 1, int((Y0 + (ty + 0.5) * S) / S))
            r, g, b = sp[sx, sy]
            tot = r + g + b
            if r > g + 8 and r >= b and tot < 330:
                land[(tx, ty)] = "M"          # cranberry bog (dark red)
            elif tot > 450 and r > b + 18:
                land[(tx, ty)] = "s"          # sand pit / bare sand
            elif tot > 240 and (tx, ty) in near_roads:
                land[(tx, ty)] = "."          # yards, lots, rooftops, lawns (woods and yards look alike
                                              # from above, so only near the neighborhood roads)
            else:
                land[(tx, ty)] = "T"          # pitch pine, oak
    return wet, land


def point_in(poly, p):
    x, y = p
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def flood(wet, seed):
    q = deque([seed])
    seen = {seed}
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in seen and wet.get(n):
                seen.add(n)
                q.append(n)
    return seen


def main():
    wet, land = classify()
    # the bridge under Route 25 joins the ramp basin to the pond
    for t in line_tiles(to_tiles(UNDER_RT25), 2.2):
        wet[t] = True
    poly = [((x - X0) / S, (y - Y0) / S) for x, y in PENINSULA]
    for t in list(wet):
        if wet[t] and point_in(poly, (t[0] + 0.5, t[1] + 0.5)):
            wet[t] = False
            land[t] = "."
    areas = {}
    for name, pt in SEEDS.items():
        t = tile_of(*pt)
        if not wet.get(t):
            # nudge to the nearest wet tile
            t = min((k for k, v in wet.items() if v), key=lambda k: (k[0] - t[0]) ** 2 + (k[1] - t[1]) ** 2)
        areas[name] = flood(wet, t)
    mill = areas["mill"] | areas["basin"]
    spec = areas["spectacle"] - mill
    water = mill | spec

    grid = [["T"] * W for _ in range(H)]
    for (x, y), c in land.items():
        grid[y][x] = c
    # drop specks: a lone bog or sand tile in the woods is a shadow in the photo
    for (x, y), c in land.items():
        if c in "Ms":
            same = sum(land.get((x + dx, y + dy)) == c for dx in (-1, 0, 1) for dy in (-1, 0, 1)) - 1
            if same < 3:
                grid[y][x] = "T"
    # below the screenshot: woods and yards along Cranberry Hwy (INFERRED)
    for y in range(H_SHOT, H):
        for x in range(W):
            grid[y][x] = "." if y < H_SHOT + 6 and rng.random() < 0.5 else "T"

    # distance to shore, in tiles, for every water tile
    dist = {}
    q = deque()
    for t in water:
        x, y = t
        if any((x + dx, y + dy) not in water for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
            dist[t] = 1
            q.append(t)
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n in water and n not in dist:
                dist[n] = dist[(x, y)] + 1
                q.append(n)

    ch = to_tiles(CHANNEL)
    deep = tile_of(*DEEP_HOLE)
    arm_tip = tile_of(*NORTH_ARM_TIP)
    for t in mill:
        x, y = t
        d = dist[t]
        c_d = dist_line((x + 0.5, y + 0.5), ch)
        if math.hypot(x - deep[0], y - deep[1]) < 5 and d >= 2:
            c = "3"                                       # 13 ft by the dam
        elif c_d < 2.2 and d >= 2:
            c = "2"                                       # old river channel, 5-10 ft
        elif d <= 1:
            c = "1"
        elif d <= 3 or rng.random() < 0.25:
            c = "1"
        else:
            c = "h"                                       # the 4 ft average
        # weeds throughout (MassWildlife: aquatic vegetation common throughout)
        r = rng.random()
        if c == "1":
            if math.hypot(x - arm_tip[0], y - arm_tip[1]) < 22 and r < 0.45:
                c = "l"                                   # lily pads up the north arm
            elif r < 0.30:
                c = "v"
            elif r < 0.34 and d == 1:
                c = "q"                                   # blowdowns off the wooded shore
        elif c == "h":
            if r < 0.32:
                c = "g"
            elif r < 0.36:
                c = "x"                                   # old stumps from when the pond was flooded
        elif c == "2" and r < 0.05:
            c = "o"
        grid[y][x] = c

    # Spectacle Pond: a clear kettle pond, deeper in the middle of each lobe (design, no survey)
    for t in spec:
        x, y = t
        d = dist[t]
        c = "1" if d <= 1 else "h" if d <= 3 else "2" if d <= 6 else "3" if d <= 9 else "4"
        r = rng.random()
        if c == "1" and r < 0.08:
            c = "v"
        elif c == "1" and r < 0.11:
            c = "q"
        elif c == "h" and r < 0.06:
            c = "g"
        elif c == "2" and r < 0.04:
            c = "r"
        grid[y][x] = c

    # riprap under the Route 25 bridge
    for t in line_tiles(to_tiles(UNDER_RT25), 3.0):
        if t in water and grid[t[1]][t[0]] in "2h":
            grid[t[1]][t[0]] = "k"

    # Spectacle's outlet stream (INFERRED course): 1 tile wide, cut by Glen Charlie Rd's culvert
    stream = line_tiles(to_tiles(SPECTACLE_STREAM), 0.55)
    for x, y in stream:
        if (x, y) not in water:
            grid[y][x] = "1"

    # roads (walkable, drawn smooth from the "# line" entries)
    hw = line_tiles(to_tiles(HIGHWAY[2]), HIGHWAY[1] / 2)
    road_tiles = set()
    for _, width, pts in ROADS:
        road_tiles |= line_tiles(to_tiles(pts), width / 2)
    for x, y in line_tiles(to_tiles(HIGHWAY[2]), HIGHWAY[1] / 2 + 4):
        if grid[y][x] == "s":
            grid[y][x] = "."                              # the highway's shoulders, not sand
    for x, y in hw:
        if (x, y) in water:
            grid[y][x] = "U"                              # the bridge: boats pass under
        else:
            grid[y][x] = "X"                              # fenced highway: no walking along Route 25
    for x, y in road_tiles:
        if grid[y][x] in "1hvlgqx2" and (x, y) not in water:
            grid[y][x] = "="                              # Spectacle's stream goes through a pipe here
        elif (x, y) in water:
            continue
        else:
            grid[y][x] = "="

    # Cranberry Hwy is the dam: the pond's south end runs into it, the herring ladder and a
    # spillway pass under, and the tidal river runs on south (INFERRED shape below the shot).
    dam_row = int(CRANBERRY_HWY[1][1] / S)
    # the basin's south end in the shot: its lowest rows near the deep hole (Spectacle is
    # far to the east), then a channel carved from there down to the dam
    hx = tile_of(*DEEP_HOLE)[0]
    near = [(x, y) for x, y in mill if abs(x - hx) < 30]
    bottom = max(y for x, y in near)
    basin_cols = sorted(x for x, y in near if y >= bottom - 2)
    dam_x = sum(basin_cols) // len(basin_cols) if basin_cols else hx
    for y in range(bottom - 1, dam_row - 1):
        for x in range(dam_x - 5, dam_x + 6):
            if grid[y][x] not in "=U":
                grid[y][x] = "3" if abs(x - dam_x) < 3 else "2" if abs(x - dam_x) < 5 else "1"
                water.add((x, y))
                mill.add((x, y))
    for x in range(dam_x - 6, dam_x + 7):
        for y in (dam_row - 1, dam_row, dam_row + 1):
            grid[y][x] = "Z"
    tidal = set()
    wig = 0.0
    for y in range(dam_row + 2, H):
        wig += rng.uniform(-0.6, 0.6)
        cx = dam_x + 2 + int(wig)
        for x in range(cx - 2, cx + 3):
            grid[y][x] = "2" if abs(x - cx) < 2 else "1"
            tidal.add((x, y))

    # ---------------------------------------------------------------- places
    # ---- the ramp corner, laid out from Booker's zoomed shot (refs/10_ramp_zoom.png): the
    # MassWildlife lot (2844 Cranberry Hwy) sits between dirt Ames Island Rd and the basin; a
    # drive runs up the lot's east side and turns east down a wide concrete ramp into the basin's
    # NW corner; a mown field north of the lot; the boatyard's rows of boats west of Ames Island
    # Rd with its shop by the highway. No houses on this side.
    rx, ry = tile_of(*RAMP)
    shore = min((t for t in mill if dist.get(t, 9) == 1 and t[1] < dam_row - 5),
                key=lambda t: (t[0] - rx) ** 2 + (t[1] - ry) ** 2)
    sx, sy = shore
    lx = sx - 1                                           # first land tile west of the water
    while lx > 0 and (lx, sy) in water:
        lx -= 1
    ames_x = lx - 11
    zone_x0, zone_y0 = 1, dam_row - 26
    # clear the corner: trees and sand go, the shore keeps a fringe of trees
    for y in range(zone_y0, dam_row - 1):
        for x in range(zone_x0, lx + 1):
            if grid[y][x] in "Ts,M.X=" and (x, y) not in water:
                grid[y][x] = "."
    for y in range(zone_y0, dam_row - 1):                 # brushy strip along the basin shore
        for x in range(lx - 1, lx + 1):
            if grid[y][x] == "." and abs(y - sy) > 2:
                grid[y][x] = "T"
    # the ramp: two lanes wide, from the drive down into the water
    for y in (sy - 1, sy, sy + 1):
        for x in range(lx - 2, lx + 1):
            grid[y][x] = "R"
    boat = (lx + 2, sy + 2)
    if (boat[0], boat[1]) not in water:
        boat = (lx + 2, sy)
    grid[boat[1]][boat[0]] = "B"
    # the paved lot by the highway, and the drive up its east side to the ramp
    lot = (lx - 8, dam_row - 8, lx - 3, dam_row - 2)     # x0, y0, x1, y1 (tiles, inclusive)
    for y in range(lot[1], lot[3] + 1):
        for x in range(lot[0], lot[2] + 1):
            grid[y][x] = "="
    for y in range(sy - 1, lot[1]):
        for x in (lx - 4, lx - 3):
            grid[y][x] = "="
    # the field north of the lot stays mown grass ("." already)
    # Ames Island Rd: dirt, from the highway north past the boatyard
    ames_line = [(ames_x + 1.0, dam_row + 0.5), (ames_x + 1.0, zone_y0 + 4.0), (ames_x + 2.5, zone_y0 - 1.0)]
    for x, y in line_tiles(ames_line, 0.8):
        if grid[y][x] in ".T,Ms":
            grid[y][x] = "="
    # the boathouse by the highway, west of Ames Island Rd: the 'Gwam's one shop (Harry's:
    # bait, food, coffee, tent and boat rentals). The map's one H/W/O shop building, door on
    # the highway side. The yard of boats is north of it. (Booker 2026-12-20: one shop, here.)
    bx, by = ames_x - 8, dam_row - 6
    for y in range(by, by + 3):
        for x in range(bx, bx + 5):
            grid[y][x] = "W" if y == by + 2 else "H"
    door = (bx + 2, by + 2)
    grid[door[1]][door[0]] = "O"
    shack_path = [(door[0] + 0.5, door[1] + 1.0), (door[0] + 0.5, dam_row - 0.2)]
    yard_c = ((zone_x0 + ames_x - 1) / 2.0 + 0.5, (zone_y0 + by - 1) / 2.0 + 0.5)
    yard_size = (ames_x - 1 - zone_x0 - 1, by - 2 - zone_y0)
    # boats on the other side of the road too, north of the field (as in the shot)
    yard2_c = ((ames_x + 2 + lx - 2) / 2.0, (zone_y0 + dam_row - 16) / 2.0)
    yard2_size = (lx - 2 - ames_x - 3, dam_row - 16 - zone_y0 - 1)

    # player start: the bus stop on the highway shoulder, between Ames Island Rd and the lot
    start = (ames_x - 2, dam_row - 2)
    grid[start[1]][start[0]] = "@"

    # campsite in the WMA pines (INFERRED)
    cx, cy = tile_of(*CAMP)
    camp = min(((x, y) for y in range(cy - 15, cy + 15) for x in range(cx - 15, cx + 15)
                if 0 < x < W and 0 < y < H and grid[y][x] in "T." and
                any((x + dx, y + dy) in mill for dx in (-2, 0, 2) for dy in (-2, 0, 2))),
               key=lambda t: (t[0] - cx) ** 2 + (t[1] - cy) ** 2)
    grid[camp[1]][camp[0]] = "K"

    # houses along the neighborhood roads (yards read from the photo)
    props = []
    taken = set()
    for _, width, pts in ROADS[:1] + ROADS[3:8]:
        tp = to_tiles(pts)
        for (xa, ya), (xb, yb) in zip(tp, tp[1:]):
            seg = math.hypot(xb - xa, yb - ya)
            ang = math.atan2(yb - ya, xb - xa)
            nx, ny = -math.sin(ang), math.cos(ang)
            k = 2.0
            while k < seg - 1:
                for side in (1, -1):
                    hx = xa + (xb - xa) * k / seg + nx * side * (width / 2 + 2.2)
                    hy = ya + (yb - ya) * k / seg + ny * side * (width / 2 + 2.2)
                    cells = [(int(hx) + dx, int(hy) + dy) for dx in (0, 1) for dy in (0, 1)]
                    if not (hx < lx + 1 and hy > zone_y0 - 2) and all(0 < cx2 < W - 1 and 0 < cy2 < H - 1 and grid[cy2][cx2] in ".T," and
                           (cx2, cy2) not in taken for cx2, cy2 in cells) and \
                            sum(land.get(c2, "T") == "." for c2 in cells) >= 2:
                        for cx2, cy2 in cells:
                            grid[cy2][cx2] = "X"
                        taken.update((cx2 + dx, cy2 + dy) for cx2, cy2 in cells for dx in (-2, -1, 0, 1, 2) for dy in (-2, -1, 0, 1, 2))
                        face = ang + (math.pi / 2 if side > 0 else -math.pi / 2)
                        props.append(("house", int(hx) + 1.0, int(hy) + 1.0, -face))
                k += 4.0 + rng.random() * 2.5

    # map border: woods all the way round (keep roads and water)
    for y in range(H):
        for x in range(W):
            if (x == 0 or y == 0 or x == W - 1 or y == H - 1) and grid[y][x] in ".,Ms":
                grid[y][x] = "T"

    # spots the 3D world can draw (unknown kinds are ignored until a builder knows them)
    spots = [
        ("fish_ladder", dam_x - 4 + 0.5, dam_row + 0.5, 0),
        ("spillway", dam_x + 0.5, dam_row + 0.5, 0),
        ("tidal", dam_x + 2.5, dam_row + 6.0, 0),
        ("mw_sign", lot[2] + 0.2, lot[3] + 0.6, 0),          # MassWildlife access sign at the lot entrance
        ("ramp", lx - 2.0, sy + 0.5, 0, 6.0, 3.0),          # concrete ramp slab: top edge x, mid y, yaw, length, width
        ("lot", (lot[0] + lot[2] + 1) / 2.0, (lot[1] + lot[3] + 1) / 2.0, lot[2] - lot[0] + 1, lot[3] - lot[1] + 1),
        ("boatyard", yard_c[0], yard_c[1], yard_size[0], yard_size[1]),
        ("boatyard", yard2_c[0], yard2_c[1], yard2_size[0], yard2_size[1]),
        ("bus_stop", start[0] + 0.5, start[1] + 0.5, 0),
        ("kiosk", *[v + 0.5 for v in tile_of(*WHITLOCKS)], 0),
        ("launch", *[v + 0.5 for v in tile_of(*SPECTACLE_ACCESS)], 0),
        ("herring", *[v + 0.5 for v in tile_of(870, 1150)], 0),  # where the herring stack up in spring
        ("angler_boats", lx + 2.5, sy + 4.5, 2),                 # boats launch here; how many
    ]
    # other anglers (scripts/iso/other_anglers.gd): a friendly local fishing the dam basin's
    # east shore (the water-clearing tip), a shore angler at Whitlock's, two boats, and the
    # holes the boats move between (open water near weeds, logs or the old channel)
    def shore_near(tx, ty, wset):
        best = None
        for y in range(ty - 8, ty + 9):
            for x in range(tx - 8, tx + 9):
                if 0 < x < W - 1 and 0 < y < H - 1 and grid[y][x] in ".,s" and \
                        any((x + dx, y + dy) in wset for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    d = (x - tx) ** 2 + (y - ty) ** 2
                    if best is None or d < best[0]:
                        wx, wy = next((x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)) if (x + dx, y + dy) in wset)
                        best = (d, x, y, math.atan2(wy - y, wx - x))
        return best
    loc = shore_near(lx + 12, dam_row - 3, mill)
    wl = shore_near(*tile_of(*WHITLOCKS), mill) or shore_near(tile_of(*WHITLOCKS)[0] - 8, tile_of(*WHITLOCKS)[1] + 8, mill)
    holes = []
    cands = [t for t in mill if grid[t[1]][t[0]] in "hg2xo" and t[1] < dam_row - 12]
    rng.shuffle(cands)
    for t in cands:
        if all((t[0] - h[0]) ** 2 + (t[1] - h[1]) ** 2 > 14 ** 2 for h in holes):
            holes.append(t)
        if len(holes) >= 14:
            break
    if loc:
        spots.append(("angler_local", loc[1] + 0.5, loc[2] + 0.5, round(loc[3], 2)))
    if wl:
        spots.append(("angler_shore", wl[1] + 0.5, wl[2] + 0.5, round(wl[3], 2)))
    for h in holes:
        spots.append(("fishing_hole", h[0] + 0.5, h[1] + 0.5))
    legend_t = tile_of(*NORTH_ARM_TIP)
    if legend_t not in mill:
        legend_t = min(mill, key=lambda t: (t[0] - legend_t[0]) ** 2 + (t[1] - legend_t[1]) ** 2)

    # report: which water is reachable by boat from the ramp
    wetc = lambda c: c in "1h234vglqoxrkUBFJ"
    q = deque([boat])
    seen = {boat}
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and wetc(grid[n[1]][n[0]]):
                seen.add(n)
                q.append(n)
    for name, pt in (("main pond", SEEDS["mill"]), ("north arm (bowfin)", NORTH_ARM_TIP),
                     ("spectacle (should be NO)", SEEDS["spectacle"])):
        t = tile_of(*pt)
        print(f"  {name} reachable by boat: {t in seen} ({grid[t[1]][t[0]]})")
    print(f"  water tiles: mill {len(mill)}, spectacle {len(spec)}, houses {len(props)}")

    header = f"""# Agawam Mill Pond + Spectacle Pond ("the 'Gwam"), Wareham, MA. Generated by tools/gen_gwam.py
# from docs/reference/gwam/gwam_overview.png; edit the script, not this file.
# {W} x {H} tiles; one tile is about 8.6 m of real ground (compressed about 1:3.5).
# Land:   . yards/lots   T pitch pine/oak   M cranberry bog   s sand   = road   Z dam (Cranberry Hwy)
#         X building or fenced highway (houses drawn from "# prop" lines)   R concrete ramp   D dock
#         H/W/O boathouse shop (O door)   @ player start (bus stop)   K campsite (WMA pines)
# Water:  1 shallow 1 m   h flats 1.8 m (the 4 ft average)   2 old river channel 2.8 m   3 deep 5 m   4 kettle 7.5 m
# Cover:  v weeds (1)   g weeds (h)   l lily pads (1)   q blowdown (1)   o sunken log (2)   x stumps (h)
#         r rocks (2)   k riprap (3)   U Route 25 bridge (boats pass under)   B boat start
# Spots:  "# spot <kind> x,y a b": fish_ladder, spillway, tidal, mw_sign, boatyard, bus_stop, kiosk, launch, herring
# Legendary fish home (huge bowfin, Maple Springs Brook inflow): tile {legend_t[0]},{legend_t[1]}
"""
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(header)

        def tl(pts):
            return " ".join(f"{(xs - X0) / S:.2f},{(ys - Y0) / S:.2f}" for xs, ys in pts)
        for kind, width, pts in ROADS + [HIGHWAY]:
            if pts is AMES_ISLAND:
                f.write(f"# line {kind} {width} " + " ".join(f"{x:.2f},{y:.2f}" for x, y in ames_line) + "\n")
                continue
            f.write(f"# line {kind} {width} {tl(pts)}\n")
        for (cx_, cy_), (sw_, sh_) in ((yard_c, yard_size), (yard2_c, yard2_size)):   # gravel under the stored boats
            f.write(f"# line gravel {sh_ + 1:.1f} {cx_ - sw_ / 2 - 0.5:.2f},{cy_:.2f} {cx_ + sw_ / 2 + 0.5:.2f},{cy_:.2f}\n")
        lot_mid = (lot[1] + lot[3] + 1) / 2.0
        f.write(f"# line lot {lot[3] - lot[1] + 1} {lot[0]:.2f},{lot_mid:.2f} {lot[2] + 1:.2f},{lot_mid:.2f}\n")
        f.write(f"# line lot 2.0 {lx - 3.0:.2f},{lot[1] + 0.5:.2f} {lx - 3.0:.2f},{sy + 0.5:.2f} {lx - 1.5:.2f},{sy + 0.5:.2f}\n")
        f.write("# line trail 0.9 " + " ".join(f"{x:.2f},{y:.2f}" for x, y in shack_path) + "\n")
        for kind, px_, py_, ang in props:
            f.write(f"# prop {kind} {px_:.2f},{py_:.2f} {ang:.2f}\n")
        for sp in spots:
            f.write(f"# spot {sp[0]} {sp[1]:.2f},{sp[2]:.2f} " + " ".join(f"{v:g}" for v in sp[3:]) + "\n")
        for row in grid:
            f.write("".join(row) + "\n")
    print(f"wrote {OUT}: {W}x{H}, start {start}, boat {boat}, shack door {door}, camp {camp}, legend {legend_t}")


if __name__ == "__main__":
    main()
