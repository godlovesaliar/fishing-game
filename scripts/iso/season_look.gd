class_name SeasonLook
extends RefCounted
## Seasonal New England colors for the 3D world, picked in sRGB.
## Spring: fresh yellow-greens and a few shadbush blossoms. Summer: deep, lush greens.
## Fall: blazing maples, gold grass. Winter: snow, bare brown hardwoods, dark pines.
## (WorldClock.season: 0 spring, 1 summer, 2 fall, 3 winter)

const PALETTES := [
	{   # spring
		"grass": Color(0.47, 0.66, 0.25), "grass2": Color(0.55, 0.71, 0.29),
		"lawn": Color(0.52, 0.72, 0.28), "hill": Color(0.58, 0.64, 0.33),
		"fen": Color(0.55, 0.60, 0.28), "moss": Color(0.30, 0.48, 0.22),
		"sand": Color(0.72, 0.64, 0.48), "path": Color(0.56, 0.45, 0.32),
		"pine": Color(0.13, 0.36, 0.22), "cedar": Color(0.11, 0.30, 0.24),
		"leaves": [Color(0.46, 0.66, 0.22), Color(0.57, 0.74, 0.28), Color(0.40, 0.60, 0.20)],
		"accent": [Color(0.97, 0.93, 0.92), Color(0.95, 0.72, 0.80)], "accent_chance": 0.06,
		"weed": Color(0.36, 0.58, 0.26), "reed": [Color(0.50, 0.62, 0.28), Color(0.40, 0.56, 0.24)],
		"lily": Color(0.36, 0.60, 0.26), "lily_flower": Color(0.97, 0.95, 0.88),
		"litter": [Color(0.42, 0.32, 0.2), Color(0.5, 0.4, 0.26), Color(0.32, 0.26, 0.18)], "bloom": Color(0.98, 0.95, 0.88), "bloom_amount": 0.12,
		"snow": 0.0,
	},
	{   # summer
		"grass": Color(0.36, 0.56, 0.21), "grass2": Color(0.43, 0.61, 0.24),
		"lawn": Color(0.42, 0.64, 0.24), "hill": Color(0.55, 0.58, 0.30),
		"fen": Color(0.47, 0.54, 0.24), "moss": Color(0.22, 0.40, 0.19),
		"sand": Color(0.74, 0.66, 0.49), "path": Color(0.56, 0.44, 0.30),
		"pine": Color(0.11, 0.33, 0.20), "cedar": Color(0.09, 0.27, 0.22),
		"leaves": [Color(0.25, 0.47, 0.16), Color(0.33, 0.54, 0.18), Color(0.20, 0.41, 0.15)],
		"accent": [], "accent_chance": 0.0,
		"weed": Color(0.28, 0.52, 0.22), "reed": [Color(0.46, 0.56, 0.24), Color(0.32, 0.50, 0.20)],
		"lily": Color(0.30, 0.56, 0.22), "lily_flower": Color(0.98, 0.80, 0.86),
		"litter": [Color(0.4, 0.3, 0.19), Color(0.48, 0.38, 0.24), Color(0.3, 0.24, 0.16)], "bloom": Color(0.98, 0.85, 0.3), "bloom_amount": 0.08,
		"snow": 0.0,
	},
	{   # fall
		"grass": Color(0.56, 0.56, 0.26), "grass2": Color(0.66, 0.58, 0.30),
		"lawn": Color(0.46, 0.58, 0.24), "hill": Color(0.70, 0.58, 0.32),
		"fen": Color(0.66, 0.42, 0.22), "moss": Color(0.36, 0.40, 0.20),
		"sand": Color(0.72, 0.62, 0.46), "path": Color(0.52, 0.38, 0.24),
		"pine": Color(0.11, 0.32, 0.20), "cedar": Color(0.10, 0.27, 0.21),
		"leaves": [Color(0.86, 0.20, 0.09), Color(0.95, 0.46, 0.10), Color(0.98, 0.74, 0.14),
				Color(0.80, 0.30, 0.08), Color(0.58, 0.24, 0.12), Color(0.70, 0.62, 0.18)],
		"accent": [], "accent_chance": 0.0,
		"weed": Color(0.46, 0.42, 0.20), "reed": [Color(0.72, 0.58, 0.34), Color(0.62, 0.46, 0.26)],
		"lily": Color(0.50, 0.46, 0.20), "lily_flower": Color(0.70, 0.36, 0.20),
		"litter": [Color(0.86, 0.3, 0.1), Color(0.95, 0.62, 0.14), Color(0.6, 0.3, 0.14)], "bloom": Color(0.62, 0.5, 0.85), "bloom_amount": 0.05,
		"snow": 0.0,
	},
	{   # winter
		"grass": Color(0.90, 0.92, 0.96), "grass2": Color(0.84, 0.86, 0.91),
		"lawn": Color(0.93, 0.94, 0.97), "hill": Color(0.86, 0.86, 0.88),
		"fen": Color(0.64, 0.54, 0.38), "moss": Color(0.80, 0.83, 0.88),
		"sand": Color(0.86, 0.86, 0.88), "path": Color(0.60, 0.50, 0.40),
		"pine": Color(0.09, 0.25, 0.18), "cedar": Color(0.08, 0.22, 0.18),
		"leaves": [Color(0.44, 0.36, 0.29), Color(0.52, 0.42, 0.32), Color(0.38, 0.32, 0.27)],
		"accent": [Color(0.55, 0.38, 0.25)], "accent_chance": 0.15,   # beech and oak that hold brown leaves
		"weed": Color(0.50, 0.44, 0.30), "reed": [Color(0.74, 0.62, 0.40), Color(0.62, 0.50, 0.32)],
		"lily": Color(0.42, 0.38, 0.26), "lily_flower": Color(0.42, 0.38, 0.26),
		"litter": [Color(0.48, 0.38, 0.28), Color(0.56, 0.44, 0.3), Color(0.38, 0.3, 0.22)], "bloom": Color(0.5, 0.4, 0.3), "bloom_amount": 0.0,
		"snow": 1.0,
	},
]


static func palette(season: int) -> Dictionary:
	return PALETTES[clampi(season, 0, PALETTES.size() - 1)]


## A leaf color for one tree.
static func leaf(p: Dictionary, rng: RandomNumberGenerator) -> Color:
	var acc: Array = p["accent"]
	if not acc.is_empty() and rng.randf() < float(p["accent_chance"]):
		return acc[rng.randi() % acc.size()]
	var l: Array = p["leaves"]
	return (l[rng.randi() % l.size()] as Color).lightened(rng.randf_range(-0.04, 0.08))


## Snow sitting on top of a dark shape (pine tops, rocks) in winter.
static func snowed(p: Dictionary, c: Color, amount: float) -> Color:
	return c.lerp(Color(0.92, 0.94, 0.98), float(p["snow"]) * amount)
