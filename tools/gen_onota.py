"""Builds data/maps/onota_lake.txt (map four, Onota Lake, Pittsfield, MA).

The shoreline and depths are read from the colors of the MassWildlife depth map
(docs/reference/onota/onota_depth_map.png, July 2016, 5 ft contours). Roads, streams and marshes
are traced by hand below from the same sheet.

All hand-traced points are in "sheet" pixels: the depth map at 200 dpi, less an offset of (66, 334).
791 of them make a mile. One tile is about 12 m of real ground, so the lake is compressed about 1:5
into 2.5 m game tiles. The ramp lot, the shop and the houses are at game size, so there are far fewer
houses than in real life.

Things that are guesses (not seen in a photo or map) are marked INFERRED.

Run from the repo root (needs Pillow):  python tools/gen_onota.py
"""
import math
import os
import random
from collections import Counter, deque

from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..")
SHEET = os.path.join(ROOT, "docs", "reference", "onota", "onota_depth_map.png")
OUT = os.path.join(ROOT, "data", "maps", "onota_lake.txt")

OFF = (66, 334)
X0, Y0, X1, Y1 = 60, -40, 1488, 1790
S = 6.0                                  # sheet pixels per tile
W = int((X1 - X0) / S)
H = int((Y1 - Y0) / S)
rng = random.Random(653)                 # its acres

# contour band colors -> the band's shallow edge, in feet
BANDS = {(199, 255, 253): 0, (156, 250, 255): 5, (127, 235, 235): 10, (69, 232, 237): 15, (0, 202, 242): 20,
         (36, 189, 255): 25, (33, 163, 255): 30, (10, 141, 255): 35, (27, 127, 242): 40, (59, 110, 237): 45,
         (54, 87, 235): 50, (31, 84, 219): 55, (23, 77, 212): 65}

# ------------------------------------------------------------------ hand-traced lines (sheet px)
DAN_CASEY = [(733, 48), (820, 52), (900, 62), (1010, 80), (1126, 108)]
PECKS = [(1130, -60), (1128, 40), (1130, 115), (1150, 180), (1192, 268), (1245, 350), (1310, 428), (1392, 505), (1450, 585), (1510, 670)]
CHURCHILL = [(748, -60), (733, 48), (712, 140), (686, 210), (600, 262), (490, 306), (446, 345), (418, 415), (335, 535),
             (285, 600), (225, 730), (165, 860), (100, 1000), (30, 1130)]
WEST_RD = [(585, 706), (510, 785), (425, 868), (350, 950), (290, 1010), (228, 1075), (208, 1140), (212, 1240), (212, 1330),
           (165, 1395), (108, 1460), (110, 1560), (82, 1650), (90, 1765)]
POINT_LN = [(510, 785), (570, 845), (626, 880)]
WAYNE_LN = [(80, 1050), (140, 1075), (152, 1150), (158, 1222), (214, 1240), (270, 1243), (300, 1238)]
SOUTH_ST = [(30, 1762), (90, 1765), (300, 1764), (620, 1766), (930, 1760), (1500, 1766)]      # West St, moved in to fit
VALENTINE = [(1450, 585), (1418, 660), (1365, 715), (1310, 800), (1280, 920), (1252, 1045), (1225, 1130), (1130, 1235),
             (1080, 1310), (1040, 1385), (1020, 1490), (990, 1570), (950, 1640), (930, 1760)]
LAKEWAY = [(905, 1236), (1000, 1236), (1120, 1252), (1240, 1285), (1370, 1322), (1540, 1366)]
HEBERT = [(1252, 1045), (1360, 1080), (1540, 1130)]
PARK_RD = [(1000, 1236), (996, 1150), (998, 1070), (1012, 985), (1045, 910), (1095, 838), (1140, 780), (1200, 712), (1290, 625), (1392, 505)]
THOMAS = [(1192, 268), (1150, 296), (1128, 332), (1112, 380), (1092, 445), (1050, 500), (1012, 502), (992, 455), (1010, 420), (1060, 402), (1112, 380)]
THOMAS_E = [(1092, 445), (1120, 495), (1150, 512)]
CHURCHILL_LN = [(686, 210), (712, 262), (738, 320), (780, 360), (792, 400)]
ROADS = [("road", 2.8, PECKS), ("road", 2.8, VALENTINE), ("road", 2.8, SOUTH_ST), ("road", 2.6, CHURCHILL), ("road", 2.4, DAN_CASEY),
         ("road", 2.4, LAKEWAY), ("road", 2.4, HEBERT), ("road", 2.2, PARK_RD), ("road", 2.2, WEST_RD), ("road", 2.0, POINT_LN),
         ("road", 2.0, WAYNE_LN), ("road", 2.0, THOMAS), ("road", 2.0, THOMAS_E), ("road", 2.0, CHURCHILL_LN)]
NO_HOUSES = (SOUTH_ST, DAN_CASEY, LAKEWAY, PARK_RD)

# The old road from before the 1865 dam, now a shallow bar across the narrows with a boat channel cut
# through it. Its line is INFERRED (Booker knows it's a guess), and so are the tracks down to it.
OLD_ROAD = [(748, 642), (800, 648), (868, 660), (960, 662), (1052, 668), (1096, 676)]
OLD_WEST = [(585, 706), (640, 672), (700, 650), (738, 641)]
OLD_EAST = [(1200, 712), (1160, 700), (1122, 684), (1100, 677)]
CHANNEL = 905                            # the gap boats use, at the 5-10 ft water

NORTH_POND = [(905, -60), (1108, -60), (1112, 72), (1010, 48), (925, 30)]     # over Dan Casey Dr
MARSHES = [[(392, 600), (520, 530), (560, 545), (520, 620), (440, 660), (395, 640)], [(1098, 645), (1160, 640), (1180, 690), (1130, 755), (1100, 750)],
           [(150, 750), (290, 765), (285, 800), (265, 870), (215, 850)], [(338, 60), (400, 60), (395, 180), (345, 150)]]
STREAMS = [[(338, 100), (392, 170), (402, 250), (410, 335), (440, 355), (520, 425), (590, 480), (655, 535), (690, 590), (716, 632)],   # Daniels Brook
           [(490, 370), (590, 412), (680, 382), (745, 318), (795, 325)],                    # Churchill Brook
           [(150, 755), (235, 832), (262, 900), (280, 965), (330, 1000), (365, 1010)]]      # Parker Brook
DAM = (1316, 566)
OUTLET = [(1316, 566), (1345, 562), (1385, 562), (1425, 568), (1470, 640), (1500, 690)]
WAYNE_AT = (318, 1222)                   # his lakehouse, on the little west shore point. INFERRED

# The east shore below the ramp: the contours run together there, so its shoreline is traced.
STEEP = [(850, 1167), (810, 1223), (763, 1260), (747, 1300), (728, 1360), (710, 1420), (703, 1460)]

SEED = (600, 1000)
LEGEND = (925, 528)                      # the 25 ft hole beside Thomas Island


def T(p):
    return ((p[0] - X0) / S, (p[1] - Y0) / S)


def tile(p):
    x, y = T(p)
    return (int(x), int(y))


def tiles(pts):
    return [T(p) for p in pts]


def dist_seg(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    L = dx * dx + dy * dy
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)


def curve(pts, step=0.5):
    """The same Catmull-Rom the game draws lines with (LakeMap.curve)."""
    out = []
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        n = max(1, int(math.dist(p1, p2) / step))
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * p1[c] + (p2[c] - p0[c]) * t + (2 * p0[c] - 5 * p1[c] + 4 * p2[c] - p3[c]) * t * t
                                    + (3 * p1[c] - p0[c] - 3 * p2[c] + p3[c]) * t ** 3) for c in (0, 1)))
    return out + [pts[-1]]


def line_tiles(pts, half):
    out = set()
    c = curve(pts)
    r = int(half + 1.5)
    for px, py in c:
        for y in range(int(py) - r, int(py) + r + 1):
            for x in range(int(px) - r, int(px) + r + 1):
                if 0 <= x < W and 0 <= y < H and math.hypot(x + 0.5 - px, y + 0.5 - py) <= half:
                    out.add((x, y))
    return out


def point_in(poly, p):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        (xi, yi), (xj, yj) = poly[i], poly[j]
        if (yi > p[1]) != (yj > p[1]) and p[0] < (xj - xi) * (p[1] - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))


def flood(ok, seed):
    q, seen = deque([seed]), {seed}
    while q:
        x, y = q.popleft()
        for dx, dy in N4:
            n = (x + dx, y + dy)
            if n not in seen and n in ok:
                seen.add(n)
                q.append(n)
    return seen


def _parts(left):
    left = set(left)
    while left:
        part = flood(left, min(left))
        left -= part
        yield part


def read_sheet():
    """Shallow edge in feet of the contour band on each lake tile."""
    img = Image.open(SHEET).convert("RGB")
    px = img.load()
    near = {}

    def kind(c):
        if c not in near:
            best = min(BANDS, key=lambda b: sum((c[i] - b[i]) ** 2 for i in range(3)))
            if sum((c[i] - best[i]) ** 2 for i in range(3)) < 260:
                near[c] = BANDS[best]
            elif c[2] - c[0] > 85 and sum((c[i] - (0, 77, 168)[i]) ** 2 for i in range(3)) > 500:
                near[c] = "line"         # a contour: water, and packed solid where the bottom drops off
            else:
                near[c] = None
        return near[c]
    band = {}
    n = int(S)
    for ty in range(H):
        for tx in range(W):
            c = Counter()
            for yy in range(n):
                for xx in range(n):
                    x, y = X0 + tx * n + xx + OFF[0], Y0 + ty * n + yy + OFF[1]
                    if 0 <= x < img.size[0] and 0 <= y < img.size[1]:
                        c[kind(px[x, y])] += 1
            c.pop(None, 0)
            wet = sum(c.values())
            c.pop("line", 0)
            if wet >= n * n * 0.5 and c:
                band[(tx, ty)] = c.most_common(1)[0][0]
    return band


def main():
    band = read_sheet()
    # labels and contour lines leave holes in the bands: close them from their neighbors
    for _ in range(4):
        add = {}
        for y in range(H):
            for x in range(W):
                if (x, y) not in band:
                    near = [band[(x + dx, y + dy)] for dx in (-1, 0, 1) for dy in (-1, 0, 1) if (x + dx, y + dy) in band]
                    if len(near) >= 5:
                        add[(x, y)] = Counter(near).most_common(1)[0][0]
        band.update(add)
    for (xa, ya), (xb, yb) in zip(tiles(STEEP), tiles(STEEP)[1:]):
        for y in range(int(ya), int(yb) + 1):
            edge = xa + (xb - xa) * max(0.0, min(1.0, (y + 0.5 - ya) / (yb - ya)))
            for x in range(int(edge) - 14, int(edge) + 9):
                if x > edge:
                    band.pop((x, y), None)
                elif (x, y) not in band:
                    band[(x, y)] = 30
    lake = flood(set(band), tile(SEED))
    # anything still dry inside the lake is a printed label (Onota has no islands): fill it
    dry = {(x, y) for y in range(H) for x in range(W)} - lake
    for part in _parts(dry):
        if len(part) < 200:
            ring = Counter(band[(x + dx, y + dy)] for x, y in part for dx, dy in N4 if (x + dx, y + dy) in lake)
            for t in part:
                band[t] = ring.most_common(1)[0][0]
                lake.add(t)

    grid = [["T"] * W for _ in range(H)]
    for y in range(H):                   # clearings in the woods
        for x in range(W):
            if math.sin(x * 0.21 + 0.4) + math.sin(y * 0.17 + 2.0) + math.sin((x + y) * 0.09) > 1.7:
                grid[y][x] = "."
    npoly = tiles(NORTH_POND)
    far = {(x, y) for y in range(H) for x in range(W) if point_in(npoly, (x + 0.5, y + 0.5))} - lake
    for x, y in far:
        edge = any((x + dx, y + dy) not in far and 0 <= x + dx < W and 0 <= y + dy < H for dx, dy in N4)
        grid[y][x] = "l" if edge and rng.random() < 0.4 else "1" if edge else "h"
    for m in MARSHES:
        poly = tiles(m)
        for y in range(H):
            for x in range(W):
                if point_in(poly, (x + 0.5, y + 0.5)) and (x, y) not in lake:
                    grid[y][x] = "M" if rng.random() > 0.08 else "C"
    streams = set()
    for s in STREAMS:
        streams |= line_tiles(tiles(s), 0.75) - lake

    # the dam at the end of the northeast cove, its pool and the brook below it
    dx0, dy0 = tile(DAM)
    tip = max(x for x, y in lake if abs(y - dy0) <= 1 and abs(x - dx0) < 12)
    outlet = line_tiles(tiles(OUTLET), 0.8)
    pool = {(x, y) for y in range(dy0 - 4, dy0 + 5) for x in range(tip + 3, tip + 14)
            if ((x - tip - 8) / 5.5) ** 2 + ((y - dy0) / 2.6) ** 2 < 1}
    streams |= {t for t in outlet | pool if t[0] > tip + 1} - lake
    for x, y in streams:
        if 0 <= x < W and 0 <= y < H:
            grid[y][x] = "1"
    for y in range(dy0 - 1, dy0 + 2):    # (the cove meets the dam)
        for x in range(tip - 6, tip + 1):
            if (x, y) not in lake:
                lake.add((x, y))
                band[(x, y)] = 0
    water = set(lake)

    # distance to shore
    dist = {}
    q = deque()
    for (x, y) in water:
        if any((x + dx, y + dy) not in water for dx, dy in N4):
            dist[(x, y)] = 1
            q.append((x, y))
    while q:
        x, y = q.popleft()
        for dx, dy in N4:
            n = (x + dx, y + dy)
            if n in water and n not in dist:
                dist[n] = dist[(x, y)] + 1
                q.append(n)

    # Depth, then plants: milfoil chokes everything under 10 ft up north ("very dense"), and
    # rings the big basin where it's shallow enough for light.
    narrows = T((0, 668))[1]
    for (x, y) in water:
        ft, d = band[(x, y)], dist[(x, y)]
        c = "1" if ft == 0 and d <= 2 or d <= 1 else "h" if ft == 0 or d == 2 else "2" if ft <= 5 or d == 3 and ft < 30 else \
            "3" if ft <= 15 else "4" if ft <= 25 else "5" if ft <= 35 else "6" if ft <= 50 else "7"
        r = rng.random()
        clump = math.sin(x * 0.45 + 2.0 * math.sin(y * 0.13)) + math.sin(y * 0.37 + x * 0.11)
        north = y < narrows
        thick = 0.62 if north else 0.3
        if c == "1":
            if north and clump > 0.9 and r < 0.35:
                c = "l"
            elif r < thick:
                c = "v"
            elif d == 1 and r > 0.965:
                c = "q"
        elif c == "h":
            if clump > (-0.6 if north else 0.5) and r < 0.85:
                c = "g"
            elif r > 0.99:
                c = "x"
        elif c == "2":
            if clump > (0.1 if north else 0.9) and r < 0.75:
                c = "w"
            elif r > 0.985:
                c = "r" if r > 0.993 else "o"
        elif c == "3" and r < 0.012:
            c = "k"                      # riprap and boulders down the steep sides
        grid[y][x] = c

    # the old road across the narrows: firm, ankle to waist deep, stones along its edges
    ox = T((CHANNEL, 0))[0]
    bar = line_tiles(tiles(OLD_ROAD), 1.3) & water
    for x, y in line_tiles(tiles(OLD_ROAD), 2.6) & water:
        grid[y][x] = "h"
    for x, y in bar:
        grid[y][x] = "1"
    for x, y in line_tiles(tiles(OLD_ROAD), 3.2) & water:
        if abs(x + 0.5 - ox) < 2.6:
            grid[y][x] = "2"
    # sandy strips along the open shores
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if grid[y][x] in "T." and any((x + dx, y + dy) in lake for dx, dy in N4) and \
                    math.sin(x * 0.4) + math.sin(y * 0.23) > 1.0:
                grid[y][x] = "s"

    # ---------------------------------------------------------------- roads
    roads = [(k, w, tiles(p)) for k, w, p in ROADS]
    tracks = [("dirt", 1.6, tiles(OLD_WEST)), ("dirt", 1.6, tiles(OLD_EAST))]
    over = 0
    for i, (kind, width, pts) in enumerate(roads + tracks):
        for x, y in line_tiles(pts, width / 2):
            if (x, y) in streams:
                grid[y][x] = "U"         # (a culvert)
            elif (x, y) not in lake:
                grid[y][x] = "="
            elif i < len(roads):
                over += 1                # (should stay 0: a road in the lake)
                print("   road", i, "over the lake at", (x, y))

    # the dam: a concrete wall you can walk along, the gate house on it (Landmarks)
    for y in range(dy0 - 3, dy0 + 4):
        for x in (tip + 1, tip + 2):
            grid[y][x] = "Z"
            streams.discard((x, y))

    # ---------------------------------------------------------------- Burbank Park: ramp, lot, pier
    # MassWildlife: a double concrete ramp, a 75 ft pier and a lot for 75 cars off Lakeway Drive.
    ry = tile((0, 1140))[1]
    shore = max(x for x in range(tile((1000, 0))[0]) if (x, ry) in lake)
    prd = tiles(PARK_RD)
    road_x = min(p[0] for p in curve(prd) if abs(p[1] - ry) < 1.5)
    x0, x1 = shore + 5, int(road_x) - 3
    lot = (x0, ry - 4, x1, ry + 4)
    for y in range(ry - 7, ry + 14):     # a mown park, a few trees left standing
        for x in range(shore + 1, int(road_x) + 1):
            if (x, y) not in lake and grid[y][x] in "T.s":
                grid[y][x] = "T" if (x * 7 + y * 13) % 23 == 0 and not lot[1] - 2 <= y <= lot[3] + 2 else "."
    for y in range(lot[1], lot[3] + 1):
        for x in range(lot[0], lot[2] + 1):
            grid[y][x] = "="
    for y in range(ry - 1, ry + 2):
        for x in range(lot[2], int(road_x)):
            grid[y][x] = "="
        for x in range(shore + 1, lot[0]):
            grid[y][x] = "R"
            lake.discard((x, y))
        for x in range(shore - 4, shore + 1):
            grid[y][x] = "1" if x > shore - 3 else "h"
            lake.add((x, y))
    for x in range(shore - 2, shore + 3):
        grid[ry + 3][x] = "D"            # (one tile up the bank, so it meets the ground)
    grid[ry + 2][shore + 1] = "."
    boat = (shore - 1, ry + 4)
    grid[boat[1]][boat[0]] = "B"
    # the fishing pier, straight out over the drop-off with a crossbar on the end
    py = ry - 6
    pshore = max(x for x in range(shore + 6) if (x, py) in lake)
    for x in range(pshore - 8, pshore + 3):
        grid[py][x] = "D"
    for y in range(py - 2, py + 3):
        grid[y][pshore - 8] = "D"

    # Wayne's shop on Lakeway Drive, below the lot (fictional). The door is on its south side.
    sx, sy = shore + 11, ry + 7
    for y in range(sy, sy + 3):
        for x in range(sx, sx + 5):
            grid[y][x] = "W" if y == sy + 2 else "H"
    door = (sx + 2, sy + 2)
    grid[door[1]][door[0]] = "O"
    lane_y = T((0, 1236))[1]
    shop_path = [(door[0] + .5, door[1] + 1.0), (door[0] + .5, lane_y - 1.4)]
    for y in range(sy + 3, int(lane_y) - 1):
        for x in range(sx - 1, sx + 6):
            if grid[y][x] == "T":
                grid[y][x] = "."
    start = (sx + 8, int(lane_y) - 2)
    grid[start[1]][start[0]] = "@"
    # a place to pitch a tent: the woods on the park's south shore. INFERRED
    camp = tile((748, 1400))
    while (camp[0] - 1, camp[1]) in lake or (camp[0] - 2, camp[1]) in lake:
        camp = (camp[0] + 1, camp[1])
    for y in range(camp[1] - 1, camp[1] + 2):
        for x in range(camp[0] - 1, camp[0] + 3):
            if (x, y) not in lake:
                grid[y][x] = "."
    grid[camp[1]][camp[0]] = "K"

    # ---------------------------------------------------------------- houses, yards and docks
    props, taken, docks = [], set(), 0
    keep_out = [(lot[0] - 6, ry - 12, road_x + 6, lane_y + 4)]

    def house(hx, hy, face, dock, yard=2):
        nonlocal docks
        cells = [(int(hx) + dx, int(hy) + dy) for dx in (0, 1) for dy in (0, 1)]
        if not all(1 < cx < W - 2 and 1 < cy < H - 2 and grid[cy][cx] in ".Ts" and (cx, cy) not in taken for cx, cy in cells):
            return False
        if any(a < hx < c and b < hy < d for a, b, c, d in keep_out):
            return False
        if any((c[0] + dx, c[1] + dy) in lake for c in cells for dx, dy in N4):
            return False
        for cx, cy in cells:
            for dx in range(-yard, yard + 1):
                for dy in range(-yard, yard + 1):
                    taken.add((cx + dx, cy + dy))
                    if 0 < cx + dx < W and 0 < cy + dy < H and grid[cy + dy][cx + dx] == "T" and rng.random() < 0.8:
                        grid[cy + dy][cx + dx] = "."
        for cx, cy in cells:
            grid[cy][cx] = "X"
        props.append(("house", int(hx) + 1.0, int(hy) + 1.0, -face))
        if not dock:
            return True
        for dx, dy in N4:                # straight down to the lake, if it's close
            for k in range(2, 8):
                t = (int(hx) + dx * k, int(hy) + dy * k)
                if t in lake:
                    run = [(t[0] + dx * j, t[1] + dy * j) for j in range(rng.choice((2, 3)))]
                    beside = {(a + dy * s, b + dx * s) for a, b in run for s in (-2, -1, 1, 2)}
                    if all(r in lake and grid[r[1]][r[0]] in "1hvgl2w" for r in run) and not any(0 <= a < W and 0 <= b < H and grid[b][a] == "D" for a, b in beside):
                        back = (t[0] - dx, t[1] - dy)
                        for a, b in ([back] if grid[back[1]][back[0]] in ".Ts" else []) + run:
                            grid[b][a] = "D"
                        docks += 1
                    return True
                if not (0 < t[0] < W and 0 < t[1] < H) or grid[t[1]][t[0]] not in ".Ts X":
                    break
        return True
    wx, wy = T(WAYNE_AT)
    wayne = next((x, y) for r in range(0, 6) for y in range(int(wy) - r, int(wy) + r + 1) for x in range(int(wx) - r, int(wx) + r + 1)
                 if house(x, y, math.pi, True))
    for i, (kind, width, src) in enumerate(ROADS):
        if any(src is n for n in NO_HOUSES):
            continue
        gap = 16.0 if width > 2.5 else 8.5
        run, nxt = 0.0, 3.0
        c = curve(tiles(src), 0.5)
        for a, b in zip(c, c[1:]):
            run += math.dist(a, b)
            if run < nxt:
                continue
            nxt = run + gap + rng.random() * 3.0
            ang = math.atan2(b[1] - a[1], b[0] - a[0])
            for side in (1, -1):
                hx = a[0] - math.sin(ang) * side * (width / 2 + 2.4) - 0.5
                hy = a[1] + math.cos(ang) * side * (width / 2 + 2.4) - 0.5
                house(hx, hy, ang + (math.pi / 2 if side > 0 else -math.pi / 2), rng.random() < 0.7)
    for y in range(H):
        for x in range(W):
            if (x in (0, W - 1) or y in (0, H - 1)) and grid[y][x] in ".s":
                grid[y][x] = "T"

    # ---------------------------------------------------------------- spots
    mid = (lot[1] + lot[3] + 1) / 2.0
    dc = [p for p in curve(tiles(DAN_CASEY)) if T((1000, 0))[0] < p[0] < T((1080, 0))[0]]
    dcp = dc[len(dc) // 2]
    spots = [
        ("ramp", shore + 3.0, ry + 0.5, math.pi, 7.0, 3.0),
        ("lot", (lot[0] + lot[2] + 1) / 2.0, mid, lot[2] - lot[0] + 1, lot[3] - lot[1] + 1),
        ("mw_sign", lot[2] + 1.8, lot[1] - 0.6, 0),
        ("kiosk", lot[0] + 0.4, lot[1] - 1.0, 0),
        ("bus_stop", start[0] + 0.5, start[1] + 0.5, 0),
        ("spillway", tip + 2.0, dy0 + 0.5, math.pi / 2),
        ("angler_boats", shore - 9.5, ry + 9.5, 3),
        ("angler_local", shore + 1.6, ry + 6.0, math.pi),
        ("angler_shore", dcp[0], dcp[1] + 1.9, 0.0)]
    holes = []
    cands = [t for t in sorted(lake) if grid[t[1]][t[0]] in "hg2wrok345" and dist.get(t, 0) >= 3]
    rng.shuffle(cands)
    for t in cands:
        if all(math.dist(t, h) > 22 for h in holes):
            holes.append(t)
        if len(holes) >= 22:
            break
    spots += [("fishing_hole", h[0] + .5, h[1] + .5) for h in holes]
    legend = tile(LEGEND)

    # report: what a boat can reach from the ramp
    wetc = {(x, y) for y in range(H) for x in range(W) if grid[y][x] in "1h234567vglwqoxrkUFJB"}
    seen = flood(wetc, boat)
    for name, p in (("pike hole", LEGEND), ("north end", (1000, 180)), ("dam cove", (1250, 540)), ("sw cove", (520, 1640)),
                    ("west cove", (220, 1470)), ("bay by the park", (900, 1070)), ("nw bay", (640, 740))):
        t = min(wetc, key=lambda c: math.dist(c, T(p)))
        print(f"  {name}: {'ok' if t in seen else 'NOT REACHED'}")
    cells = Counter(c for r in grid for c in r)
    print(f"  {W}x{H}, lake tiles {len(lake)}, road tiles in the lake {over}, houses {len(props)}, docks {docks}, lot {lot}, shore {shore}, road_x {road_x:.1f}")
    print("  deep tiles:", {c: cells[c] for c in "34567"}, "dam x", tip + 1, "y", dy0, "wayne", wayne, "legend", grid[legend[1]][legend[0]])

    fmt = lambda pts: " ".join(f"{x:.2f},{y:.2f}" for x, y in pts)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(f"""# Onota Lake, Pittsfield, MA. Generated by tools/gen_onota.py from the MassWildlife
# depth map (docs/reference/onota/onota_depth_map.png); edit the script, not this file.
# {W} x {H} tiles; one tile is about 12 m of real ground (compressed about 1:5).
# Land:   . yards and park   T woods   C/M marsh   s sand   = road or lot   p path   R ramp   D dock   X house
#         H/W/O Wayne's shop (O door)   @ player start (bus stop)   K campsite   Z the dam
# Water:  1 to 1 m   h to 1.8 m   2 2.8 m   3 5 m   4 20-30 ft   5 30-40 ft   6 40-55 ft   7 55-72 ft
#         v g w milfoil   l pads   r k rock   o x q wood   U culvert
# Wayne's lakehouse: the house at {wayne[0] + 1},{wayne[1] + 1}.  The old road runs into the water at
# {T(OLD_WEST[-1])[0]:.0f},{T(OLD_WEST[-1])[1]:.0f} and {T(OLD_EAST[-1])[0]:.0f},{T(OLD_EAST[-1])[1]:.0f}.
# Legendary fish home (northern pike, the 25 ft hole by Thomas Island): tile {legend[0]},{legend[1]}
""")
        for kind, width, pts in roads + tracks:
            f.write(f"# line {kind} {width} {fmt(pts)}\n")
        f.write(f"# line lot {lot[3] - lot[1] + 1} {lot[0]:.2f},{mid:.2f} {lot[2] + 1:.2f},{mid:.2f}\n")
        f.write(f"# line lot 3.0 {lot[2] + 0.5:.2f},{mid:.2f} {road_x:.2f},{mid:.2f}\n")
        f.write(f"# line lot 3.0 {shore + 2.5:.2f},{mid:.2f} {lot[0] + 0.5:.2f},{mid:.2f}\n")
        f.write(f"# line trail 0.9 {fmt(shop_path)}\n")
        for kind, hx, hy, ang in props:
            f.write(f"# prop {kind} {hx:.2f},{hy:.2f} {ang:.2f}\n")
        for sp in spots:
            f.write(f"# spot {sp[0]} {sp[1]:.2f},{sp[2]:.2f} " + " ".join(f"{v:g}" for v in sp[3:]) + "\n")
        for row in grid:
            f.write("".join(row) + "\n")
    print(f"wrote {OUT}: start {start}, boat {boat}, shop door {door}, camp {camp}, legend {legend}")
    return grid


if __name__ == "__main__":
    main()
