"""Generates a starting layout for the New England lake.

The output (data/maps/new_england_lake.txt) is meant to be hand-edited after
this; re-running the script overwrites it. Legend is written into the file.
"""
import math
import os
import random
from collections import deque

W, H = 72, 44
rng = random.Random(1912)
OUT = os.path.join(os.path.dirname(__file__), "..", "data", "maps", "new_england_lake.txt")

LEGEND = """# New England lake layout. One character per 16px tile.
# Land:   . grass   , flowers   T tree   s sand   p path   R boat ramp
#         H shop roof   W shop wall   O shop door (interact here)   D dock (walkable, over water)
# Water:  1 shallow (<1.5m)  2 (~3m)  3 (~5m)  4 deep (~8m)
# Cover:  w weed bed (2)   l lily pads (1)   r rocks (2)   k rock pile (3)   o fallen tree (2)   q fallen tree (1)
# Start:  @ player start (sand)   B boat start (depth 1 water)
"""

def in_lake(x, y):
    cx, cy = 36, 19
    dx, dy = (x - cx) / 29.0, (y - cy) / 15.0
    ang = math.atan2(dy, dx)
    wobble = 0.12 * math.sin(ang * 3 + 0.6) + 0.07 * math.sin(ang * 7 + 1.3)
    r = math.hypot(dx, dy)
    lake = r < 1.0 + wobble
    # northwest cove (weed bay)
    if math.hypot((x - 12) / 7.0, (y - 9) / 5.0) < 1.0:
        lake = True
    # southwest lily cove
    if math.hypot((x - 13) / 5.0, (y - 29) / 4.0) < 1.0:
        lake = True
    # rocky point: a peninsula from the east shore
    if 50 <= x <= 66 and 18 <= y <= 21 and (x - 50) > abs(y - 19.5) * 2.2 - 1:
        lake = False
    return lake

grid = [["." for _ in range(W)] for _ in range(H)]
water = [[False] * W for _ in range(H)]
for y in range(1, H - 1):
    for x in range(1, W - 1):
        water[y][x] = in_lake(x, y)

# distance to shore for depth
dist = [[0] * W for _ in range(H)]
q = deque()
for y in range(H):
    for x in range(W):
        if not water[y][x]:
            q.append((x, y))
            dist[y][x] = 0
        else:
            dist[y][x] = 999
while q:
    x, y = q.popleft()
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        nx, ny = x + dx, y + dy
        if 0 <= nx < W and 0 <= ny < H and dist[ny][nx] > dist[y][x] + 1:
            dist[ny][nx] = dist[y][x] + 1
            q.append((nx, ny))

for y in range(H):
    for x in range(W):
        if water[y][x]:
            d = dist[y][x]
            depth = 1 if d <= 1 else 2 if d <= 3 else 3 if d <= 6 else 4
            # coves stay shallow
            if math.hypot((x - 12) / 7.0, (y - 9) / 5.0) < 1.0 or math.hypot((x - 13) / 5.0, (y - 29) / 4.0) < 1.0:
                depth = min(depth, 2)
            grid[y][x] = str(depth)

# shoreline sand and trees
for y in range(H):
    for x in range(W):
        if water[y][x]:
            continue
        near = any(0 <= x + dx < W and 0 <= y + dy < H and water[y + dy][x + dx]
                   for dx in (-1, 0, 1) for dy in (-1, 0, 1))
        if near:
            grid[y][x] = "s" if rng.random() < 0.75 else "."
        else:
            far = min(dist[y][x], 6)
            tree_chance = 0.08 + (0.35 if y < 6 else 0.0) + (0.25 if x < 3 or x > W - 4 or y > H - 4 else 0.0)
            if rng.random() < tree_chance:
                grid[y][x] = "T"
            elif rng.random() < 0.06:
                grid[y][x] = ","

# cover
for y in range(H):
    for x in range(W):
        c = grid[y][x]
        if c not in "1234":
            continue
        if math.hypot((x - 12) / 7.0, (y - 9) / 5.0) < 0.95 and c == "2" and rng.random() < 0.7:
            grid[y][x] = "w"
        elif math.hypot((x - 13) / 5.0, (y - 29) / 4.0) < 1.0 and c == "1" and rng.random() < 0.75:
            grid[y][x] = "l"
        elif 46 <= x <= 68 and 15 <= y <= 24 and c in "23" and dist[y][x] <= 2 and rng.random() < 0.55:
            grid[y][x] = "r" if c == "2" else "k"
        elif y < 14 and c in "12" and dist[y][x] <= 2 and rng.random() < 0.10:
            grid[y][x] = "o" if c == "2" else "q"
        elif c == "2" and rng.random() < 0.03:
            grid[y][x] = "w"

# town on the south shore: find shore column x=36
tx = 36
shore_y = max(y for y in range(H) if water[y][tx])
# shop 5 wide x 3 tall below the shore
sy = shore_y + 4
for yy in range(sy, sy + 3):
    for xx in range(tx - 6, tx - 1):
        grid[yy][xx] = "H" if yy < sy + 2 else "W"
grid[sy + 2][tx - 4] = "O"
for yy in range(sy + 3, min(H - 1, sy + 5)):
    for xx in range(tx - 8, tx + 6):
        grid[yy][xx] = "."
# path from shop door to dock
for yy in range(shore_y + 1, sy + 4):
    grid[yy][tx] = "p"
for xx in range(tx - 4, tx + 1):
    grid[sy + 3][xx] = "p"
# dock: 6 tiles into the lake
for yy in range(shore_y - 5, shore_y + 1):
    grid[yy][tx] = "D"
for xx in range(tx - 1, tx + 2):
    grid[shore_y - 5][xx] = "D"
# ramp east of the dock
for yy in range(shore_y + 1, shore_y + 3):
    grid[yy][tx + 3] = "R"
grid[shore_y][tx + 3] = "1"
grid[shore_y - 1][tx + 3] = "B"
grid[shore_y + 1][tx + 1] = "@"
# clear trees around town
for yy in range(shore_y + 1, min(H - 1, sy + 5)):
    for xx in range(tx - 8, tx + 7):
        if grid[yy][xx] == "T":
            grid[yy][xx] = "."
# border of trees
for x in range(W):
    grid[0][x] = "T"; grid[H - 1][x] = "T"
for y in range(H):
    grid[y][0] = "T"; grid[y][W - 1] = "T"

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as f:
    f.write(LEGEND)
    for row in grid:
        f.write("".join(row) + "\n")
print(open(OUT).read())
