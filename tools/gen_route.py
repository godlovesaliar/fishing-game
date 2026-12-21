"""Builds data/maps/route_turner_gwam.txt: the drive between Turner Pond and the 'Gwam.

Route 6 east out of New Bedford's North End, over the bridge across the Acushnet River into
Fairhaven, through Mattapoisett past the harbor, the back roads of Marion between cranberry bogs,
and Cranberry Highway into Wareham. One long strip of road, west (Turner) to east (the 'Gwam),
driven in the truck the same way you drive at the lakes. It's the same road every trip; the
seasons change how it looks and Story rolls a couple of small events at its pull-offs.

Not to scale: the real drive is about 20 miles; this is about 720 tiles of road (two or three
minutes at the truck's road speed). Town order and what's beside the road follow the real Route 6;
exact shapes are made up (INFERRED).

Run from the repo root:  python tools/gen_route.py
"""
import math
import os
import random

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "data", "maps", "route_turner_gwam.txt")

W, H = 720, 64
rng = random.Random(1985)

# Where each stretch runs (x in tiles).
TOWNS = [("new_bedford", 0, 110), ("waterfront", 110, 150), ("river", 150, 176), ("fairhaven", 176, 292),
         ("woods1", 292, 330), ("mattapoisett", 330, 442), ("woods2", 442, 470), ("marion", 470, 600),
         ("wareham", 600, 720)]
SIGNS = [(178, "FAIRHAVEN"), (332, "MATTAPOISETT"), (472, "MARION"), (602, "WAREHAM")]
RIVER = (152, 174)
HARBOR = (346, 432)          # Mattapoisett harbor, south of the road
ROAD_W = 2.9          # (under 3: the traffic only drives the highways)


def town_at(x):
    for name, a, b in TOWNS:
        if a <= x < b:
            return name
    return TOWNS[-1][0]


def road_y(x):
    """The road's center line: gentle bends, dipping south toward the harbor at Mattapoisett."""
    y = 30.0 + 7.0 * math.sin(x / 61.0) + 2.5 * math.sin(x / 23.0 + 1.3)
    if HARBOR[0] - 30 < x < HARBOR[1] + 30:
        k = min(1.0, (x - (HARBOR[0] - 30)) / 30.0, ((HARBOR[1] + 30) - x) / 30.0)
        y += 5.0 * max(0.0, k)
    if RIVER[0] - 14 < x < RIVER[1] + 14:
        y = 30.0 + 7.0 * math.sin(RIVER[0] / 61.0) * 0.0 + (y - 30.0) * 0.3   # (straight over the bridge)
    return y


def main():
    grid = [["." for _ in range(W)] for _ in range(H)]

    # woods: dense between the towns and through Marion, patchy in town
    for y in range(H):
        for x in range(W):
            t = town_at(x)
            dense = t in ("woods1", "woods2", "marion")
            p = 0.85 if dense else {"new_bedford": 0.4, "wareham": 0.42, "waterfront": 0.3, "river": 0.45}.get(t, 0.5)
            if abs(y - road_y(x)) > 5 and rng.random() < p:
                grid[y][x] = "T"
    # smooth the woods into clumps (a cell becomes woods if most neighbours are)
    for _ in range(2):
        g2 = [row[:] for row in grid]
        for y in range(1, H - 1):
            for x in range(1, W - 1):
                n = sum(grid[y + dy][x + dx] == "T" for dy in (-1, 0, 1) for dx in (-1, 0, 1))
                g2[y][x] = "T" if n >= 5 else "."
        grid = g2
    # and a few lone trees in the open (yards, field edges)
    for y in range(H):
        for x in range(W):
            if grid[y][x] == "." and abs(y - road_y(x)) > 4 and rng.random() < 0.03:
                grid[y][x] = "T"

    # the Acushnet River: a band of water north to south, the road over it on the bridge
    for y in range(H):
        wob = int(2 * math.sin(y / 9.0))
        for x in range(RIVER[0] + wob, RIVER[1] + wob):
            edge = min(x - (RIVER[0] + wob), (RIVER[1] + wob - 1) - x)
            grid[y][x] = "1" if edge < 2 else ("2" if edge < 5 else "3")
    # Mattapoisett harbor: salt water south of the road, a marsh fringe along it
    for y in range(H):
        for x in range(HARBOR[0], HARBOR[1]):
            ry = road_y(x)
            shore = ry + 7 + 3 * math.sin(x / 11.0) + (HARBOR[1] - HARBOR[0]) / 2 * 0.0
            mid = (HARBOR[0] + HARBOR[1]) / 2
            shore += abs(x - mid) / ((HARBOR[1] - HARBOR[0]) / 2) * 14   # (a bay, widest in the middle)
            if y > shore:
                d = y - shore
                grid[y][x] = "1" if d < 3 else ("h" if d < 7 else "2")
            elif y > shore - 2.5:
                grid[y][x] = "M"
    # cranberry bogs in Marion and Wareham: flat rectangles beside the road, ditched round
    bogs = []
    x = 480
    while x < 650:
        side = rng.choice((-1, 1))
        bw, bh = rng.randint(14, 24), rng.randint(8, 12)
        ry = road_y(x + bw / 2)
        y0 = int(ry + 5) if side > 0 else int(ry - 5 - bh)
        y0 = max(2, min(H - bh - 2, y0))
        for yy in range(y0, y0 + bh):
            for xx in range(x, x + bw):
                grid[yy][xx] = "M"
        bogs.append((x, y0, bw, bh))
        x += bw + rng.randint(6, 16)

    # the road (the deck over the river is "U": road over water)
    lines = []
    pts = [(x, road_y(x)) for x in range(-6, W + 7, 6)]
    lines.append(("road", ROAD_W, pts))
    for x in range(W):
        ry = road_y(x + 0.5)
        for y in range(int(ry - ROAD_W / 2 - 0.5), int(ry + ROAD_W / 2 + 1.5)):
            if 0 <= y < H:
                grid[y][x] = "U" if grid[y][x] in "123h" else "="
    # side streets in town (houses line them), short and dead-ending
    streets = []
    for x0 in list(range(14, 104, 22)) + list(range(190, 280, 30)) + list(range(340, 430, 34)) + list(range(612, 708, 26)):
        side = rng.choice((-1, 1))
        if town_at(x0) == "mattapoisett":
            side = -1                       # (the harbor's to the south)
        ry = road_y(x0)
        ln = rng.randint(10, 18)
        sp = [(x0, ry), (x0 + rng.uniform(-3, 3), ry + side * ln * 0.5), (x0 + rng.uniform(-5, 5), ry + side * ln)]
        if all(0 < p[1] < H - 1 for p in sp) and not any(grid[int(p[1])][int(p[0])] in "123hM" for p in sp):
            streets.append(sp)
            lines.append(("road", 1.6, sp))

    # pull-offs: gravel lots beside the road, where the stands and events go (side: +1 south)
    pulloffs = []
    for px, side in ((92, 1), (232, -1), (300, 1), (392, -1), (520, 1), (566, -1), (690, 1)):
        ry = road_y(px)
        ang = math.atan2(road_y(px + 1) - road_y(px - 1), 2.0)
        cy = ry + side * (ROAD_W / 2 + 2.6)
        a = (px - 3.5, road_y(px - 3.5) + side * (ROAD_W / 2 + 2.6))
        b = (px + 3.5, road_y(px + 3.5) + side * (ROAD_W / 2 + 2.6))
        lines.append(("gravel", 2.6, [a, b]))
        for y in range(int(cy - 3), int(cy + 4)):
            for x in range(px - 6, px + 7):
                if 0 <= y < H and grid[y][x] in "TM,":
                    grid[y][x] = "."
        pulloffs.append((px + 0.5, cy, ang, side))

    # houses along the road and the side streets, in town, two tiles off the edge
    props = []
    taken = set()
    for kind, width, sp in lines:
        if kind != "road":
            continue
        for (xa, ya), (xb, yb) in zip(sp, sp[1:]):
            seg = math.hypot(xb - xa, yb - ya)
            ang = math.atan2(yb - ya, xb - xa)
            nx, ny = -math.sin(ang), math.cos(ang)
            k = 1.0
            while k < seg:
                for side in (1, -1):
                    hx = xa + (xb - xa) * k / seg + nx * side * (width / 2 + 2.4)
                    hy = ya + (yb - ya) * k / seg + ny * side * (width / 2 + 2.4)
                    t = town_at(hx)
                    if t not in ("new_bedford", "fairhaven", "mattapoisett", "wareham", "waterfront"):
                        continue
                    if t in ("fairhaven", "mattapoisett") and rng.random() < 0.35:
                        continue
                    cells = [(int(hx) + dx, int(hy) + dy) for dx in (0, 1) for dy in (0, 1)]
                    if all(1 < cx < W - 2 and 1 < cy < H - 2 and grid[cy][cx] in ".T" and (cx, cy) not in taken
                           for cx, cy in cells) and not any(abs(hx - p[0]) < 8 and abs(hy - p[1]) < 6 for p in pulloffs):
                        for cx, cy in cells:
                            grid[cy][cx] = "X"
                        taken.update((cx + dx, cy + dy) for cx, cy in cells for dx in range(-3, 4) for dy in range(-3, 4))
                        face = ang + (math.pi / 2 if side > 0 else -math.pi / 2)
                        props.append(("house", int(hx) + 1.0, int(hy) + 1.0, -face))
                k += 4.5 + rng.random() * 3.0
            # (clear the yards in front of each house of trees)
    for _, hx, hy, _a in props:
        for y in range(int(hy) - 3, int(hy) + 4):
            for x in range(int(hx) - 3, int(hx) + 4):
                if 0 <= y < H and 0 <= x < W and grid[y][x] == "T":
                    grid[y][x] = "."

    # a deer path across the road in the Marion woods (the wildlife draws deer at dawn and dusk)
    deer = [(538, 2), (536, 18), (540, road_y(540)), (544, 46), (541, 61)]

    # start: on the road at the west end (the truck comes in at either end anyway)
    sx = 3
    grid[int(road_y(sx))][sx] = "@"

    with open(OUT, "w", newline="\n") as f:
        f.write("# Route 6, Turner Pond to the 'Gwam (New Bedford, Fairhaven, Mattapoisett, Marion, Wareham).\n")
        f.write("# Generated by tools/gen_route.py; edit the script, not this file.\n")
        f.write(f"# {W} x {H} tiles. West end: New Bedford (toward Turner). East end: Wareham (toward the 'Gwam).\n")
        f.write("# Land:   . yards, fields   T woods   M salt marsh / cranberry bog   = road   X house   @ start\n")
        f.write("# Water:  1 shallow   h flats   2 channel   3 deep   U the Route 6 bridge deck (road over water)\n")
        f.write("# Spots:  town_sign x,y yaw name   pulloff x,y yaw side (+1 south of the road)\n")
        for kind, width, sp in lines:
            f.write(f"# line {kind} {width} " + " ".join(f"{x:.2f},{y:.2f}" for x, y in sp) + "\n")
        f.write("# line deer 0.4 " + " ".join(f"{x:.2f},{y:.2f}" for x, y in deer) + "\n")
        for kind, x, y, a in props:
            f.write(f"# prop {kind} {x:.2f},{y:.2f} {a:.2f}\n")
        for px, name in SIGNS:
            f.write(f"# spot town_sign {px + 0.5:.2f},{road_y(px) - ROAD_W / 2 - 1.2:.2f} 0 {SIGNS.index((px, name))}\n")
        for px, cy, ang, side in pulloffs:
            f.write(f"# spot pulloff {px:.2f},{cy:.2f} {ang:.3f} {side}\n")
        for row in grid:
            f.write("".join(row) + "\n")
    wy, ey = road_y(4.0), road_y(W - 4.0)
    wa = math.atan2(road_y(5.0) - road_y(3.0), 2.0)
    ea = math.atan2(road_y(W - 3.0) - road_y(W - 5.0), 2.0)
    print(f"wrote {OUT}: {len(props)} houses, {len(pulloffs)} pull-offs, {len(bogs)} bogs, {len(streets)} side streets")
    print(f'  gates: "west": [Vector2(4.0, {wy:.1f}), {-wa:.3f}], "east": [Vector2({W - 4.0:.1f}, {ey:.1f}), {-(ea + math.pi):.3f}]')


if __name__ == "__main__":
    main()
