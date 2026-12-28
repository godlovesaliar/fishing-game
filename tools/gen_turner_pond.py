"""Builds data/maps/turner_pond.txt from the traced map sketch.

Turner Pond (Three Mile Pond), Dartmouth / New Bedford, MA. The water outline comes from
docs/reference/turner-pond/turner_pond_map_sketch.png (traced from Booker's map screenshot):
light blue = main pond (A), mid blue = west pond (B), dark blue = the Swimming Hole (C).
Roads, depths and cover follow the Turner Pond map brief; depths are game design, not survey
data (average about 4 ft, deepest about 20 ft in the Swimming Hole).

Real size is about 1.0 x 1.4 km; one tile here is about 6 m of real pond, so the map is
compressed about 1:2.4 into 2.5 m game tiles. Shapes are kept.

Run from the repo root (needs Pillow):  python tools/gen_turner_pond.py
"""
import math
import os
import random
from collections import deque

from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..")
SKETCH = os.path.join(ROOT, "docs", "reference", "turner-pond", "turner_pond_map_sketch.png")
OUT = os.path.join(ROOT, "data", "maps", "turner_pond.txt")

X0, Y0, X1, Y1 = 150, 10, 1390, 1610     # crop of the sketch, in sketch pixels
S = 7                                    # sketch pixels per tile (about 2x the first build)
K = 13 / S                               # depth bands were tuned at 13 px per tile
W = (X1 - X0) // S
H = (Y1 - Y0) // S
rng = random.Random(1949)                # the year the dam went in

COL_A = (120, 170, 200)
COL_B = (95, 145, 190)
COL_C = (50, 95, 150)
COL_LINE = (40, 60, 120)                 # the inferred old river channel
COL_LAND = (222, 232, 214)


def near(c, ref, tol=12):
    return all(abs(a - b) <= tol for a, b in zip(c, ref))


def tile_of(xs, ys):
    return (int((xs - X0) / S), int((ys - Y0) / S))


def line_tiles(pts, width=1):
    """Tiles along a polyline given in sketch pixels."""
    out = set()
    for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
        steps = int(max(abs(xb - xa), abs(yb - ya)) / 3) + 1
        for i in range(steps + 1):
            t = i / steps
            tx, ty = tile_of(xa + (xb - xa) * t, ya + (yb - ya) * t)
            for dx in range(width):
                for dy in range(width):
                    out.add((tx + dx, ty + dy))
    return {(x, y) for x, y in out if 0 <= x < W and 0 <= y < H}


# Roads from Booker's map (Google map coordinates x2 = sketch pixels).
SHAWMUT = [(510, 830), (600, 940), (980, 1300), (1120, 1520)]
HIGH_HILL = [(160, 0), (510, 830)]
NEW_PLAINVILLE = [(1422, 1070), (1180, 1150), (960, 1300), (690, 1500)]
OLD_PLAINVILLE = [(0, 1490), (400, 1570), (660, 1530), (980, 1470), (1422, 1400)]
FIRE_LANE = [(0, 760), (500, 820)]
WALKDOWN = []               # filled in by main(): start -> boat, in tiles
SHACK_PATH = []             # bait shack door -> road, in tiles
RIVER = [(760, 80), (780, 400), (750, 680), (640, 920), (520, 1040), (480, 1280), (410, 1570)]
CROSSING = (600, 950)
CHANNEL = (540, 1185)       # the 12 ft channel to the Swimming Hole (place to confirm with Booker)
DAM = (410, 1570)
LEGEND = (575, 1290)        # the deep end of the Swimming Hole


def _seg_dist(px, py, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / max(1e-6, dx * dx + dy * dy)))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def road_dist(px, py):
    """Sketch-pixel distance to New Plainville or Old Plainville Rd."""
    best = 1e9
    for line in (NEW_PLAINVILLE, OLD_PLAINVILLE):
        for a, b in zip(line, line[1:]):
            best = min(best, _seg_dist(px, py, a, b))
    return best


PROPS = []                  # (kind, x, y, angle) in tiles, for buildings drawn in 3D


def classify():
    im = Image.open(SKETCH).convert("RGB")
    region = [[None] * W for _ in range(H)]   # "A", "B", "C" or None for land
    for ty in range(H):
        for tx in range(W):
            counts = {"A": 0, "B": 0, "C": 0, "line": 0, "land": 0}
            for py in range(Y0 + ty * S, Y0 + ty * S + S, 2):
                for px in range(X0 + tx * S, X0 + tx * S + S, 2):
                    c = im.getpixel((px, py))
                    if near(c, COL_A):
                        counts["A"] += 1
                    elif near(c, COL_B):
                        counts["B"] += 1
                    elif near(c, COL_C, 16):
                        counts["C"] += 1
                    elif near(c, COL_LINE, 20):
                        counts["line"] += 1
                    elif near(c, COL_LAND, 10) or near(c, (170, 200, 215), 10) or near(c, (200, 200, 200), 10):
                        counts["land"] += 1
            water = counts["A"] + counts["B"] + counts["C"] + counts["line"]
            if water == 0 and counts["land"] == 0:
                region[ty][tx] = "label"            # covered by a text label: decide from neighbors
            elif water > counts["land"] and water > 0:
                best = max(("A", "B", "C"), key=lambda k: counts[k])
                region[ty][tx] = best if counts[best] > 0 else "?"
    # tiles hidden under map labels take the most common neighbor (land or a water region)
    for _ in range(12):
        changed = False
        for ty in range(H):
            for tx in range(W):
                if region[ty][tx] != "label":
                    continue
                votes = {}
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        if 0 <= tx + dx < W and 0 <= ty + dy < H:
                            r = region[ty + dy][tx + dx]
                            if r != "label":
                                votes[r] = votes.get(r, 0) + 1
                if votes:
                    region[ty][tx] = max(votes, key=votes.get)
                    changed = True
        if not changed:
            break
    for ty in range(H):
        for tx in range(W):
            if region[ty][tx] == "label":
                region[ty][tx] = None
    # river-line-only tiles take a neighbor's region
    for ty in range(H):
        for tx in range(W):
            if region[ty][tx] == "?":
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1)):
                    r = region[ty + dy][tx + dx] if 0 <= tx + dx < W and 0 <= ty + dy < H else None
                    if r in ("A", "B", "C"):
                        region[ty][tx] = r
                        break
                else:
                    region[ty][tx] = "A"
    return region


def drop_specks(region, min_size=20):
    seen = set()
    for ty in range(H):
        for tx in range(W):
            if region[ty][tx] and (tx, ty) not in seen:
                comp, q = [], deque([(tx, ty)])
                seen.add((tx, ty))
                while q:
                    x, y = q.popleft()
                    comp.append((x, y))
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        n = (x + dx, y + dy)
                        if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and region[n[1]][n[0]]:
                            seen.add(n)
                            q.append(n)
                if len(comp) < min_size:
                    for x, y in comp:
                        region[y][x] = None


def widen_narrows(region, passes=2):
    """Water passages in the main and west ponds at least 4 tiles across, so the boat
    can turn in them (the sketch's back channel behind the big island is very tight).
    Never eats the strip that keeps the Swimming Hole apart."""
    def span(x, y, dx, dy, r):
        n = 1
        for sgn in (1, -1):
            k = 1
            while k <= 4 and 0 <= x + dx * k * sgn < W and 0 <= y + dy * k * sgn < H \
                    and region[y + dy * k * sgn][x + dx * k * sgn] == r:
                n += 1
                k += 1
        return n

    for _ in range(passes):
        grow = []
        for y in range(20, H - 20):
            for x in range(1, W - 1):
                r = region[y][x]
                if r not in ("A", "B"):
                    continue
                for dx, dy in ((1, 0), (0, 1)):
                    if span(x, y, dx, dy, r) < 4 and span(x, y, dy, dx, r) >= 4:
                        for sgn in (1, -1):
                            nx, ny = x + dx * sgn, y + dy * sgn
                            if 0 <= nx < W and 0 <= ny < H and region[ny][nx] is None and not any(
                                    0 <= nx + ex < W and 0 <= ny + ey < H and region[ny + ey][nx + ex] == "C"
                                    for ex in (-2, -1, 0, 1, 2) for ey in (-2, -1, 0, 1, 2)):
                                grow.append((nx, ny, r))
        for x, y, r in grow:
            region[y][x] = r


def dist_to_land(region):
    dist = [[0] * W for _ in range(H)]
    q = deque()
    for y in range(H):
        for x in range(W):
            if region[y][x]:
                dist[y][x] = 10**6
            else:
                q.append((x, y))
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < W and 0 <= ny < H and dist[ny][nx] > dist[y][x] + 1:
                dist[ny][nx] = dist[y][x] + 1
                q.append((nx, ny))
    return dist


# ---------------------------------------------------------------------------------------------
# Places from Booker's memory (2026-12-13), in TILE coordinates (x, y), read off Booker's two
# annotated screenshots (docs/reference/turner-pond/content/). Booker fished mostly this side:
# down the trail to the two clearings at the channel, the sand pit beach, round the far end.
#
# Foot trails (red in Booker's sketch): the sand pit up through the woods to a fork, one way to
# the bait shop, one way west to the point at the tip of the channel (Booker's number 1 spot).
# Keep the center line at least 0.65 of a tile from water, or the angler gets stuck on it
# (tests/path_test.gd walks every one).
FOOT_TRAILS = [
    [(79.5, 181.0), (78.5, 175.0), (76.5, 169.0), (73.0, 166.0), (69.8, 163.2)],       # sand pit -> fork
    [(69.8, 163.2), (66.0, 162.6), (61.5, 162.2), (58.5, 162.4), (55.65, 162.7)],       # fork -> channel point
    [(69.8, 163.2), (67.6, 158.0), (66.2, 153.0), (66.6, 148.6), (69.4, 146.6)],       # fork -> bait shop
    [(76.5, 169.0), (74.2, 163.6), (72.2, 158.6), (69.2, 151.4), (66.6, 148.8)],       # second way up to the shop
    [(55.65, 162.7), (57.3, 162.4), (58.3, 162.3), (58.85, 161.2), (59.0, 159.2), (59.9, 157.2), (61.0, 155.0), (61.9, 153.6),
     (62.7, 152.6), (62.9, 151.2), (63.8, 149.4), (66.6, 148.6)],       # shore path, point -> shop
    # west pond parking (Old Plainville Rd) -> the sand pit, through the vernal pools
    [(51.5, 218.0), (53.0, 213.0), (55.2, 209.0), (57.6, 205.8), (59.6, 203.2), (62.4, 200.2), (65.2, 198.6)],
    [(53.0, 213.0), (50.6, 208.0), (48.8, 203.0), (47.3, 200.2), (47.2, 198.0), (47.5, 196.4)],                      # branch to the west pond
]
# Overgrown side paths (yellow): east to Shawmut Ave (Booker grew up at the top of the first),
# and the faint way along the wooded strip to the far end of the channel.
OVERGROWN = [
    [(72.2, 159.6), (76.0, 156.6), (79.6, 154.0), (83.4, 153.4)],
    [(76.2, 167.4), (81.3, 166.8), (85.5, 164.4), (88.8, 162.4), (93.2, 161.6)],
    [(47.5, 196.4), (47.6, 191.5), (49.8, 185.5), (51.4, 180.0), (52.6, 175.0), (53.7, 170.6)],
]
# Little treeless fishing spots with sand at the water's edge (green): x, y, radius.
CLEARINGS = [(55.4, 163.6, 1.9), (62.0, 164.6, 1.6), (54.4, 169.6, 1.3), (48.4, 196.6, 1.2)]
# Vernal pools on the parking path: wet in spring (frogs, tadpoles), mud by late summer.
VERNAL_POOLS = [(56.0, 205.8, 1.7), (58.9, 202.4, 1.3), (61.0, 203.6, 1.1)]
PARKING = (51.5, 217.9)          # gravel pull-off on Old Plainville Rd, east of the dam
ISLAND_CAMP = (28.5, 169.6)      # big island, south end: someone's old fire ring (Booker found one)
JEEP_WOODS = (72.4, 163.7, 0.9)  # a 1960s jeep rusting in the woods, in the V of the trails
JEEP_SUNK = [(60, 182), (61, 182)]  # another one on the bottom of the Swimming Hole: Bampy's lair
SPILLWAY = (37.5, 220.5)         # concrete outlet box with a pipe railing, pond side of the dam road
CAUTION_SIGN = (36.35, 224.95)    # yellow "trucks entering and exiting" sign by the spillway

# The east side (Booker barely fished it, so it's the wild side). A deer trail leaves New
# Plainville Rd with no sign of a way in, runs north up the east arm's woods and through the
# cedar swamp to a hidden point on the NE bog bay. No ribbon for its first stretch: you find it.
DEER_TRAIL = [(172.5, 150.5), (170.0, 141.0), (165.5, 129.0), (161.0, 114.0), (157.5, 98.0),
              (152.0, 80.0), (147.0, 64.0), (142.5, 50.0), (139.6, 40.6)]
DEER_HIDDEN = 2                  # points left off the drawn ribbon at the road end
DEER_POINT = (139.6, 38.4, 1.7)  # the hidden point: sandy bog edge looking out over the bay
DUCK_BLIND = (127.5, 33.5, 0.6)  # an old plywood duck blind out on the bog mats
INLET = (85.5, 2.5)              # where the river comes in at the top of the north arm: a riffle
MAT_AREAS = [                    # big emergent mats (Google Earth), x0, y0, x1, y1 in tiles
    (98, 22, 147, 62),           # NE bog bay: mostly mats now
    (78, 0, 95, 24),             # the inlet end of the north arm
    (144, 132, 172, 160),        # east arm
    (88, 136, 108, 160),         # main pond by the culvert (floating mats on the lily side)
]

SPOTS = []                       # (kind, x, y, extra...) written as "# spot" lines
CONTENT_LINES = []               # (kind, width, points)


def add_content(grid, region):
    """Cuts trails and clearings into the woods and lists the props the 3D world draws."""
    def land(x, y):
        return 0 <= x < W and 0 <= y < H and region[y][x] is None and grid[y][x] not in "=UZHWOX@B"

    def along(pts, step=0.25):
        for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
            n = max(1, int(math.hypot(xb - xa, yb - ya) / step))
            for i in range(n + 1):
                yield xa + (xb - xa) * i / n, ya + (yb - ya) * i / n

    for pts in FOOT_TRAILS:
        for fx, fy in along(pts):
            x, y = int(fx), int(fy)
            if land(x, y) and grid[y][x] not in "K":
                grid[y][x] = "p"
        CONTENT_LINES.append(("foot", 0.75, pts))
    for pts in OVERGROWN:
        for fx, fy in along(pts):
            x, y = int(fx), int(fy)
            if land(x, y) and grid[y][x] in "TCM,":
                grid[y][x] = "."          # no trees on it, but brush closes in from the sides
        CONTENT_LINES.append(("overgrown", 0.55, pts))
    for cx, cy, r in CLEARINGS:
        for y in range(int(cy - r - 1), int(cy + r + 2)):
            for x in range(int(cx - r - 1), int(cx + r + 2)):
                if land(x, y) and math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= r and grid[y][x] != "p":
                    wet = any(0 <= x + dx < W and 0 <= y + dy < H and region[y + dy][x + dx]
                              for dx in (-1, 0, 1) for dy in (-1, 0, 1))
                    grid[y][x] = "s" if wet else "."
        SPOTS.append(("clearing", cx, cy, r))
    for cx, cy, r in VERNAL_POOLS:
        for y in range(int(cy - r - 2), int(cy + r + 3)):
            for x in range(int(cx - r - 2), int(cx + r + 3)):
                d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if land(x, y) and d <= r + 1.4 and grid[y][x] in "TC,.p":
                    grid[y][x] = "M" if d <= r + 0.3 else "."   # a wet hollow (no trees), open ground round it
        SPOTS.append(("vernal", cx, cy, r))
    px_, py_ = PARKING
    for y in range(int(py_ - 1), int(py_ + 1) + 1):
        for x in range(int(px_ - 2), int(px_ + 2) + 1):
            if land(x, y):
                grid[y][x] = "p"
    CONTENT_LINES.append(("gravel", 1.9, [(px_ - 2.0, py_ + 0.3), (px_ + 2.0, py_ + 0.1)]))
    # the island camp: a clearing with a fire ring ("K" draws the ring and two log seats)
    cx, cy = ISLAND_CAMP
    for y in range(int(cy - 3), int(cy + 3)):
        for x in range(int(cx - 3), int(cx + 3)):
            if land(x, y) and math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= 2.2:
                grid[y][x] = "s" if math.hypot(x + 0.5 - cx, y + 0.5 - cy) > 1.6 else "."
    grid[int(cy)][int(cx)] = "K"
    # the sand pit beach: a trailer can be backed into the water anywhere along it (nothing is drawn)
    SPOTS.append(("beach_launch", 76.0, 189.0, 3.14159, 14, 12))
    # the jeeps
    jx, jy, ja = JEEP_WOODS
    for y in range(int(jy - 1), int(jy + 2)):
        for x in range(int(jx - 1), int(jx + 2)):
            if land(x, y) and grid[y][x] in "TC,":
                grid[y][x] = "."
    SPOTS.append(("jeep", jx, jy, ja))
    for x, y in JEEP_SUNK:
        grid[y][x] = "J"
    SPOTS.append(("jeep_sunk", JEEP_SUNK[0][0] + 1.0, JEEP_SUNK[0][1] + 0.5, 0.35))
    SPOTS.append(("spillway", SPILLWAY[0], SPILLWAY[1], 0.12))
    SPOTS.append(("caution_sign", CAUTION_SIGN[0], CAUTION_SIGN[1], 0.12))
    # the deer trail and its hidden point
    for fx, fy in along(DEER_TRAIL):
        x, y = int(fx), int(fy)
        if land(x, y) and grid[y][x] in "TCM,":
            grid[y][x] = ","          # flattened brush and ferns, no trees
    CONTENT_LINES.append(("deer", 0.4, DEER_TRAIL[DEER_HIDDEN:]))
    cx, cy, r = DEER_POINT
    for y in range(int(cy - r - 1), int(cy + r + 2)):
        for x in range(int(cx - r - 1), int(cx + r + 2)):
            if land(x, y) and math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= r:
                wet = any(0 <= x + dx < W and 0 <= y + dy < H and region[y + dy][x + dx]
                          for dx in (-1, 0, 1) for dy in (-1, 0, 1))
                grid[y][x] = "s" if wet else "."
    SPOTS.append(("clearing", cx, cy, r))
    SPOTS.append(("deer_point", cx, cy, r))
    SPOTS.append(("duck_blind", DUCK_BLIND[0], DUCK_BLIND[1], DUCK_BLIND[2]))
    SPOTS.append(("riffle", INLET[0], INLET[1], 1.6))
    for x0, y0, x1, y1 in MAT_AREAS:
        SPOTS.append(("mats", x0, y0, x1, y1))
    # junk: tires, bottles and cans, trash bags, scrap wood. Seeded, so it stays put between runs.
    jr = random.Random(1966)
    junk_at = [
        ("tire", PARKING[0] + 2.6, PARKING[1] - 1.2), ("tire", PARKING[0] + 3.0, PARKING[1] - 0.6),
        ("bag", PARKING[0] - 2.4, PARKING[1] - 1.0), ("cans", PARKING[0] + 0.8, PARKING[1] - 1.4),
        ("tire", jx + 1.2, jy + 0.9), ("tire", jx - 1.0, jy - 0.8), ("scrap", jx + 0.6, jy - 1.2),
        ("bottles", 55.0, 162.6), ("cans", 62.6, 163.6), ("scrap", 63.4, 164.0),
        ("bottles", 54.6, 169.0), ("bag", 49.0, 196.0), ("tire", 57.4, 207.6),
        ("scrap", 59.0, 205.0), ("cans", 66.4, 198.0), ("bottles", 70.0, 186.2), ("tire", 73.6, 183.0),
        ("cans", 29.6, 168.4), ("bottles", 27.4, 170.6), ("scrap", 48.0, 216.6), ("tire", 68.6, 150.0),
        ("bag", 71.0, 147.6), ("scrap", 80.2, 154.6), ("tire", 86.6, 164.0),
    ]
    for kind, x, y in junk_at:
        SPOTS.append(("junk_" + kind, x, y, round(jr.uniform(0, 6.28), 2)))
    # junk on the bottom, to snag and reel in (clean-the-lake): mostly where people fish
    # from shore; the number after the point is its id in the save
    wet_centers = [
        ("tire", (56.0, 165.5)), ("bottle", (60.0, 166.5)), ("boot", (53.5, 168.0)),
        ("tire", (63.0, 178.0)), ("bucket", (68.0, 190.0)), ("cart", (57.0, 192.0)),
        ("board", (46.0, 204.0)), ("bottle", (44.5, 212.0)), ("tire", (38.0, 216.0)),
        ("boot", (40.0, 214.0)), ("cart", (64.5, 136.0)), ("tire", (68.5, 135.0)),
        ("bucket", (58.0, 150.0)), ("board", (75.0, 130.0)), ("bottle", (30.0, 175.0)),
        ("tire", (110.0, 150.0)),
    ]
    n = 0
    for kind, (cx, cy) in wet_centers:
        for _ in range(60):
            x, y = int(cx + jr.uniform(-2.5, 2.5)), int(cy + jr.uniform(-2.5, 2.5))
            if 0 <= x < W and 0 <= y < H and region[y][x] and grid[y][x] in "1h2vgox":
                SPOTS.append(("wjunk_" + kind, x + jr.uniform(0.2, 0.8), y + jr.uniform(0.2, 0.8), n))
                n += 1
                break
    # the home base loop (autoload/home_base.gd): a dumpster by the bait shack for hauled junk,
    # an old axe left in a stump at the island fire ring, and a jam of logs and trash
    # choking the Shawmut Ave culvert
    SPOTS.append(("dumpster", 73.6, 144.2, 0.0))
    SPOTS.append(("axe_stump", 26.6, 168.5, 0.6))
    SPOTS.append(("culvert_jam", 66.0, 134.5, 0.785))   # under the road, across the flow (Booker 2026-12-17)


def main():
    region = classify()
    drop_specks(region)

    # The wooded strip between the West pond and the Swimming Hole is thinner than a tile in
    # the sketch: keep at least one tile of land wherever the two touch.
    strip = [(x, y) for y in range(H) for x in range(W) if region[y][x] == "B" and any(
        0 <= x + dx < W and 0 <= y + dy < H and region[y + dy][x + dx] == "C"
        for dx in (-1, 0, 1) for dy in (-1, 0, 1))]
    for x, y in strip:
        region[y][x] = None
    widen_narrows(region)
    # The 12 ft channel: one tile of water from the Swimming Hole west to the West pond.
    cx, cy = tile_of(*CHANNEL)
    for row in (cy - 1, cy, cy + 1):   # three tiles wide (room to steer), straight from the West pond into the pit
        xb = cx
        while xb > 0 and region[row][xb] != "B":
            xb -= 1
        for x in range(xb + 1, cx + 7):
            if region[row][x] is None:
                region[row][x] = "C"
    channel_tiles = []
    x = cx
    while x < W and region[cy][x] == "C" and x < cx + 12:
        x += 1
    # (the tiles just carved, plus their neighbors, get weeds below)
    channel_row = cy
    # The neck under Shawmut Ave: water runs through the culvert from the West pond to the main pond.
    for (x, y) in line_tiles([(565, 985), (640, 912)], 4):
        if region[y][x] is None:
            region[y][x] = "B" if X0 + x * S < 600 else "A"
    # outlet stream below the dam, and the inlet above the north tip
    dx_, dy_ = tile_of(*DAM)
    for y in range(dy_, H):
        region[y][dx_] = region[y][dx_] or "B"
    nx_, ny_ = tile_of(760, 80)
    for y in range(0, ny_ + 1):
        region[y][nx_] = region[y][nx_] or "A"

    dist = dist_to_land(region)
    river = line_tiles(RIVER)
    roads = set()
    for r in (SHAWMUT, HIGH_HILL, NEW_PLAINVILLE, OLD_PLAINVILLE):
        roads |= line_tiles(r, 2)
    fire_lane = line_tiles(FIRE_LANE)
    culvert_t = tile_of(*CROSSING)
    dam_t = tile_of(*DAM)
    legend_t = tile_of(*LEGEND)

    grid = [["T"] * W for _ in range(H)]
    # the short channel itself: about 10 ft of open water between weed-choked edges
    chan = [(x, row) for row in (channel_row - 1, channel_row, channel_row + 1) for x in range(W) if region[row][x] == "C"
            and any(region[row][x + k] == "B" for k in (-1, -2, -3, -4) if 0 <= x + k < W)]

    def wooded_nearby(x, y):
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if 0 <= x + dx < W and 0 <= y + dy < H and region[y + dy][x + dx] is None:
                    return True
        return False

    # ---------------------------------------------------------------- water
    for y in range(H):
        for x in range(W):
            r = region[y][x]
            if not r:
                continue
            d = math.ceil(dist[y][x] / K)   # distance from shore in bands of the original scale
            xs, ys = X0 + x * S, Y0 + y * S
            ch = "1"
            if r == "C":
                ch = "h" if d <= 1 else ("2" if d == 2 else "3")
                # sandy bottom with muck and weed cover (Booker), weediest on the east and north edges
                if d <= 1 and rng.random() < (0.6 if (xs > 560 or ys < 1250) else 0.35):
                    ch = "g"
                elif d == 2 and rng.random() < 0.25:
                    ch = "o" if rng.random() < 0.2 else "2"
            else:
                if d <= 1:
                    ch = "1"
                elif d == 2:
                    ch = "1" if rng.random() < 0.55 else "h"
                else:
                    ch = "h" if (r == "A" or rng.random() < 0.7) else "2"
                if (x, y) in river and d >= 2:
                    ch = "2"                    # the drowned Paskamanset channel
                if r == "B" and abs(x - dam_t[0]) + abs(y - dam_t[1]) <= int(5 * K) and d >= 2:
                    ch = "3"                    # dam pool
                # cover
                roll = rng.random()
                bog = r == "A" and ((xs > 830 and ys < 430) or ys < 160 or (xs > 1180 and ys > 930))
                near_culvert = r == "A" and abs(x - culvert_t[0]) + abs(y - culvert_t[1]) <= int(7 * K) and xs > 610
                if bog:
                    ch = "l" if roll < 0.4 else ("v" if roll < 0.75 else "1")
                elif near_culvert and d <= 2:
                    ch = "l" if roll < 0.7 else "v"     # lily pads and weed mats by the road
                elif d <= 1:
                    if roll < 0.32:
                        ch = "v"
                    elif roll < 0.45:
                        ch = "l"
                    elif roll < 0.6 and wooded_nearby(x, y):
                        ch = "q"                # blowdowns off the wooded shore
                    elif r == "B" and ys > 1450 and roll < 0.72:
                        ch = "r"                # pale boulders on the south shore
                elif ch == "h":
                    if roll < 0.12:
                        ch = "g"
                    elif roll < 0.16:
                        ch = "x"                # stumps from the 1949 flooding
                elif ch == "2" and roll < 0.1:
                    ch = "o"                    # sunken logs on the channel edge
                elif ch == "3" and roll < 0.3:
                    ch = "k"                    # dam riprap
            grid[y][x] = ch

    for (x, y) in chan:
        grid[y][x] = "1"      # open water (Booker: no footbridge)
        for dx, dy in ((0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1), (-2, 0), (2, 0)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < W and 0 <= ny < H and region[ny][nx] and (nx, ny) not in chan:
                grid[ny][nx] = "v" if grid[ny][nx] in "1vlq" else "g"

    # ---------------------------------------------------------------- land
    for y in range(H):
        for x in range(W):
            if region[y][x]:
                continue
            xs, ys = X0 + x * S, Y0 + y * S
            shore = dist[y][x] == 0 and any(
                0 <= x + dx < W and 0 <= y + dy < H and region[y + dy][x + dx]
                for dx in (-1, 0, 1) for dy in (-1, 0, 1))
            swamp = xs > 820 and ys < 960 and not (xs > 1250 and ys > 900)
            # the big sand pit around the Swimming Hole's southeast side, sparse cedar clumps
            # an irregular blob east and southeast of the pit, edges broken up with noise
            # it runs south toward New Plainville Rd, then the ground climbs a big hill up
            # to road level (the pond and pit sit below the road)
            ex, ey = (xs - 710) / 140.0, (ys - 1405) / 130.0
            wobble = 0.18 * math.sin(xs * 0.05) + 0.15 * math.cos(ys * 0.07) + rng.uniform(-0.08, 0.08)
            sand_pit = ex * ex + ey * ey < 1.0 + wobble and xs > 600
            hill_d = road_dist(xs, ys)
            hill = 560 <= xs <= 940 and ys > 1330 and hill_d < 52 and not shore
            bog_shore = xs > 780 and ys < 720 and xs < 1300
            if hill and hill_d < 20:
                grid[y][x] = "u"          # hilltop at road level
            elif hill:
                grid[y][x] = "T" if rng.random() < 0.12 else "^"   # grassy slope, a few trees
            elif sand_pit:
                grid[y][x] = "C" if rng.random() < 0.07 else "s"
            elif shore and bog_shore:
                grid[y][x] = "M" if rng.random() < 0.7 else "."
            elif shore:
                grid[y][x] = "." if rng.random() < 0.55 else "T"
            elif swamp:
                grid[y][x] = "C" if rng.random() < 0.9 else "M"
            else:
                r = rng.random()
                grid[y][x] = "T" if r < 0.8 else ("." if r < 0.95 else ",")

    # roads, the culvert and the dam
    for (x, y) in roads:
        if region[y][x]:
            grid[y][x] = "Z" if abs(x - dam_t[0]) <= 4 and abs(y - dam_t[1]) <= 3 else "U"
        else:
            grid[y][x] = "="
    for (x, y) in roads:          # grass shoulders
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                nx, ny = x + dx, y + dy
                if 0 <= nx < W and 0 <= ny < H and grid[ny][nx] in "TCM,":
                    grid[ny][nx] = "."
    for (x, y) in fire_lane:
        if grid[y][x] in "TC.,M":
            grid[y][x] = "p"
    # the outlet keeps flowing under the dam road
    for y in range(dam_t[1] - 1, H):
        if grid[y][dam_t[0]] == "U":
            grid[y][dam_t[0]] = "Z"

    # ---------------------------------------------------------------- the Shawmut Ave start
    # Walk-down: from the road shoulder on the west-pond side, down a path to open water.
    # The start is a shoulder tile right beside the road, so you can always walk off it.
    cxs, cys = culvert_t
    best = None
    for y in range(max(1, cys - 16), min(H - 1, cys + 17)):
        for x in range(max(1, cxs - 16), min(W - 1, cxs + 17)):
            if grid[y][x] not in ".," or region[y][x] is not None:
                continue
            if not any(grid[y + dy][x + dx] == "=" for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                continue
            # nearest open West-pond water (a tile or two off its shore)
            for r in range(2, 9):
                hit = None
                for dy in range(-r, r + 1):
                    for dx in range(-r, r + 1):
                        if abs(dx) + abs(dy) != r:
                            continue
                        wx, wy = x + dx, y + dy
                        if 0 <= wx < W and 0 <= wy < H and region[wy][wx] == "B" and dist[wy][wx] >= 2:
                            hit = (wx, wy)
                            break
                    if hit:
                        break
                if hit:
                    score = r + 0.1 * (abs(x - cxs) + abs(y - cys))
                    if best is None or score < best[0]:
                        best = (score, (x, y), hit)
                    break
    _, start, water = best
    sx, sy = start
    grid[sy][sx] = "@"
    # a 4-connected dirt path from the start down to the water; the boat waits at its end
    x, y = sx, sy
    boat = None
    while (x, y) != water:
        if abs(water[0] - x) >= abs(water[1] - y):
            x += 1 if water[0] > x else -1
        else:
            y += 1 if water[1] > y else -1
        if region[y][x] is None:
            if grid[y][x] not in "=@":
                grid[y][x] = "p"
        else:
            boat = (x, y)
            break
    if boat is None:
        boat = water
    WALKDOWN.extend([(sx + 0.5, sy + 0.5), (boat[0] + 0.5, boat[1] + 0.5)])
    grid[boat[1]][boat[0]] = "B"

    # bait shack at the roadside pull-off, east of the road, south of the crossing
    placed = False
    for r in range(3, 26):
        for dx in range(0, r + 1):
            for dy in range(1, r + 1):
                x0, y0 = cxs + dx, cys + dy
                ok = 0 <= x0 and x0 + 5 < W and y0 + 4 < H and abs(x0 + 2 - sx) + abs(y0 + 1 - sy) >= 9
                if ok:
                    for yy in range(y0, y0 + 4):
                        for xx in range(x0, x0 + 5):
                            if region[yy][xx] or grid[yy][xx] in "=UZ@B":
                                ok = False
                if ok:
                    for xx in range(x0, x0 + 5):
                        grid[y0][xx] = "H"
                        grid[y0 + 1][xx] = "H"
                        grid[y0 + 2][xx] = "W"
                        grid[y0 + 3][xx] = "."
                    grid[y0 + 2][x0 + 2] = "O"
                    grid[y0 + 3][x0 + 2] = "p"
                    # path from the door to the nearest road tile
                    door = (x0 + 2.5, y0 + 3.5)
                    rd = min(((rx, ry) for (rx, ry) in roads if grid[ry][rx] == "="),
                             key=lambda q: (q[0] + 0.5 - door[0]) ** 2 + (q[1] + 0.5 - door[1]) ** 2)
                    SHACK_PATH.extend([door, (rd[0] + 0.5, rd[1] + 0.5)])
                    placed = True
                    break
            if placed:
                break
        if placed:
            break

    # suggested campsite: the sand pit by the Swimming Hole, among the cedar clumps
    kx, ky = tile_of(700, 1350)
    for r in range(0, 9):
        found = False
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                if grid[ky + dy][kx + dx] == "s" and not found:
                    grid[ky + dy][kx + dx] = "K"
                    found = True
        if found:
            break

    # the hilltop: a small white church and a few houses along New Plainville Rd
    def place(kind, w, h, near):
        nx, ny = tile_of(*near)
        for r in range(0, 14):
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    x0, y0 = nx + dx, ny + dy
                    if not (1 <= x0 < W - w - 1 and 1 <= y0 < H - h - 1):
                        continue
                    if all(grid[yy][xx] in "u^" for yy in range(y0, y0 + h) for xx in range(x0, x0 + w)):
                        for yy in range(y0, y0 + h):
                            for xx in range(x0, x0 + w):
                                grid[yy][xx] = "X"
                        # face the road (New Plainville runs SW to NE here)
                        PROPS.append((kind, x0 + w / 2.0, y0 + h / 2.0, -0.6))
                        return True
        return False
    place("church", 3, 4, (770, 1430))
    # (the house just east of the church is the Johnsons' foundation now, a "# spot" in the map: 2026-12-21)
    place("house", 2, 2, (690, 1475))
    place("house", 2, 2, (905, 1335))

    add_content(grid, region)

    # map border: cedar and pine all the way round (keep roads and streams)
    for y in range(H):
        for x in range(W):
            if (x == 0 or y == 0 or x == W - 1 or y == H - 1) and grid[y][x] in ".,M":
                grid[y][x] = "T"

    # every water area must connect (boats pass the culvert; the channel joins the Swimming Hole)
    wet = lambda c: c in "1h234vglqoxrkUBFJ"
    q = deque([boat])
    seen = {boat}
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and wet(grid[n[1]][n[0]]):
                seen.add(n)
                q.append(n)
    for name, pt in (("main pond", (760, 500)), ("swimming hole", LEGEND), ("dam pool", (410, 1530))):
        t = tile_of(*pt)
        print(f"  {name} reachable by boat: {t in seen} ({grid[t[1]][t[0]]})")

    header = f"""# Turner Pond (Three Mile Pond), Dartmouth / New Bedford, MA. Generated by tools/gen_turner_pond.py
# from docs/reference/turner-pond/turner_pond_map_sketch.png; edit the script, not this file.
# {W} x {H} tiles; one tile is about 6 m of the real pond (compressed about 1:2.4).
# Land:   . grass   , flowers   T pine/oak   C cedar swamp   M bog/marsh   s sand   p path
#         = road   Z dam (road)   H/W/O bait shack (O door)   @ player start
# Water:  1 shallow 1 m   h flats 1.8 m   2 old channel 2.8 m   3 deep 5 m
# Cover:  v weeds (1)   g weeds (h)   l lily pads (1)   q blowdown (1)   o sunken log (2)   x stumps (h)
#         r rocks (2)   k riprap (3)   U Shawmut Ave culvert (road over water, boats pass)   B boat start
#         ^ hillside   u hilltop (road level)   X building (church, houses; drawn from "# prop" lines)
#         K campsite (sand pit, island fire ring)   J sunken jeep (5 m, Bampy's lair)
# Spots:  "# spot <kind> x,y a b": clearings, vernal pools, jeeps, dam spillway, signs, junk (pond_content.gd)
# Legendary fish home (Swimming Hole deep end): tile {legend_t[0]},{legend_t[1]}
"""
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(header)
        # Road and path center lines in tile coordinates, for drawing smooth roads in 3D.
        def tiles_line(pts):
            return " ".join(f"{(xs - X0) / S:.2f},{(ys - Y0) / S:.2f}" for xs, ys in pts)
        for kind, width, pts in (("road", 3.0, SHAWMUT), ("road", 3.0, HIGH_HILL), ("road", 3.0, NEW_PLAINVILLE),
                                 ("road", 3.0, OLD_PLAINVILLE), ("dirt", 1.9, FIRE_LANE)):   # (widened 2026-12-21 for the truck, Booker)
            f.write(f"# line {kind} {width} {tiles_line(pts)}\n")
        f.write("# line trail 0.9 " + " ".join(f"{x:.2f},{y:.2f}" for x, y in WALKDOWN) + "\n")
        for kind, px, py, ang in PROPS:
            f.write(f"# prop {kind} {px:.2f},{py:.2f} {ang:.2f}\n")
        if SHACK_PATH:
            f.write("# line trail 0.9 " + " ".join(f"{x:.2f},{y:.2f}" for x, y in SHACK_PATH) + "\n")
        for kind, width, pts in CONTENT_LINES:
            f.write(f"# line {kind} {width} " + " ".join(f"{x:.2f},{y:.2f}" for x, y in pts) + "\n")
        for sp in SPOTS:
            f.write(f"# spot {sp[0]} {sp[1]:.2f},{sp[2]:.2f} " + " ".join(f"{v:g}" for v in sp[3:]) + "\n")
        for row in grid:
            f.write("".join(row) + "\n")
    print(f"wrote {OUT}: {W}x{H}, start {start}, boat {boat}, shack {'yes' if placed else 'NO'}, legend {legend_t}")


if __name__ == "__main__":
    main()
