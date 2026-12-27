class_name MapSheet
extends RefCounted
## Builds the pictures the paper map is drawn from, once per map, from the same layout
## the 3D world uses. Laid out one pixel per tile, then enlarged with cubic smoothing so
## the shader's ink lines (drawn where a field crosses one half) run in smooth curves.
##   data_a: R water, G water depth (0..1 of 7.5 m), B roads, A woods
##   data_b: R paths and trails, G buildings and docks, B marsh and bog
##   terrain: the painted-in colors of the real ground

const PX := 4   # texture pixels per tile, after smoothing

var data_a: ImageTexture
var data_b: ImageTexture
var terrain: ImageTexture
var tiles := Vector2.ZERO

static var _cache := {}


## The sheet for a map, built the first time it's asked for.
static func for_map(map: LakeMap, map_data: MapData) -> MapSheet:
	var key := String(map_data.id) if map_data else str(map.get_instance_id())
	if not _cache.has(key):
		var s := MapSheet.new()
		s.build(map, map_data)
		_cache[key] = s
	return _cache[key]


func build(map: LakeMap, map_data: MapData) -> void:
	tiles = Vector2(map.width, map.height)
	var w := map.width
	var h := map.height
	var a := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var b := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var t := Image.create(w, h, false, Image.FORMAT_RGB8)
	var shallow := Color(0.52, 0.62, 0.64)
	var deep := Color(0.24, 0.34, 0.42)
	if map_data:
		# the pond's own water, pulled toward a map-maker's blue so it reads as water
		shallow = shallow.lerp(map_data.water_shallow, 0.35)
		deep = deep.lerp(map_data.water_deep, 0.3)
	# roads come from the layout's center lines when it has them (smooth); else from tiles
	var tile_roads := map.lines.is_empty()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(map_data.id) if map_data else "sheet")
	for ty in map.height:
		for tx in map.width:
			var tile := Vector2i(tx, ty)
			var c := map.char_at(tile)
			var wet := map.is_water(tile)
			var da := Color(0, 0, 0, 0)
			var db := Color(0, 0, 0, 1)
			var col: Color
			if wet:
				var d := map.depth_at_tile(tile) / 7.5
				da.r = 1.0
				da.g = clampf(d, 0.0, 1.0)
				col = shallow.lerp(deep, clampf(d * 1.4, 0.0, 1.0))
				match map.cover_at_tile(tile):
					"weeds":
						col = col.lerp(Color(0.38, 0.5, 0.32), 0.45)
					"lily":
						col = col.lerp(Color(0.42, 0.58, 0.34), 0.55)
					"wood":
						col = col.lerp(Color(0.36, 0.3, 0.22), 0.35)
					"rock":
						col = col.lerp(Color(0.5, 0.5, 0.48), 0.3)
				if c == "U" or c == "F":
					da.b = 1.0 if c == "U" else 0.0
					db.r = 1.0 if c == "F" else 0.0
			else:
				col = _land_color(c, rng)
				match c:
					"T", "C":
						da.a = 1.0
					"M":
						db.b = 1.0
					"=", "Z", "R":
						da.b = 1.0 if tile_roads or c == "Z" else 0.0
					"p":
						db.r = 1.0
					"H", "W", "O", "X", "D":
						db.g = 1.0
			a.set_pixel(tx, ty, da)
			b.set_pixel(tx, ty, db)
			t.set_pixel(tx, ty, col)
	# Roads and trails as the layout draws them (center lines), so they run smooth.
	for ln in map.lines:
		var kind: String = ln.kind
		var pts: PackedVector2Array = ln.points
		var width: float = maxf(float(ln.width), 0.9)
		for i in range(pts.size() - 1):
			_stamp_segment(a, b, t, pts[i], pts[i + 1], width, kind)
	# soften the tile grid first, so shorelines cut corners instead of following tile edges
	a = _blur(a)
	b = _blur(b)
	a.resize(w * PX, h * PX, Image.INTERPOLATE_CUBIC)
	b.resize(w * PX, h * PX, Image.INTERPOLATE_CUBIC)
	data_a = ImageTexture.create_from_image(a)
	data_b = ImageTexture.create_from_image(b)
	terrain = ImageTexture.create_from_image(t)   # (soft at one pixel a tile: a watercolor wash)


func _land_color(c: String, rng: RandomNumberGenerator) -> Color:
	var n := rng.randf_range(-0.008, 0.008)
	var col: Color
	match c:
		"T":
			col = Color(0.36, 0.47, 0.32)
		"C":
			col = Color(0.27, 0.38, 0.29)    # cedar swamp, darker
		"M":
			col = Color(0.56, 0.57, 0.39)    # bog and shrub fen
		"s", "@", "K":
			col = Color(0.8, 0.72, 0.55)
		"m":
			col = Color(0.62, 0.55, 0.43)    # lakebed
		"p":
			col = Color(0.66, 0.6, 0.45)
		"=", "Z", "R":
			col = Color(0.62, 0.6, 0.55)
		"^":
			col = Color(0.64, 0.64, 0.45)
		"u":
			col = Color(0.6, 0.67, 0.45)
		"H", "W", "O", "X":
			col = Color(0.64, 0.4, 0.33)
		"D":
			col = Color(0.62, 0.48, 0.33)
		",":
			col = Color(0.6, 0.66, 0.43)
		_:
			col = Color(0.57, 0.64, 0.42)
	return Color(col.r + n, col.g + n, col.b + n)


func _stamp_segment(a: Image, b: Image, t: Image, p0: Vector2, p1: Vector2, width: float, kind: String) -> void:
	# coverage falls off over a tile at the edge, so the smoothed field crosses one half
	# right at the road's edge
	var r := width * 0.5
	var lo := Vector2(minf(p0.x, p1.x), minf(p0.y, p1.y)) - Vector2(r + 1, r + 1)
	var hi := Vector2(maxf(p0.x, p1.x), maxf(p0.y, p1.y)) + Vector2(r + 1, r + 1)
	var road := kind == "road" or kind == "dirt"
	var col := Color(0.62, 0.6, 0.55) if kind == "road" else Color(0.66, 0.6, 0.45)
	for y in range(maxi(0, floori(lo.y)), mini(a.get_height(), ceili(hi.y) + 1)):
		for x in range(maxi(0, floori(lo.x)), mini(a.get_width(), ceili(hi.x) + 1)):
			var p := Vector2(x + 0.5, y + 0.5)
			var q := Geometry2D.get_closest_point_to_segment(p, p0, p1)
			var cov := clampf(r - p.distance_to(q) + 0.5, 0.0, 1.0)
			if cov <= 0.0:
				continue
			if road:
				var ca := a.get_pixel(x, y)
				ca.b = maxf(ca.b, cov)
				a.set_pixel(x, y, ca)
			else:
				var cb := b.get_pixel(x, y)
				cb.r = maxf(cb.r, cov)
				b.set_pixel(x, y, cb)
			if a.get_pixel(x, y).r < 0.5:   # (over water the culvert keeps the water color)
				t.set_pixel(x, y, t.get_pixel(x, y).lerp(col, cov))


## A 3 x 3 binomial blur (1 2 1), edges clamped.
static func _blur(src: Image) -> Image:
	var w := src.get_width()
	var h := src.get_height()
	var dst := Image.create(w, h, false, src.get_format())
	var k := [1.0, 2.0, 1.0]
	for y in h:
		for x in w:
			var acc := Color(0, 0, 0, 0)
			for j in 3:
				var yy := clampi(y + j - 1, 0, h - 1)
				for i in 3:
					var c := src.get_pixel(clampi(x + i - 1, 0, w - 1), yy)
					var wt: float = k[i] * k[j]
					acc += c * wt
			dst.set_pixel(x, y, acc / 16.0)
	return dst
