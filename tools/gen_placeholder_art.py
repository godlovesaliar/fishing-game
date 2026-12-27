"""Generates the placeholder pixel art used by the vertical slice.

Run from the repo root:  python3 tools/gen_placeholder_art.py
Every PNG it writes can be replaced by hand-drawn art of the same size;
the game only cares about the file names and the tile order in tiles.png.
"""
import os
import random
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "art")
T = 16
rng = random.Random(7)


def hexc(s, a=255):
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)


# One palette for the New England lake, shared by both views.
P = {
    "deep": hexc("1b3a57"), "d3": hexc("21507a"), "d2": hexc("2b6a96"), "d1": hexc("3f8fb5"),
    "foam": hexc("8fd0e0"), "grass": hexc("4f8a3c"), "grass2": hexc("5f9e46"), "grass3": hexc("3d6f2f"),
    "sand": hexc("d8c38f"), "sand2": hexc("c4ad78"), "path": hexc("a7845a"), "path2": hexc("8f6f48"),
    "wood": hexc("8a5a33"), "wood2": hexc("6b4225"), "wood3": hexc("a8743f"),
    "stone": hexc("8d8d8a"), "stone2": hexc("6c6c6a"), "stone3": hexc("b0b0aa"),
    "leaf": hexc("2f6b2c"), "leaf2": hexc("1f4d22"), "trunk": hexc("5a3a20"),
    "weed": hexc("3f7d3a"), "weed2": hexc("5aa04c"), "lily": hexc("4c9a3f"), "lily2": hexc("e9a7c4"),
    "roof": hexc("9b3b32"), "roof2": hexc("7d2c25"), "wall": hexc("d9cfb4"), "wall2": hexc("b8ac8f"),
    "door": hexc("5a3a20"), "concrete": hexc("9a9890"), "concrete2": hexc("85837b"),
    "flower": hexc("f2e27a"), "flower2": hexc("e98aa8"), "black": hexc("1a1c20"),
}


def speckle(d, x0, base, cols, n):
    d.rectangle([x0, 0, x0 + T - 1, T - 1], fill=base)
    for _ in range(n):
        d.point((x0 + rng.randrange(T), rng.randrange(T)), fill=rng.choice(cols))


def tiles():
    names = [
        "water_d1", "water_d2", "water_d3", "water_d4", "grass", "sand", "path", "dock",
        "ramp", "tree", "shop_wall", "shop_roof", "shop_door", "grass_flowers",
        "weeds", "lily", "rocks", "log",
    ]
    img = Image.new("RGBA", (T * len(names), T), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for i, n in enumerate(names):
        x = i * T
        if n.startswith("water"):
            base = {"water_d1": P["d1"], "water_d2": P["d2"], "water_d3": P["d3"], "water_d4": P["deep"]}[n]
            d.rectangle([x, 0, x + T - 1, T - 1], fill=base)
            for _ in range(2):
                yy = rng.randrange(2, T - 2)
                xx = rng.randrange(1, T - 6)
                d.line([x + xx, yy, x + xx + 3, yy], fill=hexc("ffffff", 40))
        elif n == "grass":
            speckle(d, x, P["grass"], [P["grass2"], P["grass3"]], 14)
        elif n == "grass_flowers":
            speckle(d, x, P["grass"], [P["grass2"], P["grass3"]], 10)
            for _ in range(3):
                d.point((x + rng.randrange(1, T - 1), rng.randrange(1, T - 1)), fill=rng.choice([P["flower"], P["flower2"]]))
        elif n == "sand":
            speckle(d, x, P["sand"], [P["sand2"]], 12)
        elif n == "path":
            speckle(d, x, P["path"], [P["path2"]], 14)
        elif n == "dock":
            for k in range(4):
                c = P["wood3"] if k % 2 == 0 else P["wood"]
                d.rectangle([x, k * 4, x + T - 1, k * 4 + 3], fill=c)
                d.line([x, k * 4 + 3, x + T - 1, k * 4 + 3], fill=P["wood2"])
            d.point((x + 3, 1), fill=P["black"]); d.point((x + 12, 9), fill=P["black"])
        elif n == "ramp":
            speckle(d, x, P["concrete"], [P["concrete2"]], 10)
            for k in range(0, T, 4):
                d.line([x, k, x + T - 1, k], fill=P["concrete2"])
        elif n == "tree":
            speckle(d, x, P["grass"], [P["grass3"]], 6)
            d.rectangle([x + 7, 10, x + 8, 15], fill=P["trunk"])
            d.ellipse([x + 1, 0, x + 14, 12], fill=P["leaf2"])
            d.ellipse([x + 2, 1, x + 12, 9], fill=P["leaf"])
        elif n == "shop_wall":
            d.rectangle([x, 0, x + T - 1, T - 1], fill=P["wall"])
            for k in range(0, T, 4):
                d.line([x, k, x + T - 1, k], fill=P["wall2"])
            d.rectangle([x + 4, 4, x + 11, 9], fill=P["d1"])
            d.rectangle([x + 4, 4, x + 11, 9], outline=P["wood2"])
        elif n == "shop_roof":
            d.rectangle([x, 0, x + T - 1, T - 1], fill=P["roof"])
            for k in range(0, T, 3):
                d.line([x, k, x + T - 1, k], fill=P["roof2"])
        elif n == "shop_door":
            d.rectangle([x, 0, x + T - 1, T - 1], fill=P["wall"])
            d.rectangle([x + 4, 2, x + 11, T - 1], fill=P["door"])
            d.point((x + 10, 9), fill=P["flower"])
        elif n == "weeds":
            for _ in range(7):
                bx = x + rng.randrange(1, T - 1)
                by = rng.randrange(4, T)
                h = rng.randrange(3, 6)
                d.line([bx, by, bx + rng.choice([-1, 0, 1]), by - h], fill=rng.choice([P["weed"], P["weed2"]]))
        elif n == "lily":
            for (cx, cy, r) in [(4, 4, 3), (11, 6, 3), (6, 11, 3), (13, 13, 2)]:
                d.ellipse([x + cx - r, cy - r, x + cx + r, cy + r], fill=P["lily"])
                d.line([x + cx, cy, x + cx + r, cy], fill=P["d2"])
            d.point((x + 11, 6), fill=P["lily2"]); d.point((x + 12, 6), fill=P["lily2"])
        elif n == "rocks":
            for (cx, cy, r) in [(5, 6, 4), (11, 10, 4), (4, 12, 2)]:
                d.ellipse([x + cx - r, cy - r, x + cx + r, cy + r], fill=P["stone2"])
                d.ellipse([x + cx - r + 1, cy - r, x + cx + r - 2, cy + r - 2], fill=P["stone"])
                d.point((x + cx - 1, cy - r + 1), fill=P["stone3"])
        elif n == "log":
            d.line([x + 1, 13, x + 14, 3], fill=P["wood2"], width=3)
            d.line([x + 2, 12, x + 13, 3], fill=P["wood"], width=1)
            d.line([x + 7, 8, x + 4, 4], fill=P["wood2"])
            d.line([x + 10, 7, x + 13, 10], fill=P["wood2"])
    img.save(os.path.join(OUT, "tiles.png"))
    return names


def player():
    # 4 rows (down, left, right, up) x 2 walk frames, 16x16
    img = Image.new("RGBA", (T * 2, T * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    skin, hat, vest, pants, boot = hexc("e8b98f"), hexc("c94f3a"), hexc("3d6b8f"), hexc("4a4038"), hexc("2a2420")
    for row in range(4):
        for f in range(2):
            x, y = f * T, row * T
            leg = 1 if f else 0
            d.rectangle([x + 5, y + 11, x + 6, y + 14 - leg], fill=pants)
            d.rectangle([x + 9, y + 11, x + 10, y + 13 + leg], fill=pants)
            d.point((x + 5, y + 15 - leg), fill=boot); d.point((x + 10, y + 14 + leg if leg == 0 else y + 14), fill=boot)
            d.rectangle([x + 4, y + 6, x + 11, y + 11], fill=vest)
            d.rectangle([x + 5, y + 2, x + 10, y + 6], fill=skin)
            d.rectangle([x + 4, y + 1, x + 11, y + 3], fill=hat)
            if row == 0:
                d.rectangle([x + 4, y + 3, x + 11, y + 3], fill=hat)
                d.point((x + 6, y + 4), fill=P["black"]); d.point((x + 9, y + 4), fill=P["black"])
            elif row == 1:
                d.rectangle([x + 2, y + 2, x + 4, y + 3], fill=hat)
                d.point((x + 6, y + 4), fill=P["black"])
            elif row == 2:
                d.rectangle([x + 11, y + 2, x + 13, y + 3], fill=hat)
                d.point((x + 9, y + 4), fill=P["black"])
            else:
                d.rectangle([x + 5, y + 3, x + 10, y + 5], fill=hexc("6b4a30"))
    img.save(os.path.join(OUT, "player.png"))


def boat():
    img = Image.new("RGBA", (32, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    hull, rim, seat = hexc("7f8f7a"), hexc("5d6b59"), hexc("a68a5c")
    d.polygon([(2, 3), (25, 3), (30, 6), (30, 9), (25, 12), (2, 12)], fill=rim)
    d.polygon([(3, 4), (25, 4), (29, 7), (29, 8), (25, 11), (3, 11)], fill=hull)
    d.rectangle([9, 4, 11, 11], fill=seat)
    d.rectangle([19, 4, 21, 11], fill=seat)
    d.rectangle([0, 6, 3, 9], fill=P["black"])  # little outboard
    img.save(os.path.join(OUT, "jon_boat.png"))


def fish(name, size, body, belly, accent, pattern, deep=False):
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    tail = int(w * 0.22)
    # tail on the right, head on the left (sprites face left)
    d.polygon([(w - tail - 1, h // 2), (w - 1, 1), (w - 3, h // 2), (w - 1, h - 2)], fill=accent)
    top = 1 if deep else 2
    d.ellipse([0, top, w - tail + 2, h - 2], fill=body)
    d.ellipse([3, h // 2, w - tail - 2, h - 2], fill=belly)
    # dorsal fin
    d.polygon([(w // 3, top + 1), (w // 2, 0), (int(w * 0.68), top + 1)], fill=accent)
    if pattern == "stripe":
        d.line([4, h // 2 - 1, w - tail, h // 2 - 1], fill=accent, width=2)
    elif pattern == "bars":
        for bx in range(6, w - tail - 2, 4):
            d.line([bx, top + 2, bx, h // 2 + 1], fill=accent)
    elif pattern == "chain":       # pickerel: dark chain links along the flank
        for cx in range(4, w - tail - 2, 4):
            for cy in (top + 2, h // 2):
                d.rectangle([cx, cy, cx + 2, cy + 2], outline=accent)
    elif pattern == "whiskers":    # bullhead: barbels around the mouth
        d.line([0, h // 2, -0, h // 2 + 3], fill=accent)
        d.line([1, h // 2 + 1, 0, h - 1], fill=accent)
        d.line([2, top + 2, 0, 0], fill=accent)
    elif pattern in ("earflap", "earspot"):   # sunfish: faint bars and a dark ear flap
        for bx in range(6, w - tail - 1, 3):
            d.line([bx, top + 2, bx, h - 4], fill=body[:3] + (150,))
        d.rectangle([5, h // 2 - 2, 6, h // 2], fill=accent)
        if pattern == "earspot":
            d.point((6, h // 2 - 2), fill=hexc("d8402a"))
    elif pattern == "speckle":
        for _ in range(int(w * h / 18)):
            px, py = rng.randrange(4, w - tail), rng.randrange(top + 2, h - 3)
            d.point((px, py), fill=accent)
    # mouth + eye
    d.line([0, h // 2 + 1, 3, h // 2 + 1], fill=P["black"])
    eye = hexc("c22a2a") if name == "smallmouth" else P["black"]
    d.point((3, h // 2 - 2), fill=eye)
    d.point((4, h // 2 - 2), fill=eye)
    img.save(os.path.join(OUT, f"fish_{name}.png"))


def new_fish():
    """Turner Pond's species (added later; safe to run on its own)."""
    fish("pickerel", (40, 10), hexc("5e7a3e"), hexc("d8d6a8"), hexc("2c3a1c"), "chain")
    fish("perch", (24, 11), hexc("b9a640"), hexc("e8e0b0"), hexc("3c4020"), "bars")
    fish("bullhead", (28, 11), hexc("5a4630"), hexc("b8a888"), hexc("2e241a"), "whiskers")
    fish("banded_sunfish", (12, 10), hexc("6e6a48"), hexc("b8b08a"), hexc("1e2018"), "bars", deep=True)



def gwam_fish():
    """The 'Gwam's species (map two; safe to run on its own)."""
    fish("white_perch", (24, 11), hexc("9aa29a"), hexc("e4e6de"), hexc("4e5a52"), "stripe")
    fish("bluegill", (14, 11), hexc("4e6a52"), hexc("e0b060"), hexc("1e2a24"), "earflap", deep=True)
    fish("pumpkinseed", (13, 10), hexc("7a8a4a"), hexc("e89a40"), hexc("1e2418"), "earspot", deep=True)
    fish("carp", (40, 14), hexc("8a7440"), hexc("d8c48a"), hexc("4a3a1c"), "speckle")
    fish("bowfin", (40, 12), hexc("566a3c"), hexc("c8c49a"), hexc("2a3a1e"), "chain")
    fish("eel", (46, 8), hexc("4c4a2b"), hexc("c7b875"), hexc("2b2919"), "plain")
    fish("sucker", (32, 10), hexc("6a6252"), hexc("dcd6c4"), hexc("3a342a"), "speckle")


def onota_fish():
    """Onota's species (map four; safe to run on its own)."""
    fish("pike", (52, 12), hexc("4a6030"), hexc("dcd8a4"), hexc("1e2a14"), "speckle")
    fish("rainbow_trout", (32, 11), hexc("72876a"), hexc("eeeeea"), hexc("c85a68"), "stripe")
    fish("brown_trout", (34, 12), hexc("8c6c34"), hexc("ead08a"), hexc("33241a"), "speckle")
    fish("brook_trout", (26, 10), hexc("48573c"), hexc("ee9a58"), hexc("22301c"), "speckle")
    fish("tiger_trout", (32, 12), hexc("735428"), hexc("eebc66"), hexc("dcb860"), "chain")
    fish("rock_bass", (17, 12), hexc("7a6b38"), hexc("d6c480"), hexc("24210f"), "speckle", deep=True)
    fish("redbreast", (14, 10), hexc("61704c"), hexc("f28c38"), hexc("1f2419"), "earflap", deep=True)
    fish("channel_catfish", (40, 12), hexc("6b7577"), hexc("e0e0d6"), hexc("33383c"), "whiskers")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    tiles()
    player()
    boat()
    fish("largemouth", (34, 14), hexc("6f8f45"), hexc("d9d7a4"), hexc("2f4a22"), "stripe")
    fish("smallmouth", (30, 12), hexc("8c7a43"), hexc("d6c89a"), hexc("4d3f1e"), "bars")
    fish("crappie", (22, 14), hexc("9fae96"), hexc("dfe5d8"), hexc("33402f"), "speckle", deep=True)
    new_fish()
    print("art written to", os.path.abspath(OUT))
