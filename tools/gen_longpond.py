"""Builds data/maps/long_pond.txt (map three, Long Pond, Lakeville and Freetown, MA).

The shoreline, islands, depths and marked rocks are read from the colors of the MassWildlife depth
map (docs/reference/longpond/longpond_depth_map.png, Jan 2019, 3 ft contours). The marsh river, the
canal and the ramp lot follow Booker's Google Maps shots. Roads are traced by hand below.

All hand-traced points are in "sheet" pixels: the depth map scaled to 1468 px wide (398 px a mile).
One tile is about 17 m of real ground, so the lake is compressed about 1:7 into 2.5 m game tiles
(the 'Gwam is 1:3.5; this lake is far bigger). Shapes are kept. The ramp lot, the shop, the islands'
rocks and the houses are at game size, so there are far fewer houses than in real life.

Things that are guesses (not seen in a photo or map) are marked INFERRED.

Run from the repo root (needs Pillow):  python tools/gen_longpond.py
"""
import math
import os
import random
from collections import Counter, deque

from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..")
SHEET = os.path.join(ROOT, "docs", "reference", "longpond", "longpond_depth_map.png")
OUT = os.path.join(ROOT, "data", "maps", "long_pond.txt")

X0, Y0, X1, Y1 = 256, 196, 1004, 1880
S = 4.2                                  # sheet pixels per tile
W = int((X1 - X0) / S)
H = int((Y1 - Y0) / S)
MAP_TOP, MAP_BOTTOM = 274, 1856          # the sheet's map frame: outside it is drawn by hand
rng = random.Random(1780)                # its acres

BANDS = {(174, 252, 246): 0, (126, 242, 255): 1, (56, 225, 255): 2, (33, 203, 255): 3, (0, 183, 250): 4}

# ------------------------------------------------------------------ hand-traced lines (sheet px)
RT18 = [(722, 1900), (740, 1800), (775, 1746), (860, 1728), (930, 1716), (968, 1690), (978, 1640), (976, 1590),
        (968, 1540), (930, 1480), (888, 1400), (870, 1330), (856, 1270), (832, 1190), (808, 1100),
        (809, 1010), (820, 930), (828, 840), (850, 800), (930, 765), (1020, 735)]
BEDFORD = [(604, 180), (622, 210), (640, 226), (662, 237), (694, 235), (724, 228), (745, 232), (780, 270), (830, 345),
           (880, 435), (930, 540), (970, 625), (1020, 735)]
COUNTY = [(240, 1050), (300, 1130), (340, 1230), (362, 1320), (388, 1440), (384, 1530), (345, 1630), (310, 1730), (290, 1862)]
SOUTH_RD = [(290, 1862), (420, 1866), (560, 1864), (680, 1850), (735, 1812)]      # INFERRED: a back road joining the two sides
SHORE_AVE = [(408, 728), (372, 748), (330, 770), (296, 800)]
WEST_ST = [(240, 660), (300, 640), (360, 600), (392, 540), (430, 470), (470, 420)]
WEST_ST2 = [(360, 600), (376, 660), (396, 700), (408, 728)]
PINES = [(388, 1480), (430, 1474), (480, 1486), (500, 1520), (450, 1540), (384, 1530)]
HEMLOCK = [(632, 1590), (640, 1640), (668, 1700), (700, 1756), (745, 1790)]
def _canal(p):                           # parkhurst_canal.png px -> sheet px
    return (672 + (p[0] - 620) / 10.0, 345 + (p[1] - 700) / 10.0)
PARKHURST = [_canal(p) for p in [(2290, 380), (1900, 540), (1750, 610), (1600, 665), (1480, 800), (1250, 850), (1000, 750), (920, 690)]]
CANAL = [_canal(p) for p in [(560, 800), (680, 560), (850, 430), (1120, 470), (1400, 270), (1720, 160), (1770, 320), (1760, 610),
         (1760, 800), (1700, 1000), (1640, 1110), (1350, 1070), (1060, 1060), (960, 1080)]]
# Assawompset Pond, over Bedford St (closed to boats: it's drinking water)
ASSAWOMPSET = [(606, 180), (1010, 180), (1010, 474), (985, 458), (930, 420), (884, 380), (838, 318), (792, 258), (750, 219),
               (700, 222), (662, 222), (640, 212), (622, 196)]
# The overgrown track to the forgotten ramp by Hathaway Brook. INFERRED (Booker: a secret launch).

# Long Pond River (Snake River on some maps): from the lake's NW corner through the marsh to Bedford St.
def _shot(p):                            # river_marsh.png px -> sheet px
    return (548 + (p[0] - 750) / 8.2, 322 + (p[1] - 1040) / 8.2)
RIVER = [_shot(p) for p in [(750, 1100), (770, 1000), (880, 900), (850, 850), (950, 850), (985, 765), (1100, 755), (1130, 690),
         (1200, 650), (1170, 540), (1150, 450), (1230, 465), (1310, 380), (1290, 290), (1370, 265), (1420, 300), (1490, 300)]]
MARSH = [(548, 322), (560, 280), (575, 232), (604, 205), (640, 232), (640, 262), (660, 290), (672, 340), (620, 336)]
TAMARACK = _shot((1640, 440))            # Tamarack Park: the carry-in launch
HATHAWAY = [(240, 780), (262, 806), (284, 826), (296, 832)]

ROCKS = [   # sheet px, size (tiles), height over the water (m, negative is hidden), name
    ((330, 878), 1.5, 0.9, "west_bay"),        # Booker's big flat one with the bushes
    ((331, 862), 0.45, 0.7, "west_bay_n"),     # the pointy one north of it
    ((309, 853), 0.6, -0.25, "west_bay_w"),
    ((496, 738), 0.6, -0.2, "nelson_w"), ((511, 744), 0.5, 0.25, "nelson_tip"),
    ((660, 1070), 0.9, 0.12, "sunken_island"), ((662, 1080), 0.7, -0.15, "sunken_island_s"),
    ((674, 1118), 0.6, 0.3, "lewis_n"), ((688, 1138), 0.5, -0.2, "lewis_ne"),
    ((640, 1232), 0.5, 0.35, "lewis_s"),
    ((776, 1300), 0.5, -0.2, "goat_n"), ((754, 1358), 0.6, 0.4, "goat_spit"), ((770, 1350), 0.55, 0.5, "goat_e"),
    ((814, 1370), 0.6, -0.15, "east_shore"),
    ((631, 1398), 1.1, -0.2, "acre_n"), ((640, 1452), 1.4, -0.12, "acre_rock"),   # just under the surface
    ((560, 1580), 0.6, -0.2, "hemlock_w"), ((540, 1610), 0.5, -0.25, "sw_entrance"),
    ((489, 1790), 0.6, 0.2, "sw_cove")]
CLAMS = [(630, 768), (560, 790), (636, 1206), (690, 352), (724, 520), (878, 1622)]   # sandy shallows: the clam beds

SEED = (560, 950)
LEGEND = _shot((1150, 480))              # One Eyed Milton, up the river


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


def read_sheet():
    """Depth band per lake tile (0: under 3 ft ... 4: over 12 ft), and the wetland/big-pond tiles."""
    img = Image.open(SHEET).convert("RGB")
    k = img.size[0] / 1468.0
    px = img.load()
    near = {}

    def kind(c):
        if c not in near:
            best = min(BANDS, key=lambda b: sum((c[i] - b[i]) ** 2 for i in range(3)))
            d = sum((c[i] - best[i]) ** 2 for i in range(3))
            if d < 900:
                near[c] = BANDS[best]
            elif abs(c[0] - 255) < 14 and abs(c[1] - 255) < 14 and 150 < c[2] < 215:
                near[c] = "isl"
            elif abs(c[0] - 190) < 10 and abs(c[1] - 232) < 8 and c[2] > 245:
                near[c] = "pond"
            elif c[0] < 110 and c[2] > 130 and c[2] - c[0] > 80:
                near[c] = "blue"
            else:
                near[c] = ""
        return near[c]
    band, isl, pond, blue = {}, set(), set(), {}
    for ty in range(H):
        for tx in range(W):
            sx, sy = X0 + tx * S, Y0 + ty * S
            if sy < MAP_TOP or sy + S > MAP_BOTTOM:
                continue
            c = Counter()
            for yy in range(int(sy * k), int((sy + S) * k)):
                for xx in range(int(sx * k), int((sx + S) * k)):
                    c[kind(px[xx, yy])] += 1
            n = sum(c.values())
            wet = {b: v for b, v in c.items() if isinstance(b, int)}
            if c["isl"] > n * 0.2:
                isl.add((tx, ty))
            elif sum(wet.values()) + c["blue"] > n * 0.45 and wet:
                band[(tx, ty)] = max(wet, key=wet.get)
            elif c["pond"] > n * 0.5:
                pond.add((tx, ty))
            blue[(tx, ty)] = c["blue"] / n
    return band, isl, pond, blue


def main():
    band, isl, pond, blue = read_sheet()
    # labels, contour lines and rock marks leave holes in the bands: close them from their neighbors
    for _ in range(4):
        add = {}
        for y in range(H):
            for x in range(W):
                if (x, y) not in band and (x, y) not in isl:
                    near = [band[(x + dx, y + dy)] for dx in (-1, 0, 1) for dy in (-1, 0, 1) if (x + dx, y + dy) in band]
                    if len(near) >= 5:
                        add[(x, y)] = Counter(near).most_common(1)[0][0]
        band.update(add)
    lake = flood(set(band), tile(SEED))
    # anything still dry inside the lake that isn't an island is a printed label: fill it
    dry = {(x, y) for y in range(H) for x in range(W)} - lake
    seen = set()
    for t0 in sorted(dry):
        if t0 in seen:
            continue
        part = flood(dry, t0)
        seen |= part
        if len(part) < 120 and not part & isl:
            ring = Counter(band[(x + dx, y + dy)] for x, y in part for dx, dy in N4 if (x + dx, y + dy) in lake)
            for t in part:
                band[t] = ring.most_common(1)[0][0]
                lake.add(t)
    for px_, size, _, _ in ROCKS:        # (a rock's red mark isn't land)
        cx, cy = tile(px_)
        for y in range(cy - 2, cy + 3):
            for x in range(cx - 2, cx + 3):
                if (x, y) not in lake and (x, y) not in isl and sum((x + dx, y + dy) in lake for dx in (-1, 0, 1) for dy in (-1, 0, 1)) >= 4:
                    lake.add((x, y))
                    band[(x, y)] = 1

    grid = [["T"] * W for _ in range(H)]
    for y in range(H):                   # clearings in the woods
        for x in range(W):
            if math.sin(x * 0.21 + 1.3) + math.sin(y * 0.17) + math.sin((x + y) * 0.09) > 1.75:
                grid[y][x] = "."

    apoly = tiles(ASSAWOMPSET)
    far = {(x, y) for y in range(H) for x in range(W) if point_in(apoly, (x + 0.5, y + 0.5))}
    for x, y in far:
        grid[y][x] = "2"
    for x, y in far:
        if any((x + dx, y + dy) not in far and 0 <= x + dx < W and 0 <= y + dy < H for dx, dy in N4):
            grid[y][x] = "1"

    # the marsh on the north shore, and Hathaway Brook's swamp on the west bay
    mpoly = tiles(MARSH)
    marsh = {(x, y) for y in range(H) for x in range(W) if point_in(mpoly, (x + 0.5, y + 0.5)) and (x, y) not in lake}
    swamp = [(244, 800), (290, 836), (302, 880), (300, 905), (262, 915), (240, 900)]
    spoly = tiles(swamp)
    marsh |= {(x, y) for y in range(H) for x in range(W) if point_in(spoly, (x + 0.5, y + 0.5)) and (x, y) not in lake}
    for x, y in marsh:
        grid[y][x] = "M" if rng.random() > 0.06 else "C"
    river = line_tiles(tiles(RIVER), 1.25)
    canal = line_tiles(tiles(CANAL), 1.6) - lake
    pools = set()
    for cx, cy, r in [(*T(_shot((1240, 760))), 1.8), (*T(_shot((1200, 930))), 1.9), (*T(_shot((1080, 520))), 1.8), (*T(LEGEND), 1.9)]:
        pools |= {(x, y) for y in range(int(cy - 3), int(cy + 4)) for x in range(int(cx - 3), int(cx + 4)) if math.hypot(x + .5 - cx, y + .5 - cy) < r}
    for x, y in (river | pools | canal) - lake:
        if 0 <= x < W and 0 <= y < H:
            band[(x, y)] = 0
            grid[y][x] = "1"
    water = lake | river | pools | canal
    brook = line_tiles(tiles(HATHAWAY), 0.7) - lake
    for x, y in brook:
        grid[y][x] = "1"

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
    west_bay, sw_arm = T((335, 850)), T((500, 1760))
    for (x, y) in water:
        b, d = band[(x, y)], dist[(x, y)]
        c = "1" if b == 0 or d <= 1 else "1" if b == 1 and d <= 3 else "h" if b <= 2 else "2" if b == 3 else "3"
        r = rng.random()
        marshy = min((math.hypot(x - m[0], y - m[1]) for m in (T((600, 335)), T((560, 300)), west_bay, sw_arm, T((520, 1800)))))
        # milfoil on the flats, pads by the marsh, the brook and up the SW arm
        clump = math.sin(x * 0.5 + 2.0 * math.sin(y * 0.13)) + math.sin(y * 0.37 + x * 0.11)
        if c == "1":
            if (x, y) in river | pools:
                c = "l" if r < 0.3 else "v" if r < 0.55 else "1"
            elif marshy < 13 and r < 0.4:
                c = "l"
            elif clump > 0.7 and r < 0.5:
                c = "v"
            elif d == 1 and r < 0.035:
                c = "q"
        elif c == "h":
            if clump > 0.55 and r < 0.6:
                c = "g"
            elif r < 0.012:
                c = "x"
        elif c == "2" and (r < 0.012 or clump > 1.75 and r < 0.35):
            c = "r" if r < 0.003 else "w"
        grid[y][x] = c
    for (x, y) in isl:
        grid[y][x] = "T" if rng.random() < 0.75 else "."

    # Nelson Island's sandbar: bare sand off its east tip, then a wadeable strip to the shore
    bar = line_tiles(tiles([(606, 778), (624, 772), (636, 766)]), 0.7)
    for x, y in line_tiles(tiles([(600, 779), (640, 766), (658, 756)]), 1.6):
        if (x, y) in lake:
            grid[y][x] = "1"
    for x, y in bar:
        grid[y][x] = "s"
        water.discard((x, y))
        lake.discard((x, y))
    # sandy strips along the open shores
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if grid[y][x] in "T." and any((x + dx, y + dy) in lake for dx, dy in N4) and \
                    math.sin(x * 0.4) + math.sin(y * 0.23) > 0.9:
                grid[y][x] = "s"

    # ---------------------------------------------------------------- roads
    # the lanes behind the shore cottages follow the shoreline
    def shore_lane(y0, y1, side, off):
        ext = []
        for ty in range(int(T((0, y0))[1]), int(T((0, y1))[1])):
            xs = [x for x in range(W) if (x, ty) in lake]
            ext.append((max(xs) if side > 0 else min(xs), ty))
        pts = []
        for i in range(0, len(ext), 9):
            win = [e[0] for e in ext[max(0, i - 7):i + 8]]
            edge = max(win) if side > 0 else min(win)
            pts.append((edge + side * off + 0.5, ext[i][1] + 0.5))
        return pts
    east_n = shore_lane(560, 960, 1, 8)
    east_s = shore_lane(1080, 1440, 1, 8)
    west = shore_lane(960, 1290, -1, 8)
    rt18 = tiles(RT18)

    def join(a, pts):                    # a straight side road from a lane's end to the nearest main road point
        b = min(curve(pts), key=lambda p: math.dist(a, p))
        return [a, ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), b]
    roads = [("road", 3.0, rt18), ("road", 3.0, tiles(BEDFORD)), ("road", 2.6, tiles(COUNTY)), ("road", 2.4, tiles(SOUTH_RD)),
             ("road", 2.0, tiles(SHORE_AVE)), ("road", 2.4, tiles(WEST_ST)), ("road", 2.0, tiles(WEST_ST2)),
             ("road", 2.0, tiles(PINES)), ("road", 2.0, tiles(HEMLOCK)), ("road", 2.0, tiles(PARKHURST)),
             ("road", 2.0, east_n), ("road", 2.0, east_s), ("road", 2.0, west),
             ("road", 2.0, join(east_n[-1], rt18)), ("road", 2.0, join(east_n[0], tiles(BEDFORD))),
             ("road", 2.0, join(east_s[0], rt18)), ("road", 2.0, join(east_s[-1], rt18)),
             ("road", 2.0, join(west[-1], tiles(COUNTY))), ("road", 2.0, join(west[0], tiles(COUNTY)))]
    track = ("dirt", 1.6, [(3.5, 212.0), (4.5, 203.0), (3.6, 191.0), (4.6, 180.0), (7.6, 173.0), (10.5, 170.4), (14.4, 170.0)])
    for kind, width, pts in roads + [track]:
        for x, y in line_tiles(pts, width / 2):
            if (x, y) in water and (x, y) not in river:
                grid[y][x] = "U"         # (the Parkhurst Dr bridge over the canal: boats pass under)
            else:
                grid[y][x] = "="

    # ---------------------------------------------------------------- the state ramp, off Route 18
    # From Booker's shots: the entrance and swing gates on Route 18, one long aisle running west with
    # trailer stalls down both sides, and the ramp at its west end with a small dock on its south side.
    ry = tile((0, 1592))[1]
    shore = max(x for x in range(W) if (x, ry) in lake)
    road_x = min(p[0] for p in curve(rt18) if abs(p[1] - ry) < 1.5)
    x0, x1 = shore + 5, int(road_x) - 4
    lot = (x0, ry - 4, x1, ry + 4)
    for y in range(ry - 8, ry + 8):      # clear the corner, trees round it
        for x in range(shore + 1, int(road_x) + 1):
            if (x, y) not in lake and grid[y][x] not in "=":
                grid[y][x] = "." if lot[1] - 1 <= y <= lot[3] + 1 else "T"
    for y in range(lot[1], lot[3] + 1):
        for x in range(lot[0], lot[2] + 1):
            grid[y][x] = "="
    for y in range(ry - 1, ry + 2):
        for x in range(lot[2], int(road_x)):
            grid[y][x] = "="
        for x in range(shore + 1, lot[0]):
            grid[y][x] = "R"
        for x in range(shore - 5, shore + 1):
            grid[y][x] = "1"
            lake.add((x, y))
            water.add((x, y))
    for x in range(shore - 2, shore + 1):
        grid[ry + 3][x] = "D"
    grid[ry + 2][shore + 1] = "."
    grid[ry + 3][shore + 1] = "D"   # (one up the bank, so it meets the ground)
    grid[ry + 3][shore + 2] = "D"
    boat = (shore - 4, ry - 3 if (shore - 4, ry - 3) in lake else ry)
    grid[boat[1]][boat[0]] = "B"

    # Ralph's shop, north of the lot on Route 18 (fictional). The door is on its south side.
    sy = lot[1] - 9
    sx = int(min(p[0] for p in curve(rt18) if abs(p[1] - sy) < 3)) - 9
    for y in range(sy - 2, sy + 7):
        for x in range(sx - 2, sx + 9):
            if (x, y) not in water and grid[y][x] != "=":
                grid[y][x] = "."
    for y in range(sy, sy + 3):
        for x in range(sx, sx + 5):
            grid[y][x] = "W" if y == sy + 2 else "H"
    door = (sx + 2, sy + 2)
    grid[door[1]][door[0]] = "O"
    shop_path = [(door[0] + .5, door[1] + 1.0), (door[0] + .5, door[1] + 2.6), (sx + 9.0, door[1] + 2.6)]
    start = (int(min(p[0] for p in curve(rt18) if abs(p[1] - (sy + 6)) < 1.5)) - 2, sy + 6)
    grid[start[1]][start[0]] = "@"

    # the forgotten ramp by Hathaway Brook
    oy = 170
    oshore = min(x for x in range(W) if (x, oy) in lake)
    for y in range(oy - 1, oy + 1):
        for x in range(oshore - 3, oshore):
            grid[y][x] = "R"
        for x in range(oshore, oshore + 4):
            grid[y][x] = "1"

    # Tamarack Park: a mown field off Bedford St, a path down to the marsh river
    tx, ty = T(TAMARACK)
    for y in range(int(ty) - 2, int(ty) + 4):
        for x in range(int(tx) - 1, int(tx) + 6):
            if grid[y][x] not in "=" and (x, y) not in water:
                grid[y][x] = "."
    land_at = min(river, key=lambda t: math.hypot(t[0] - tx, t[1] - ty))
    park_path = [(tx + 1.5, ty + 0.5), ((tx + land_at[0]) / 2, (ty + land_at[1]) / 2 + 0.3), (land_at[0] + 0.5, land_at[1] + 0.5)]
    for x, y in line_tiles(park_path, 0.8):
        if (x, y) not in water:
            grid[y][x] = "p"

    # a primitive campsite: Goat Island, once a Boy Scout camp
    goat = [t for t in isl if t[1] > T((0, 1290))[1]]
    gx, gy = sum(t[0] for t in goat) / len(goat), sum(t[1] for t in goat) / len(goat)
    camp = min(goat, key=lambda t: math.hypot(t[0] - gx, t[1] - gy))
    grid[camp[1]][camp[0]] = "K"

    # ---------------------------------------------------------------- houses, yards and docks
    props, taken, docks = [], set(), 0

    def house(hx, hy, face, dock):
        nonlocal docks
        cells = [(int(hx) + dx, int(hy) + dy) for dx in (0, 1) for dy in (0, 1)]
        if not all(1 < cx < W - 2 and 1 < cy < H - 2 and grid[cy][cx] in ".Ts" and (cx, cy) not in taken for cx, cy in cells):
            return
        if lot[0] - 8 < hx < road_x + 5 and sy - 4 < hy < lot[3] + 4:
            return
        if any((c[0] + dx, c[1] + dy) in water for c in cells for dx, dy in N4):
            return
        for cx, cy in cells:
            for dx in range(-2, 3):
                for dy in range(-2, 3):
                    taken.add((cx + dx, cy + dy))
                    if 0 < cx + dx < W and 0 < cy + dy < H and grid[cy + dy][cx + dx] == "T" and rng.random() < 0.8:
                        grid[cy + dy][cx + dx] = "."
        for cx, cy in cells:
            grid[cy][cx] = "X"
        props.append(("house", int(hx) + 1.0, int(hy) + 1.0, -face))
        if not dock:
            return
        for dx, dy in N4:                # straight down to the lake, if it's close
            for k in range(2, 8):
                t = (int(hx) + dx * k, int(hy) + dy * k)
                if t in lake:
                    run = [(t[0] + dx * j, t[1] + dy * j) for j in range(rng.choice((2, 3)))]
                    beside = {(a + dy * s, b + dx * s) for a, b in run for s in (-2, -1, 1, 2)}
                    if all(r in lake and grid[r[1]][r[0]] in "1hvgl" for r in run) and not any(0 <= a < W and 0 <= b < H and grid[b][a] == "D" for a, b in beside):
                        back = (t[0] - dx, t[1] - dy)   # (one tile up the bank, so it meets the shore)
                        for a, b in ([back] if grid[back[1]][back[0]] in ".Ts" else []) + run:
                            grid[b][a] = "D"
                        docks += 1
                    return
                if not (0 < t[0] < W and 0 < t[1] < H) or grid[t[1]][t[0]] not in ".Ts X":
                    break
    for i, (kind, width, pts) in enumerate(roads):
        if i in (1, 3):
            continue                     # (no houses on Bedford St or the back road)
        gap = 13.0 if i in (0, 2) else 7.5
        c = curve(pts, 0.5)
        run = 0.0
        nxt = 3.0
        for a, b in zip(c, c[1:]):
            run += math.dist(a, b)
            if run < nxt:
                continue
            nxt = run + gap + rng.random() * 3.0
            ang = math.atan2(b[1] - a[1], b[0] - a[0])
            for side in (1, -1):
                hx = a[0] - math.sin(ang) * side * (width / 2 + 2.4) - 0.5
                hy = a[1] + math.cos(ang) * side * (width / 2 + 2.4) - 0.5
                house(hx, hy, ang + (math.pi / 2 if side > 0 else -math.pi / 2), rng.random() < 0.8)
    lewis = [t for t in isl if T((0, 1110))[1] < t[1] < T((0, 1235))[1]]
    nelson = [t for t in isl if t[1] < T((0, 800))[1]]
    lx = sum(t[0] for t in lewis) / len(lewis)
    for fy in (1150, 1172, 1196):        # Lewis Island's cottages, on its east side
        house(lx + 0.6, T((0, fy))[1], 0.0, True)
    nx, ny = sum(t[0] for t in nelson) / len(nelson), sum(t[1] for t in nelson) / len(nelson)
    house(nx - 1, ny - 0.5, math.pi / 2, True)

    for y in range(H):
        for x in range(W):
            if (x in (0, W - 1) or y in (0, H - 1)) and grid[y][x] in ".s":
                grid[y][x] = "T"

    # ---------------------------------------------------------------- rocks and clam beds
    spots = []
    for p, size, high, name in ROCKS:
        t = tile(p)
        if t not in lake:
            t = min(lake, key=lambda c: math.dist(c, t))
        if grid[t[1]][t[0]] not in "BD":
            grid[t[1]][t[0]] = "r"
        cx, cy = (T(p) if tile(p) == t else (t[0] + .5, t[1] + .5))
        spots.append(("lake_rock", cx, cy, size, high))
    for p in CLAMS:
        t = min((c for c in lake if grid[c[1]][c[0]] in "1vl" and dist.get(c, 9) <= 2), key=lambda c: math.dist(c, T(p)))
        grid[t[1]][t[0]] = "1"
        spots.append(("clam_bed", t[0] + .5, t[1] + .5))

    mid = (lot[1] + lot[3] + 1) / 2.0
    spots += [
        ("ramp", shore + 3.0, ry + 0.5, math.pi, 7.0, 3.0),
        ("ramp", oshore - 2.0, float(oy), 0.0, 5.0, 2.0, 1),
        ("lot", (lot[0] + lot[2] + 1) / 2.0, mid, lot[2] - lot[0] + 1, lot[3] - lot[1] + 1),
        ("lot_gate", lot[2] + 1.6, mid, 0.0, 3.0),
        ("mw_sign", lot[2] + 2.4, lot[1] + 0.4, 0),
        ("bus_stop", start[0] + 0.5, start[1] + 0.5, 0),
        ("launch", tx + 1.5, ty + 1.5, 0),
        ("kiosk", lot[0] + 0.4, lot[1] - 0.6, 0),
        ("angler_boats", shore - 5.5, ry - 6.5, 3),
        ("angler_local", 144.5, 329.5, math.pi),      # by the ramp: he has the shell tip for Turner
        ("angler_shore", 147.6, 343.5, math.pi)]
    holes = []
    cands = [t for t in lake if grid[t[1]][t[0]] in "hg2wr" and dist.get(t, 0) >= 3]
    rng.shuffle(cands)
    for t in cands:
        if all(math.dist(t, h) > 24 for h in holes):
            holes.append(t)
        if len(holes) >= 22:
            break
    spots += [("fishing_hole", h[0] + .5, h[1] + .5) for h in holes]
    legend = min(pools | river, key=lambda t: math.dist(t, T(LEGEND)))

    # the rental waits against the dock, on the side away from the ramp, where you can board it
    # (moved here last, so the fishing holes above keep their places)
    grid[boat[1]][boat[0]] = "h"
    boat = (shore - 1, ry + 4)
    grid[boat[1]][boat[0]] = "B"

    # report: what a boat can reach from the ramp
    wetc = {(x, y) for y in range(H) for x in range(W) if grid[y][x] in "1h234vglwqoxrkUFJB"}
    seen = flood(wetc, boat)
    for name, p in (("west bay", (335, 850)), ("river (legend)", LEGEND), ("canal", _canal((1700, 200))), ("sw arm", (500, 1700)), ("north basin", (600, 420)),
                    ("old ramp", (300 + S, 912))):
        t = min(wetc, key=lambda c: math.dist(c, T(p)))
        print(f"  {name}: {'ok' if t in seen else 'NOT REACHED'}")
    print("  Assawompset cut off:", not (far & seen))
    print(f"  {W}x{H}, lake tiles {len(lake)}, houses {len(props)}, docks {docks}, lot {lot}, shore {shore}, road_x {road_x:.1f}")

    fmt = lambda pts: " ".join(f"{x:.2f},{y:.2f}" for x, y in pts)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(f"""# Long Pond, Lakeville and Freetown, MA. Generated by tools/gen_longpond.py from the MassWildlife
# depth map (docs/reference/longpond/longpond_depth_map.png); edit the script, not this file.
# {W} x {H} tiles; one tile is about 17 m of real ground (compressed about 1:7).
# Land:   . yards   T woods   C/M marsh   s sand   = road or lot   p path   R ramp   D dock   X house
#         H/W/O Ralph's shop (O door)   @ player start (bus stop)   K campsite (Goat Island)
# Water:  1 to 1 m   h to 1.8 m   2 2.8 m   3 the 15 ft hole   v g w milfoil   l pads   r rock   U canal bridge
# Spots:  lake_rock x,y size height (negative: under the surface)   clam_bed   lot_gate   ramp (the second is the old one)
# Legendary fish home (chain pickerel, the marsh river): tile {legend[0]},{legend[1]}
""")
        for kind, width, pts in roads + [track]:
            f.write(f"# line {kind} {width} {fmt(pts)}\n")
        f.write(f"# line lot {lot[3] - lot[1] + 1} {lot[0]:.2f},{mid:.2f} {lot[2] + 1:.2f},{mid:.2f}\n")
        f.write(f"# line lot 3.0 {lot[2] + 0.5:.2f},{mid:.2f} {road_x:.2f},{mid:.2f}\n")
        f.write(f"# line lot 3.0 {shore + 2.5:.2f},{mid:.2f} {lot[0] + 0.5:.2f},{mid:.2f}\n")
        f.write(f"# line trail 0.9 {fmt(shop_path)}\n# line trail 0.9 {fmt(park_path)}\n")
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
