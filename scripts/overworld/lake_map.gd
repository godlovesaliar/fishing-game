class_name LakeMap
extends RefCounted
## Parsed map layout: the single source of truth for depth, cover and where
## you can walk. The underwater view samples it along the cast line.

const TILE := 16
const TILE_METERS := 2.5   # horizontal meters per tile, for the side view

# Atlas column of each tile in assets/art/tiles.png (see gen_placeholder_art.py)
enum Atlas { W1, W2, W3, W4, GRASS, SAND, PATH, DOCK, RAMP, TREE, WALL, ROOF, DOOR, FLOWERS, WEEDS, LILY, ROCKS, LOG }

const DEPTH_M := {"1": 1.0, "h": 1.8, "2": 2.8, "3": 5.0, "4": 7.5}
const DEPTH_ATLAS := {"1": Atlas.W1, "h": Atlas.W2, "2": Atlas.W2, "3": Atlas.W3, "4": Atlas.W4}
const WATER_CHARS := {
	"1": ["1", ""], "2": ["2", ""], "3": ["3", ""], "4": ["4", ""],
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
	"^": Atlas.GRASS, "u": Atlas.GRASS, "X": Atlas.WALL,
}
const COVER_ATLAS := {"weeds": Atlas.WEEDS, "lily": Atlas.LILY, "rock": Atlas.ROCKS, "wood": Atlas.LOG}
const BLOCKING := "HWX"     # only buildings stop you on foot
## Walking speed through rough ground: woods, cedar swamp, bog.
const WALK_MULT := {"T": 0.55, "C": 0.4, "M": 0.45}
const WALK_OVER_WATER := "UF"  # culvert road and plank footbridge: walkable, and boats pass under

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


func load_from(path: String) -> void:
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
	return float(WALK_MULT.get(char_at(t), 1.0))


func is_walkable(t: Vector2i) -> bool:
	var c := char_at(t)
	if WALK_OVER_WATER.contains(c):
		return true
	return not WATER_CHARS.has(c) and not BLOCKING.contains(c)


static func to_tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func tile_center(t: Vector2i) -> Vector2:
	return Vector2(t) * TILE + Vector2(TILE, TILE) * 0.5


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
