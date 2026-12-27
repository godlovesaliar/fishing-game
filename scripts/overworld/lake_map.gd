class_name LakeMap
extends RefCounted
## Parsed map layout: the single source of truth for depth, cover and where
## you can walk. The underwater view samples it along the cast line.

const TILE := 16
const TILE_METERS := 2.5   # horizontal meters per tile, for the side view

# Atlas column of each tile in assets/art/tiles.png (see gen_placeholder_art.py)
enum Atlas { W1, W2, W3, W4, GRASS, SAND, PATH, DOCK, RAMP, TREE, WALL, ROOF, DOOR, FLOWERS, WEEDS, LILY, ROCKS, LOG }

const DEPTH_M := {"1": 1.0, "h": 1.8, "2": 2.8, "3": 5.0, "4": 7.5,
		"5": 10.5, "6": 15.0, "7": 20.0}   # (Onota's basin: 30-40, 40-55 and 55-72 ft)
## As deep as the overhead water, its bed and the paper map are drawn: below this it only
## gets deeper in the side view.
const DRAWN_M := 7.5
const DEPTH_ATLAS := {"1": Atlas.W1, "h": Atlas.W2, "2": Atlas.W2, "3": Atlas.W3, "4": Atlas.W4, "5": Atlas.W4, "6": Atlas.W4, "7": Atlas.W4}
const WATER_CHARS := {
	"1": ["1", ""], "2": ["2", ""], "3": ["3", ""], "4": ["4", ""], "5": ["5", ""], "6": ["6", ""], "7": ["7", ""],
	"w": ["2", "weeds"], "l": ["1", "lily"], "r": ["2", "rock"], "k": ["3", "rock"],
	"o": ["2", "wood"], "q": ["1", "wood"], "B": ["1", ""],
	# shallow-pond extras (Turner Pond): 1.8 m flats, shallow weeds, stumps, the road culvert
	"h": ["h", ""], "v": ["1", "weeds"], "g": ["h", "weeds"], "x": ["h", "wood"], "U": ["1", "culvert"], "F": ["1", "bridge"],
	# Turner Pond: the rusted jeep on the bottom of the Swimming Hole (Bampy's lair); fish treat it as wood
	"J": ["3", "jeep"],
}
const LAND_ATLAS := {
	".": Atlas.GRASS, ",": Atlas.FLOWERS, "T": Atlas.TREE, "s": Atlas.SAND, "p": Atlas.PATH,
	"R": Atlas.RAMP, "H": Atlas.ROOF, "W": Atlas.WALL, "O": Atlas.DOOR, "D": Atlas.DOCK, "@": Atlas.SAND,
	"=": Atlas.RAMP, "C": Atlas.TREE, "M": Atlas.FLOWERS, "Z": Atlas.RAMP, "K": Atlas.SAND,
	"^": Atlas.GRASS, "u": Atlas.GRASS, "X": Atlas.WALL, "m": Atlas.SAND,
}
const COVER_ATLAS := {"weeds": Atlas.WEEDS, "lily": Atlas.LILY, "rock": Atlas.ROCKS, "wood": Atlas.LOG}
const BLOCKING := "HWX"     # only buildings stop you on foot
## Walking speed through rough ground: woods, cedar swamp, bog.
const WALK_MULT := {"T": 0.55, "C": 0.4, "M": 0.45, "m": 0.7}
## The lake let down about 3 ft (Onota's drawdown, Story.lake_state): each tile's water a
## step shallower. "m" is bare lakebed.
const LOWERED := {"1": "m", "v": "m", "l": "m", "q": "m", "h": "1", "g": "v", "x": "q", "2": "h", "w": "g", "o": "x"}
const LOWER_REACH := 4         # tiles from deeper water the shallows dry out (brooks keep running)
const KEEP_WET := "RDBU"       # the water by a ramp, a dock or a culvert is left alone
const NORTH_ROW := 118         # Onota's north basin ends at the old road
const THINNED := {"v": "1", "g": "h", "w": "2"}
const THIN_SHARE := 60         # percent of its weeds gone after a drawdown
const OLD_ROAD := [[[113.0, 113.5], [120.0, 114.4], [128.0, 115.5], [138.0, 117.0]],
		[[145.0, 117.0], [152.0, 117.0], [160.0, 117.6], [167.0, 118.4], [173.3, 119.5]]]
const WALK_OVER_WATER := "UF"  # culvert road and plank footbridge: walkable, and boats pass under

const ICE_H := 0.05            # how high the ice stands over the water, as drawn
var frozen := false            # the whole lake's iced over: you walk on it (Story.lake_ice)
var solid := {}                # tiles something stands on (Wayne's ice shack): Vector2i -> true
var state := ""                # "" as drawn | "down" (let down 3 ft) | "thin" (full again, fewer weeds)
var width := 0
var height := 0
var chars: Array[String] = []          # row strings
var depth: PackedFloat32Array          # meters, 0 on land
var cover: Array[String] = []          # "", weeds, lily, rock, wood, dock
var player_start := Vector2i.ZERO
var boat_start := Vector2i.ZERO
var shop_door := Vector2i.ZERO
## Road and path center lines from the layout ("# line <kind> <width> x,y x,y ..."), in tiles.
## The tiles say where you can walk; these say how the roads look.
var lines: Array[Dictionary] = []
## Buildings drawn in 3D ("# prop <kind> x,y angle"), standing on "X" tiles.
var props: Array[Dictionary] = []
## Placed things the 3D world draws ("# spot <kind> x,y a b ..."), in tiles: clearings,
## vernal pools, jeeps, the dam spillway, signs, junk. {"kind", "pos", "args": PackedFloat32Array}
var spots: Array[Dictionary] = []
## Which path runs where: tile -> [[from, to, half width, line index, is road], ...], from `lines`.
var _path_segs := {}
## Woods tiles you've cleared, stumps and all (HomeBase.cleared): tile -> true. The truck
## fits through and it's easy walking.
var cleared := {}
## The ground as the 3D world draws it (IsoWorld.ground_h: tiles in, height out; the water's
## surface is 0). What you can wade and drive into goes by this, so it matches what you see.
var ground: Callable
## Is a tree trunk or a stump inside a box (center in tiles, heading, half length, half
## width)? Set by IsoTrees; without it the woods are solid.
var trunk_in: Callable
## Is there a landmark on this bit of the woods (tiles)? Also IsoTrees'.
var landmark_at: Callable
const BED_SCALE := 0.2       # as IsoWorld draws a metre of depth (only used before `ground` is set)
const ON_ROAD := 100000       # path_at() on a road


func load_from(path: String, p_state := "", p_frozen := false) -> void:
	state = p_state
	frozen = p_frozen
	var text := FileAccess.get_file_as_string(path)
	for raw in text.split("\n"):
		var row := raw.strip_edges(false, true)
		if row.begins_with("# line "):
			_parse_line(row)
			continue
		if row.begins_with("# prop "):
			var parts := row.substr(7).split(" ", false)
			if parts.size() >= 3:
				var xy := parts[1].split(",")
				props.append({"kind": parts[0], "pos": Vector2(float(xy[0]), float(xy[1])), "angle": float(parts[2])})
			continue
		if row.begins_with("# spot "):
			var sp := row.substr(7).split(" ", false)
			if sp.size() >= 2:
				var sxy := sp[1].split(",")
				var args := PackedFloat32Array()
				for k in range(2, sp.size()):
					args.append(float(sp[k]))
				spots.append({"kind": sp[0], "pos": Vector2(float(sxy[0]), float(sxy[1])), "args": args})
			continue
		if row.begins_with("#") or row.is_empty():
			continue
		chars.append(row)
	height = chars.size()
	for r in chars:
		width = maxi(width, r.length())
	if state == "down":
		_let_down()
	elif state == "thin":
		_thin_weeds()
	depth.resize(width * height)
	cover.resize(width * height)
	for y in height:
		for x in width:
			var c := char_at(Vector2i(x, y))
			var i := y * width + x
			cover[i] = ""
			if WATER_CHARS.has(c):
				depth[i] = DEPTH_M[WATER_CHARS[c][0]]
				cover[i] = WATER_CHARS[c][1]
			elif c == "D":
				depth[i] = 1.6
				cover[i] = "dock"
			else:
				depth[i] = 0.0
			if c == "@":
				player_start = Vector2i(x, y)
			elif c == "B":
				boat_start = Vector2i(x, y)
			elif c == "O":
				shop_door = Vector2i(x, y)
	_index_paths()


## The lake 3 ft down: everything a step shallower, the shallows bare, the old road out of
## the water. The brooks and the water off the ramps and docks stay as they are.
func _let_down() -> void:
	var from := chars.duplicate()
	var near := PackedInt32Array()   # tiles to water deeper than the shallows, up to LOWER_REACH
	near.resize(width * height)
	near.fill(LOWER_REACH + 1)
	var edge: Array[Vector2i] = []
	for y in height:
		for x in width:
			var c := char_at(Vector2i(x, y))
			if WATER_CHARS.has(c) and String(WATER_CHARS[c][0]) != "1":
				near[y * width + x] = 0
				edge.append(Vector2i(x, y))
	for step in range(1, LOWER_REACH + 1):
		var next: Array[Vector2i] = []
		for t in edge:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = t + d
				if in_bounds(n) and near[n.y * width + n.x] > step and is_water(n):
					near[n.y * width + n.x] = step
					next.append(n)
		edge = next
	for y in height:
		var row: String = from[y]
		for x in row.length():
			if not LOWERED.has(row[x]) or near[y * width + x] > LOWER_REACH:
				continue
			var kept := false
			if LOWERED[row[x]] == "m":
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						var ny := y + dy
						if ny >= 0 and ny < height and x + dx >= 0 and x + dx < from[ny].length() and KEEP_WET.contains(from[ny][x + dx]):
							kept = true
			if not kept:
				chars[y][x] = LOWERED[row[x]]
	for side in OLD_ROAD:
		var pts := PackedVector2Array()
		for p in side:
			pts.append(Vector2(p[0], p[1]))
		lines.append({"kind": "dirt", "width": 1.6, "points": pts})


## Full again after a drawdown: the cold and the dry have killed off most of the north
## basin's weeds (the same ones every time).
func _thin_weeds() -> void:
	for y in mini(NORTH_ROW, height):
		for x in chars[y].length():
			if THINNED.has(chars[y][x]) and absi(hash(Vector2i(x / 2, y / 2))) % 100 < THIN_SHARE:
				chars[y][x] = THINNED[chars[y][x]]


func _parse_line(row: String) -> void:
	var parts := row.substr(7).split(" ", false)
	if parts.size() < 4:
		return
	var pts := PackedVector2Array()
	for i in range(2, parts.size()):
		var xy := parts[i].split(",")
		if xy.size() == 2:
			pts.append(Vector2(float(xy[0]), float(xy[1])))
	lines.append({"kind": parts[0], "width": float(parts[1]), "points": pts})


## Catmull-Rom through the points, sampled about every `step` tiles: the line a path takes.
static func curve(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2:
		return pts
	for i in pts.size() - 1:
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, pts.size() - 1)]
		var n := maxi(1, int(p1.distance_to(p2) / step))
		for k in n:
			var t := float(k) / n
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[-1])
	return out


func _index_paths() -> void:
	for li in lines.size():
		var half: float = float(lines[li].width) * 0.5
		var pts := curve(lines[li].points, 0.5)
		for i in pts.size() - 1:
			var lo := pts[i].min(pts[i + 1]) - Vector2.ONE * (half + 0.5)   # (0.5: the most `pad` asks for)
			var hi := pts[i].max(pts[i + 1]) + Vector2.ONE * (half + 0.5)
			for y in range(floori(lo.y), floori(hi.y) + 1):
				for x in range(floori(lo.x), floori(hi.x) + 1):
					var t := Vector2i(x, y)
					if not _path_segs.has(t):
						_path_segs[t] = []
					_path_segs[t].append([pts[i], pts[i + 1], half, li, lines[li].kind == "road"])


## The path drawn at a point (in tiles): its index in `lines` (the top one where paths cross),
## ON_ROAD on a road, or -1. `pad` widens the paths, up to 0.5 tiles.
func path_at(p: Vector2, pad := 0.0) -> int:
	var best := -1
	for s: Array in _path_segs.get(Vector2i(floori(p.x), floori(p.y)), []):
		if int(s[3]) <= best and not s[4]:
			continue
		var reach: float = float(s[2]) + pad
		if Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_squared_to(p) <= reach * reach:
			if s[4]:
				return ON_ROAD
			best = s[3]
	return best


func char_at(t: Vector2i) -> String:
	if t.y < 0 or t.y >= height or t.x < 0 or t.x >= chars[t.y].length():
		return "T"
	return chars[t.y][t.x]


func in_bounds(t: Vector2i) -> bool:
	return t.x >= 0 and t.y >= 0 and t.x < width and t.y < height


func depth_at_tile(t: Vector2i) -> float:
	return depth[t.y * width + t.x] if in_bounds(t) else 0.0


func cover_at_tile(t: Vector2i) -> String:
	return cover[t.y * width + t.x] if in_bounds(t) else ""


func is_water(t: Vector2i) -> bool:
	return WATER_CHARS.has(char_at(t))


func walk_mult(t: Vector2i) -> float:
	return 1.0 if cleared.has(t) else float(WALK_MULT.get(char_at(t), 1.0))


func is_walkable(t: Vector2i) -> bool:
	var c := char_at(t)
	if WALK_OVER_WATER.contains(c):
		return true
	if solid.has(t):
		return false
	if frozen and WATER_CHARS.has(c):
		return true
	return not WATER_CHARS.has(c) and not BLOCKING.contains(c)


## Can you stand at this point (map px)? The road deck carries you where it runs over water.
func is_walkable_at(p: Vector2) -> bool:
	var t := to_tile(p)
	return is_walkable(t) or (is_water(t) and path_at(p / TILE) == ON_ROAD)


## How much water stands over the ground at a point (map px), in tiles of height as drawn:
## 0 on dry land, on a dock and on a road or footbridge over the water.
func water_over(p: Vector2) -> float:
	var t := to_tile(p)
	var c := char_at(t)
	if frozen or c == "D" or WALK_OVER_WATER.contains(c) or path_at(p / TILE) == ON_ROAD:
		return 0.0
	if ground.is_valid():
		return maxf(0.0, -float(ground.call(p.x / TILE, p.y / TILE)))
	return depth_at(p) * BED_SCALE if is_water(t) else 0.0


## Walking speed at a point (map px): a path is easy going whatever it runs through.
func walk_mult_at(p: Vector2) -> float:
	return 1.0 if path_at(p / TILE) >= 0 else walk_mult(to_tile(p))


static func to_tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func tile_center(t: Vector2i) -> Vector2:
	return Vector2(t) * TILE + Vector2(TILE, TILE) * 0.5


## Out on the ice at this point (map px)?
func on_ice(p: Vector2) -> bool:
	return frozen and is_water(to_tile(p)) and path_at(p / TILE) != ON_ROAD


## Smooth depth at a world point (bilinear between tile centers).
func depth_at(p: Vector2) -> float:
	var f := p / TILE - Vector2(0.5, 0.5)
	var t0 := Vector2i(floori(f.x), floori(f.y))
	var fx := f.x - t0.x
	var fy := f.y - t0.y
	var d00 := depth_at_tile(t0)
	var d10 := depth_at_tile(t0 + Vector2i(1, 0))
	var d01 := depth_at_tile(t0 + Vector2i(0, 1))
	var d11 := depth_at_tile(t0 + Vector2i(1, 1))
	return lerpf(lerpf(d00, d10, fx), lerpf(d01, d11, fx), fy)


## Samples the water along a line for the side view.
## Returns an Array of {t, depth, cover} from `from` (angler) to `to` (lure).
func sample_line(from: Vector2, to: Vector2, count: int) -> Array:
	var out: Array = []
	for i in count:
		var t := float(i) / float(count - 1)
		var p := from.lerp(to, t)
		var tile := to_tile(p)
		var d := depth_at(p) if is_water(tile) or char_at(tile) == "D" else 0.0
		var c := cover_at_tile(tile)
		# A dock shades the water next to it too.
		if c == "" and is_water(tile):
			for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if cover_at_tile(tile + n) == "dock":
					c = "dock_edge"
		out.append({"t": t, "depth": d, "cover": c, "water": is_water(tile) or char_at(tile) == "D"})
	return out


func build_tilemaps(base: TileMapLayer, overlay: TileMapLayer, tileset: TileSet) -> void:
	base.tile_set = tileset
	overlay.tile_set = tileset
	for y in height:
		for x in width:
			var t := Vector2i(x, y)
			var c := char_at(t)
			var atlas := Atlas.GRASS
			if WATER_CHARS.has(c):
				atlas = DEPTH_ATLAS[WATER_CHARS[c][0]]
			elif LAND_ATLAS.has(c):
				atlas = LAND_ATLAS[c]
			base.set_cell(t, 0, Vector2i(atlas, 0))
			var cv := cover_at_tile(t)
			if COVER_ATLAS.has(cv):
				overlay.set_cell(t, 0, Vector2i(COVER_ATLAS[cv], 0))


static func make_tileset(texture: Texture2D) -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	var src := TileSetAtlasSource.new()
	src.texture = texture
	src.texture_region_size = Vector2i(TILE, TILE)
	var cols := texture.get_width() / TILE
	for i in cols:
		src.create_tile(Vector2i(i, 0))
	ts.add_source(src, 0)
	return ts
