#!/usr/bin/env python3
"""Ralph's shirt print (Long Pond's shop): New Hampshire's outline in black with LIVE FREE OR DIE
across it in hunter green. Writes assets/models/angler/tex/shirt_ralph.png (ShopView lays it on
the front of his long sleeve). Needs Pillow."""
import math
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NH = [(-71.08183, 45.303304), (-71.032537, 44.657025), (-70.966814, 43.34256), (-70.807983, 43.227544),
      (-70.824413, 43.128959), (-70.703921, 43.057759), (-70.818936, 42.871543), (-70.917521, 42.887974),
      (-71.185891, 42.789389), (-71.29543, 42.696281), (-72.456542, 42.729142), (-72.544173, 42.80582),
      (-72.533219, 42.953697), (-72.445588, 43.008466), (-72.456542, 43.150867), (-72.379864, 43.572591),
      (-72.204602, 43.769761), (-72.116971, 43.994316), (-72.02934, 44.07647), (-72.034817, 44.322932),
      (-71.700724, 44.41604), (-71.536416, 44.585825), (-71.629524, 44.750133), (-71.4926, 44.914442),
      (-71.503554, 45.013027), (-71.361154, 45.270443), (-71.131122, 45.243058)]
S = 1024          # square; ShopView prints it PRINT_SIZE metres across
PAD = 40
BLACK = (18, 18, 20, 255)
GREEN = (30, 84, 50, 255)      # hunter green

k = math.cos(math.radians(44.0))
xs = [p[0] * k for p in NH]
ys = [-p[1] for p in NH]
scale = (S - 2 * PAD) / (max(ys) - min(ys))
cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
pts = [((x - cx) * scale + S / 2, (y - cy) * scale + S / 2) for x, y in zip(xs, ys)]

img = Image.new("RGBA", (S, S), (18, 18, 20, 0))
d = ImageDraw.Draw(img)
d.line(pts + pts[:2], fill=BLACK, width=20, joint="curve")

font = ImageFont.truetype(os.path.join(ROOT, "assets/fonts/BarlowCondensed-SemiBold.ttf"), 210)
text = "LIVE FREE OR DIE"
box = d.textbbox((0, 0), text, font=font, stroke_width=4)
w = Image.new("RGBA", (box[2] - box[0], box[3] - box[1]), GREEN[:3] + (0,))
ImageDraw.Draw(w).text((-box[0], -box[1]), text, font=font, fill=GREEN, stroke_width=4, stroke_fill=GREEN)
wide = S - 12
w = w.resize((wide, int(w.height * wide / w.width * 1.15)), Image.LANCZOS)
at = ((S - wide) // 2, int(S * 0.52) - w.height // 2)
# the outline breaks round the words, so they read
d.rectangle((0, at[1] - 16, S, at[1] + w.height + 16), fill=(18, 18, 20, 0))
img.alpha_composite(w, at)
img.save(os.path.join(ROOT, "assets/models/angler/tex/shirt_ralph.png"))
