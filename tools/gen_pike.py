"""Builds data/maps/route_turner_onota.txt: the drive between Turner Pond and Onota Lake.

Route 140 north out of New Bedford, then the Mass Pike (I-90) all the way west: past Worcester,
Sturbridge, Palmer, over the Connecticut River by Springfield, Westfield, up through the Berkshire
woods to Lee, and Route 7 up to Pittsfield. One long strip, EAST end = Turner, WEST end = Onota.
Each side of the Pike is its own road with a grass median between, joined by gravel crossovers;
both ends are ordinary two-way road. The Quabbin and CT River drives can start from this one.

Not to scale: the real drive is about 170 miles; this is about 760 tiles (two or three minutes).
The town order and the rivers follow the real road; exact shapes are made up (INFERRED).

Run from the repo root:  python tools/gen_pike.py
"""
import math
import os
import random

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "data", "maps", "route_turner_onota.txt")

W, H = 760, 64
rng = random.Random(1957)                # the year the Pike opened

# Everything is placed by tiles from the Turner (east) end.
STRETCHES = [(0, "new_bedford"), (70, "woods"), (150, "worcester"), (235, "sturbridge"), (330, "palmer"), (410, "springfield"),
             (495, "westfield"), (560, "berkshires"), (655, "lee"), (690, "pittsfield")]
WOODS = {"new_bedford": 0.4, "woods": 0.8, "worcester": 0.42, "sturbridge": 0.68, "palmer": 0.62, "springfield": 0.36,
         "westfield": 0.55, "berkshires": 0.9, "lee": 0.6, "pittsfield": 0.45}
HOUSES = {"new_bedford": 0.95, "lee": 0.7, "pittsfield": 0.8}
SIGNS = [(152, 6), (237, 7), (332, 8), (408, 9), (497, 10), (657, 11), (694, 12)]   # RouteProps.TOWN_NAMES index
RIVERS = [(330, 2.6, "quaboag"), (440, 11.0, "connecticut"), (512, 3.4, "westfield"), (668, 3.0, "housatonic")]   # center, half width
PULLOFFS = [(45, 1), (120, -1), (205, 1), (285, -1), (375, 1), (475, -1), (580, 1), (632, -1), (722, 1)]  # -1 north (going west), +1 south
CROSSOVERS = [175, 262, 392, 545, 610]
ROAD_W, PIKE_W = 2.9, 2.8                # (under 3: the traffic only drives the lakes' highways)
SPLIT = (92, 128)                        # where the two-way road opens out into the Pike, from the Turner end
JOIN = (640, 676)                        # ...and closes again at the Lee exit
GAP = 4.6                                # half the distance between the two sides


def from_turner(x):
    return W - x


def stretch(x):
    n = from_turner(x)
    return [s for a, s in STRETCHES if n >= a or a == 0][-1]


def mid_y(x):
    y = 32.0 + 5.5 * math.sin(x / 70.0 + 0.8) + 2.0 * math.sin(x / 27.0)
    c = W - RIVERS[1][0]                 # straight over the Connecticut River bridge
    if abs(x - c) < 45:
        k = min(1.0, (45 - abs(x - c)) / 30.0)
        yc = 32.0 + 5.5 * math.sin(c / 70.0 + 0.8) + 2.0 * math.sin(c / 27.0)
        y += (yc - y) * k * k * (3 - 2 * k)
    return y


def gap(x):
    n = from_turner(x)
    k = max(0.0, min(1.0, (n - SPLIT[0]) / (SPLIT[1] - SPLIT[0]), (JOIN[1] - n) / (JOIN[1] - JOIN[0])))
    return GAP * k * k * (3 - 2 * k)


def side_y(x, side):                     # the north (-1) or south (+1) side of the road
    return mid_y(x) + side * gap(x)


def off_road(x, y):
    return min(abs(y - side_y(x, -1)), abs(y - side_y(x, 1)))


def main():
    grid = [["."] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            median = abs(y - mid_y(x)) < gap(x)
            if off_road(x, y) > (2.8 if median else 5) and rng.random() < WOODS[stretch(max(0, min(W - 1, x + 7 * math.sin(y / 5.0) + rng.uniform(-6, 6))))] * (0.45 if median else 1.0):
                grid[y][x] = "T"
    for _ in range(2):
        g2 = [r[:] for r in grid]
        for y in range(1, H - 1):
            for x in range(1, W - 1):
                g2[y][x] = "T" if sum(grid[y + a][x + b] == "T" for a in (-1, 0, 1) for b in (-1, 0, 1)) >= 5 else "."
        grid = g2
    for y in range(H):
        for x in range(W):
            if grid[y][x] == "." and off_road(x, y) > (2.8 if gap(x) > 3 else 4) and rng.random() < 0.03:
                grid[y][x] = "T"

    for n, half, _name in RIVERS:
        for y in range(H):
            cx = W - n + (2.0 if half > 5 else 4.0) * math.sin(y / 9.0 + n)
            for x in range(int(cx - half - 3), int(cx + half + 4)):
                d = half - abs(x + 0.5 - cx)
                if d > 0:
                    grid[y][x] = "1" if d < 1.6 else "h" if d < 3 else "2" if d < 6 else "3"
                elif d > -2 and off_road(x, y) > 3 and rng.random() < 0.6:
                    grid[y][x] = "M"
    # beaver ponds beside the road up in the Berkshires, one each side
    for n, side in ((566, -1), (596, 1)):
        cx = W - n
        cy = side_y(cx, side) + side * 10
        for y in range(H):
            for x in range(cx - 14, cx + 15):
                d = math.hypot((x - cx) / 11.0, (y - cy) / 5.0) + 0.12 * math.sin(x * 0.9 + y)
                if d < 1:
                    grid[y][x] = "h" if d < 0.6 else "l" if rng.random() < 0.35 else "1"
                elif d < 1.3 and off_road(x, y) > 3:
                    grid[y][x] = "M"

    # the roads (the decks over the rivers are "U": road over water)
    lines = []
    x_split, x_join = W - SPLIT[0], W - JOIN[1]
    lines.append(("road", ROAD_W, [(x, mid_y(x)) for x in range(x_split, W + 7, 6)] + [(W + 8, mid_y(W + 8))]))
    lines.append(("road", ROAD_W, [(x, mid_y(x)) for x in range(-6, x_join, 6)] + [(x_join, mid_y(x_join))]))
    for side in (-1, 1):
        lines.append(("road", PIKE_W, [(x, side_y(x, side)) for x in range(x_join, x_split, 6)] + [(x_split, side_y(x_split, side))]))
    for x in range(W):
        for side in (-1, 1):
            ry = side_y(x + 0.5, side)
            for y in range(int(ry - ROAD_W / 2 - 0.5), int(ry + ROAD_W / 2 + 1.5)):
                grid[y][x] = "U" if grid[y][x] in "123hlU" else "="
    for n in CROSSOVERS:                 # "authorized vehicles only"
        x = W - n
        a, b = side_y(x, -1), side_y(x + 1, 1)
        lines.append(("gravel", 1.8, [(x, a + 1.2), (x + 1, b - 1.2)]))
        for y in range(int(a), int(b) + 1):
            for xx in range(x - 2, x + 4):
                if grid[y][xx] == "T":
                    grid[y][xx] = "."

    # side streets at the two ends, houses along them
    for n in (16, 40, 64, 688, 712, 738):
        x0 = W - n
        side = rng.choice((-1, 1))
        ry, ln = mid_y(x0), rng.randint(10, 17)
        sp = [(x0, ry), (x0 + rng.uniform(-3, 3), ry + side * ln * 0.5), (x0 + rng.uniform(-5, 5), ry + side * ln)]
        if not any(grid[int(p[1])][int(p[0])] in "123hM" for p in sp):
            lines.append(("road", 1.6, sp))

    pulloffs = []
    for n, side in PULLOFFS:
        px = W - n
        off = side * (ROAD_W / 2 + 2.6)
        cy = side_y(px, side) + off
        ang = math.atan2(side_y(px + 1, side) - side_y(px - 1, side), 2.0)
        lines.append(("gravel", 2.6, [(px - 3.5, side_y(px - 3.5, side) + off), (px + 3.5, side_y(px + 3.5, side) + off)]))
        for y in range(int(cy - 3), int(cy + 4)):
            for x in range(px - 6, px + 7):
                if grid[y][x] in "TM":
                    grid[y][x] = "."
        pulloffs.append((px + 0.5, cy, ang, side))

    props, taken = [], set()
    for kind, width, sp in lines:
        if kind != "road" or width == PIKE_W:
            continue
        for (xa, ya), (xb, yb) in zip(sp, sp[1:]):
            seg = math.hypot(xb - xa, yb - ya)
            ang = math.atan2(yb - ya, xb - xa)
            k = 1.0
            while k < seg:
                for side in (1, -1):
                    hx = xa + (xb - xa) * k / seg - math.sin(ang) * side * (width / 2 + 2.4)
                    hy = ya + (yb - ya) * k / seg + math.cos(ang) * side * (width / 2 + 2.4)
                    if rng.random() > HOUSES.get(stretch(hx), 0.0) or any(abs(hx - p[0]) < 8 and abs(hy - p[1]) < 6 for p in pulloffs):
                        continue
                    cells = [(int(hx) + dx, int(hy) + dy) for dx in (0, 1) for dy in (0, 1)]
                    if all(1 < cx < W - 2 and 1 < cy < H - 2 and grid[cy][cx] in ".T" and (cx, cy) not in taken for cx, cy in cells):
                        for cx, cy in cells:
                            grid[cy][cx] = "X"
                        taken.update((cx + dx, cy + dy) for cx, cy in cells for dx in range(-3, 4) for dy in range(-3, 4))
                        props.append(("house", int(hx) + 1.0, int(hy) + 1.0, -(ang + (math.pi / 2 if side > 0 else -math.pi / 2))))
                k += 4.5 + rng.random() * 3.0
    for _, hx, hy, _a in props:
        for y in range(max(0, int(hy) - 3), min(H, int(hy) + 4)):
            for x in range(max(0, int(hx) - 3), min(W, int(hx) + 4)):
                if grid[y][x] == "T":
                    grid[y][x] = "."

    dx = W - 588
    deer = [(dx - 2, 3), (dx, 16), (dx + 2, mid_y(dx)), (dx + 3, 48), (dx, 61)]
    grid[int(mid_y(W - 4))][W - 4] = "@"

    with open(OUT, "w", newline="\n") as f:
        f.write("# The Mass Pike, Turner Pond to Onota Lake (New Bedford, Worcester, Sturbridge, Palmer, Springfield, Westfield, Lee, Pittsfield).\n")
        f.write("# Generated by tools/gen_pike.py; edit the script, not this file.\n")
        f.write(f"# {W} x {H} tiles. East end: New Bedford (toward Turner). West end: Pittsfield (toward Onota).\n")
        f.write("# Land:   . grass   T woods   M marsh   = road   X house   @ start\n")
        f.write("# Water:  1 h 2 3 rivers and beaver ponds   l pads   U a bridge deck (road over water)\n")
        f.write("# Spots:  town_sign x,y yaw name   pulloff x,y yaw side (+1 south of the road)\n")
        for kind, width, sp in lines:
            f.write(f"# line {kind} {width} " + " ".join(f"{x:.2f},{y:.2f}" for x, y in sp) + "\n")
        f.write("# line deer 0.4 " + " ".join(f"{x:.2f},{y:.2f}" for x, y in deer) + "\n")
        for kind, x, y, a in props:
            f.write(f"# prop {kind} {x:.2f},{y:.2f} {a:.2f}\n")
        for n, i in SIGNS:
            x = W - n
            f.write(f"# spot town_sign {x + 0.5:.2f},{side_y(x, -1) - ROAD_W / 2 - 1.2:.2f} 0 {i}\n")
        for px, cy, ang, side in pulloffs:
            f.write(f"# spot pulloff {px:.2f},{cy:.2f} {ang:.3f} {side}\n")
        for row in grid:
            f.write("".join(row) + "\n")
    wa = math.atan2(mid_y(5.0) - mid_y(3.0), 2.0)
    ea = math.atan2(mid_y(W - 3.0) - mid_y(W - 5.0), 2.0)
    print(f"wrote {OUT}: {len(props)} houses, {len(pulloffs)} pull-offs")
    print(f'  gates: "west": [Vector2(4.0, {mid_y(4.0):.1f}), {-wa:.3f}], "east": [Vector2({W - 4.0:.1f}, {mid_y(W - 4.0):.1f}), {-(ea + math.pi):.3f}]')


if __name__ == "__main__":
    main()
