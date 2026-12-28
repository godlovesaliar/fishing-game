extends Node3D
## Everything above the water in the fishing view (IsoSlice): the bank the angler stands
## on, the far bank, what grows and stands on them, the water's surface and the sky.
##
## It is all read off the map and the overworld: real ground heights and kinds, the
## overworld's ground shader, its trees for the season, the paths, and copies of whatever
## stands there (the shop, houses, landmarks, your camp, the dock). Looking straight back
## from the cast line, distance is squeezed the farther it goes, so the far bank of a wide
## pond still shows.
##
## Frame: IsoSlice's. x runs along the cast, y 0 is the water, -z is away from the camera.

const TILE := LakeMap.TILE
const DRAWN := 1.1            # overworld units (tiles, trees, buildings) at life size here: PEOPLE_SCALE
const EDGE := 12.0            # px step of the near bank's grid
const COL := 13.125           # px per column of the far bank (a quarter tile)
const STRIP_Z := -4.9         # how far back the near bank's own ground goes
const ROWS := [0.0, 0.3, 0.8, 1.6, 2.8, 4.6, 7.0]   # far bank rows, tiles past the water's edge
const ROW_DEPTH := 0.42       # squeezed depth of a tile past the water's edge
const BANK_MAX := 0.62        # tallest the ground stands over the water
const NIGHT_LIFT := 1.1
const PLANTS := preload("res://assets/shaders/slice_plants.gdshader")

var sl: IsoSlice
var uw: UnderwaterView
var iso: IsoWorld
var map: LakeMap
var pal: Dictionary
var _rng := RandomNumberGenerator.new()
var _bumps := FastNoiseLite.new()
var _line := Vector2.RIGHT      # along the cast, screen-right, in map terms
var _back := Vector2.UP         # away from the camera, in map terms
var _tiles_per_px := 0.0
var _unit := 1.05               # slice units per tile, along and (near the line) into the view
var _edge_v: PackedFloat32Array # per far column: tiles from the cast line to the far bank
var _col0 := 0.0                # px of the first far column
var _ground_mat: ShaderMaterial
var _cut_mat: ShaderMaterial
var _plant_mat: ShaderMaterial
var _water_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _tree_mat: ShaderMaterial
var _far_mat: ShaderMaterial
var _plants := {}               # mesh name -> [[Transform3D], [Color], sway]
var _trees := {}                # [mesh key, level, hazy] -> [[Transform3D], [Color]]
static var _meshes := {}
## Read once per map, so building a cast doesn't hitch: which tiles are dry, whether there
## is a dock, and each tile's ground (color, kind) away from the paths.
static var _seen_map: LakeMap
static var _seen_season := -1
static var _dry_tiles: PackedByteArray
static var _has_dock := false
static var _tile_kinds := {}


func build(slice: IsoSlice) -> void:
	sl = slice
	uw = slice.uw
	iso = slice.iso
	map = iso.map
	pal = iso.pal
	_rng.seed = hash([Vector2i(uw._origin.round()), int(round(uw._line_dir.angle() * 20.0)), 7])
	_bumps.seed = 11
	_bumps.frequency = 0.9
	_line = uw._line_dir * uw.dir
	_back = Vector2(_line.y, -_line.x)
	_tiles_per_px = 1.0 / (LakeMap.TILE_METERS * uw.hppm)
	_unit = LakeMap.TILE_METERS * uw.hppm * IsoSlice.S
	read_map(map)
	_materials()
	_find_far_edge()
	_build_near()
	_build_far()
	_build_water()
	_build_dock()
	_copy_landmarks()
	_build_treeline()
	_build_sky()
	_spawn_plants()
	_spawn_trees()


# ------------------------------------------------------------ where things are

## Map position (tiles) `v` tiles straight back from the cast line at px `x`.
func at(x: float, v: float) -> Vector2:
	return uw._origin / TILE + _line * ((x - uw.start_x) * _tiles_per_px) + _back * v


func is_land(x: float) -> bool:
	return uw.depth_at_x(x) <= 0.05


## Called once as the world is built too, so the first cast doesn't pay for it.
static func read_map(map: LakeMap) -> void:
	if _seen_map == map and _seen_season == WorldClock.season:
		return
	_seen_map = map
	_seen_season = WorldClock.season
	_tile_kinds.clear()
	_has_dock = false
	_dry_tiles.resize(map.width * map.height)
	for y in map.height:
		for x in map.width:
			var t := Vector2i(x, y)
			var dock := map.char_at(t) == "D"
			_has_dock = _has_dock or dock
			_dry_tiles[y * map.width + x] = 0 if dock or map.is_water(t) else 1


func _dry(q: Vector2) -> bool:
	var x := floori(q.x)
	var y := floori(q.y)
	if x < 0 or y < 0 or x >= map.width or y >= map.height:
		return true
	return _dry_tiles[y * map.width + x] == 1


## How far back (slice units, positive) something `v` tiles from the cast line is drawn:
## true to life close by, squeezed beyond.
func _deep(v: float) -> float:
	var near := 4.4
	if v <= near:
		return v * _unit
	return near * _unit + clampf((v - near) / (44.0 - near), 0.0, 1.0) * 2.0


## Size of things `v` tiles back, against life size.
func _size(v: float) -> float:
	return lerpf(1.0, 0.36, smoothstep(2.0, 30.0, v))


func _col(x: float) -> float:
	return clampf((x - _col0) / COL, 0.0, _edge_v.size() - 1.001)


## Tiles from the cast line back to the far bank at px `x`.
func edge_at(x: float) -> float:
	var c := _col(x)
	var i := int(c)
	return lerpf(_edge_v[i], _edge_v[i + 1], c - i)


func _find_far_edge() -> void:
	_col0 = -COL * 8.0
	var n := int(ceil(uw.world_w / COL)) + 16
	var raw := PackedFloat32Array()
	for i in n + 1:
		var x := _col0 + i * COL
		if is_land(x):
			raw.append(-STRIP_Z / _unit - 0.1)   # the near bank runs straight on into it
			continue
		var v := 1.0
		while v < 240.0 and not _dry(at(x, v)):   # (past the map it's all woods, so there is always a far bank)
			v += 0.25 if v < 10.0 else 0.5
		raw.append(v)
	# the water's edge runs smoothly from one column to the next
	_edge_v = raw.duplicate()
	for i in raw.size():
		var sum := 0.0
		var w := 0.0
		for k in range(-3, 4):
			var j := clampi(i + k, 0, raw.size() - 1)
			var kw := 4.0 - absf(k)
			sum += raw[j] * kw
			w += kw
		_edge_v[i] = maxf(1.9, sum / w)


## The ground's height over the water at a map point, from the overworld.
func _land_y(q: Vector2, low: float) -> float:
	var h := iso.ground_h(q.x, q.y) * 0.8
	return clampf(h, low, BANK_MAX) + _bumps.get_noise_2d(q.x * 2.0, q.y * 2.0) * 0.045


## Height of the near bank at slice (px x, z). Lower toward the water.
func near_y(x: float, z: float) -> float:
	var y := _land_y(at(x, -z / _unit), 0.12)
	return maxf(y, 0.09)


func _kind(q: Vector2) -> Array:
	var t := Vector2i(floori(q.x), floori(q.y))
	if map._path_segs.has(t):
		var path := map.path_at(q)
		if path == LakeMap.ON_ROAD:
			return [Color(0.33, 0.33, 0.34), Vector3.ZERO]
		if path >= 0:
			return [pal["path"], Vector3(0.15, 0, 0)]
	if not _tile_kinds.has(t):
		_tile_kinds[t] = _tile_ground(t)
	return _tile_kinds[t]


func _tile_ground(t: Vector2i) -> Array:
	var ch := map.char_at(t)
	if map.is_water(t) or ch == "D":
		ch = "."    # (a wet corner behind dry ground: its bank)
	var kind := Vector3(1, 0, 0)
	match ch:
		"s", "@", "K":
			kind = Vector3(0, 1, 0)
		"m":
			kind = Vector3(0, 0.6, 0)
		"p":
			kind = Vector3(0.3, 0, 0)
		"=", "R", "Z", "U":
			kind = Vector3.ZERO
		"T":
			kind = Vector3(0.45, 0, 0.55)
		"C":
			kind = Vector3(0.3, 0, 0.7)
	return [sl._ground_color(ch, pal), kind]


## Ground color and kind blended over the tiles around a point.
func _soft_kind(q: Vector2) -> Array:
	var col := Color(0, 0, 0)
	var kind := Vector3.ZERO
	var mid := _kind(q)
	if _kind(q + Vector2(-0.3, -0.3)) == mid and _kind(q + Vector2(0.3, 0.3)) == mid:
		return mid
	for o in [Vector2(-0.3, -0.3), Vector2(0.3, -0.3), Vector2(-0.3, 0.3), Vector2(0.3, 0.3)]:
		var k := _kind(q + o)
		col += (k[0] as Color) * 0.25
		kind += (k[1] as Vector3) * 0.25
	col.a = 1.0
	return [col, kind]


# ------------------------------------------------------------ materials

func _materials() -> void:
	_ground_mat = iso._ground_material()
	_ground_mat.set_shader_parameter("stretch", Vector2(1.6, 0.6))
	_cut_mat = ShaderMaterial.new()
	_cut_mat.shader = load("res://assets/shaders/slice_cut.gdshader")
	_plant_mat = ShaderMaterial.new()
	_plant_mat.shader = PLANTS
	_tree_mat = ShaderMaterial.new()
	_tree_mat.shader = load("res://assets/shaders/tree.gdshader")
	_tree_mat.set_shader_parameter("snow", float(pal["snow"]))
	_far_mat = _tree_mat.duplicate()
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://assets/shaders/slice_water.gdshader")
	for k in ["shallow_color", "deep_color", "clear_alpha", "murk"]:
		_water_mat.set_shader_parameter(k, iso.water_mat.get_shader_parameter(k))
	var woods: Color = (pal["leaves"][0] as Color).lerp(pal["pine"], 0.5).darkened(0.25)
	_water_mat.set_shader_parameter("bank_color", woods)
	_water_mat.set_shader_parameter("ice", 1.0 if uw.ice else 0.0)


func _vert(st: SurfaceTool, p: Vector3, k: Array) -> void:
	st.set_color(k[0])
	st.set_uv(Vector2(k[1].x, k[1].y))
	st.set_uv2(Vector2(k[1].z, 0.0))
	st.add_vertex(p)


func _mesh(st: SurfaceTool, mat: Material, shadow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


# ------------------------------------------------------------ the near bank

## The dry ground on the cast line itself: a rolling top back to STRIP_Z, the cut through
## it facing the camera, and a ragged sod lip where it meets the water.
func _build_near() -> void:
	var x0 := -IsoSlice.STEP * 20.0     # (past both ends of the slice: the view opens wider than it settles)
	var x1 := uw.world_w + IsoSlice.STEP * 20.0
	var x := x0
	while x < x1:
		if not is_land(x):
			x += IsoSlice.STEP
			continue
		var a := x
		while x < x1 and is_land(x):
			x += IsoSlice.STEP
		_near_run(a, x, a > x0, x < x1)


func _near_run(a: float, b: float, wet_a: bool, wet_b: bool) -> void:
	var S := IsoSlice.S
	var nx := maxi(1, int(round((b - a) / EDGE)))
	var nz := 10
	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array = []
	var kinds: Array = []
	for j in nz + 1:
		var z := lerpf(IsoSlice.Z_FRONT, STRIP_Z, pow(float(j) / nz, 1.25))
		for i in nx + 1:
			var px := lerpf(a, b, float(i) / nx)
			var lx := px * S
			# the edge over the water wanders in and out as it runs back
			if i == 0 and wet_a:
				lx -= 0.03 + absf(_bumps.get_noise_2d(a, z * 2.2)) * 0.28
			elif i == nx and wet_b:
				lx += 0.03 + absf(_bumps.get_noise_2d(b, z * 2.2)) * 0.28
			pts.append(Vector3(lx, near_y(px, z), z))
			kinds.append(_soft_kind(at(px, -z / _unit)))
	var w := nx + 1
	for j in nz:
		for i in nx:
			var q := [j * w + i, (j + 1) * w + i, (j + 1) * w + i + 1, j * w + i + 1]
			for k in [0, 1, 2, 0, 2, 3]:
				_vert(top, pts[q[k]], kinds[q[k]])
	top.generate_normals()
	_mesh(top, _ground_mat, true)
	# the cut face
	var soil := Color(0.42, 0.31, 0.21)
	var deep := IsoSlice.px(Vector2(0, uw.world_h + 40.0)).y
	var cut := SurfaceTool.new()
	cut.begin(Mesh.PRIMITIVE_TRIANGLES)
	cut.set_smooth_group(-1)   # (flat: the edge at the water would shade a dark wedge into the face)
	for i in nx:
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		_cut_quad(cut, Vector3(lerpf(a, b, float(i) / nx) * S, p0.y, p0.z), Vector3(lerpf(a, b, float(i + 1) / nx) * S, p1.y, p1.z), deep, soil)
	# and the earth under the lip on each wet side, running back
	for side in [[wet_a, 0, a], [wet_b, nx, b]]:
		if not side[0]:
			continue
		var base := float(side[2]) * S
		# (the front of the lip)
		var f: Vector3 = pts[int(side[1])]
		for pr in [[f, 0.02], [Vector3(base, f.y, f.z), 0.0], [Vector3(base, f.y - 0.1, f.z), 0.1]]:
			cut.set_color(soil)
			cut.set_uv(Vector2((pr[0] as Vector3).x, pr[1]))
			cut.add_vertex(pr[0])
		for j in nz:
			var p0: Vector3 = pts[j * w + int(side[1])]
			var p1: Vector3 = pts[(j + 1) * w + int(side[1])]
			var u0 := Vector3(base, p0.y - 0.10, p0.z)
			var u1 := Vector3(base, p1.y - 0.10, p1.z)
			for tri in [[p0, 0.02, p1, 0.02, u1, 0.1], [p0, 0.02, u1, 0.1, u0, 0.1],
					[u0, 0.1, u1, 0.1, Vector3(base, -0.5, p1.z), 0.8], [u0, 0.1, Vector3(base, -0.5, p1.z), 0.8, Vector3(base, -0.5, p0.z), 0.8]]:
				for k in 3:
					cut.set_color(soil)
					cut.set_uv(Vector2((tri[k * 2] as Vector3).z, tri[k * 2 + 1]))
					cut.add_vertex(tri[k * 2])
		_lip(float(side[2]), -1.0 if int(side[1]) == 0 else 1.0)
	cut.generate_normals()
	_mesh(cut, _cut_mat)
	_dress_near(a, b, wet_a, wet_b)


func _cut_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, deep: float, soil: Color) -> void:
	var b0 := Vector3(p0.x, deep, p0.z)
	var b1 := Vector3(p1.x, deep, p1.z)
	for pr in [[p0, 0.0], [p1, 0.0], [b1, p1.y - deep], [p0, 0.0], [b1, p1.y - deep], [b0, p0.y - deep]]:
		st.set_color(soil)
		st.set_uv(Vector2((pr[0] as Vector3).x, pr[1]))
		st.add_vertex(pr[0])


## Grass hanging over the water's edge, and a few roots out of the earth below it.
func _lip(x: float, out: float) -> void:
	var S := IsoSlice.S
	var z := IsoSlice.Z_FRONT
	while z > STRIP_Z:
		var reach := 0.04 + absf(_bumps.get_noise_2d(x, z * 2.2)) * 0.24
		var y := near_y(x, z)
		var p := Vector3(x * S + out * reach, y - 0.02, z)
		var lean := Basis(Vector3.BACK, -out * _rng.randf_range(0.5, 1.5))
		_plant("tuft", Transform3D(lean.scaled(Vector3.ONE * _rng.randf_range(0.45, 0.9)), p), _grass(at(x, -z / _unit)), 0.5)
		if _rng.randf() < 0.4 and z > -2.5:
			var from := Vector3(x * S + out * 0.01, y - _rng.randf_range(0.08, 0.16), z)
			var tip := from + Vector3(out * _rng.randf_range(0.05, 0.14), -_rng.randf_range(0.08, 0.2), _rng.randf_range(-0.08, 0.08))
			var root := sl._stick(self, from, tip, _rng.randf_range(0.006, 0.013), Color(0.36, 0.26, 0.17))
			root.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		z -= _rng.randf_range(0.10, 0.22)


## What grows on the near bank, thick at the cut where you can see it.
func _dress_near(a: float, b: float, wet_a: bool, wet_b: bool) -> void:
	var S := IsoSlice.S
	var area := (b - a) * S * (IsoSlice.Z_FRONT - STRIP_Z)
	for n in int(area * 26.0):
		var px := _rng.randf_range(a, b)
		var k := pow(_rng.randf(), 1.5)
		var z := lerpf(IsoSlice.Z_FRONT - 0.02, STRIP_Z, k)
		var q := at(px, -z / _unit)
		_ground_plant(q, Vector3(px * S, near_y(px, z) - 0.01, z), 1.0, absf(px - uw.angler_x) < 11.0 and z > -0.1 and z < 0.6)
	# stones and driftwood along the water
	for side in [[wet_a, a, 1.0], [wet_b, b, -1.0]]:
		if not side[0]:
			continue
		for n in _rng.randi_range(3, 6):
			var px := float(side[1]) + float(side[2]) * _rng.randf_range(-3.0, 22.0)
			var z := _rng.randf_range(-3.5, 0.5)
			if absf(px - uw.angler_x) < 14.0 and z > -0.5:
				continue
			_rock(Vector3(px * S, near_y(px, z), z), _rng.randf_range(0.05, 0.15))
	if b - a > 60.0 and _rng.randf() < 0.6:
		var px := _rng.randf_range(a + 25.0, b - 25.0)
		_log(Vector3(px * S, near_y(px, -1.2) + 0.05, -1.2), 1.0)
	# the woods behind, full size
	var row := 1
	while row * _unit < -STRIP_Z:
		var x := a
		while x < b:
			var q := at(x + 0.5 / _tiles_per_px, row + 0.5)
			var t := LakeMap.to_tile(q * TILE)
			if _dry(q):
				for tree in iso.trees.sample_tile(t):
					var o: Transform3D = tree[1]
					var tx := x + o.origin.x / _tiles_per_px
					var tz := -(row + o.origin.z) * _unit
					if tx < a + 4.0 and wet_a or tx > b - 4.0 and wet_b or tz > -1.25:
						continue
					if map.path_at(at(tx, -tz / _unit), 0.3) >= 0:
						continue
					_tree(tree[0], Transform3D(o.basis.scaled(Vector3.ONE * DRAWN), Vector3(tx * S, near_y(tx, tz) - 0.02, tz)), tree[2], 0, false)
			x += 1.0 / _tiles_per_px
		row += 1


# ------------------------------------------------------------ the far bank

func _far_z(v_edge: float, past: float) -> float:
	return -_deep(v_edge) - past * ROW_DEPTH


func _far_y(q: Vector2, past: float, size: float) -> float:
	if past <= 0.0:
		return -0.05
	return _land_y(q, 0.05) * lerpf(0.8, 1.0, size) * smoothstep(0.0, 0.7, past) + 0.01


func _build_far() -> void:
	var S := IsoSlice.S
	var n := _edge_v.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array = []
	var kinds: Array = []
	for r in ROWS.size():
		for i in n:
			var x := _col0 + i * COL
			var v := _edge_v[i]
			var past: float = ROWS[r]
			var q := at(x, v + past)
			var wob := _bumps.get_noise_2d(x * 0.05, 40.0) * 0.12 if r == 0 else 0.0
			pts.append(Vector3(x * S, _far_y(q, past, _size(v)), _far_z(v, past) + wob))
			var k := _soft_kind(q)
			if r == 0:
				k = [(pal["path"] as Color).darkened(0.35), Vector3(0.1, 0.2, 0)]   # the wet, bare edge
			kinds.append(k)
	for r in ROWS.size() - 1:
		for i in n - 1:
			var q := [r * n + i, (r + 1) * n + i, (r + 1) * n + i + 1, r * n + i + 1]
			for k in [0, 1, 2, 0, 2, 3]:
				_vert(st, pts[q[k]], kinds[q[k]])
	st.generate_normals()
	_mesh(st, _ground_mat)
	_dress_far()


func _dress_far() -> void:
	var S := IsoSlice.S
	var x := _col0
	var per_tile := 1.0 / _tiles_per_px
	var last := _col0 + (_edge_v.size() - 1) * COL
	# grass, flowers and reeds
	var px := _col0
	while px < last:
		var v := edge_at(px)
		var size := _size(v)
		var land := is_land(px)
		for n in 5:
			var past := _rng.randf_range(0.05, 1.0) if n < 3 else _rng.randf_range(1.0, 4.5)
			var gx := px + _rng.randf_range(-3.0, 3.0)
			var q := at(gx, v + past)
			_ground_plant(q, Vector3(gx * S, _far_y(q, past, size) - 0.01, _far_z(v, past)), maxf(size, 0.5), false)
		if not land:
			var q := at(px, v - 0.4)
			var t := LakeMap.to_tile(q * TILE)
			var wet_cover := map.cover_at_tile(t)
			var stand := _bumps.get_noise_2d(q.x * 0.35, q.y * 0.35)
			if wet_cover == "weeds" or wet_cover == "lily" and stand > -0.1 or map.char_at(LakeMap.to_tile(at(px, v + 0.6) * TILE)) in ["M", "C"] or stand > 0.22:
				for n in 3:
					_reed(Vector3((px + _rng.randf_range(-3, 3)) * S, -0.03, _far_z(v, 0.0) + _rng.randf_range(0.0, 0.28)), size)
			if _rng.randf() < 0.09:
				_rock(Vector3(px * S, 0.0, _far_z(v, 0.0) + 0.05), _rng.randf_range(0.08, 0.17) * size)
			if _rng.randf() < 0.018:
				_log(Vector3(px * S, 0.03, _far_z(v, 0.0) + 0.08), size)
		px += 6.0
	# the trees, as they stand in the overworld
	while x < last:
		var v := edge_at(x + per_tile * 0.5)
		var size := _size(v)
		var t := Vector2i.MAX
		for row in 6:
			var q := at(x + per_tile * 0.5, v + row + 0.5)
			if _dry(q):
				t = LakeMap.to_tile(q * TILE)
			elif t == Vector2i.MAX:
				continue
			# (over water again, behind a point or an island: more of the same woods)
			if map.char_at(t) in [".", ",", "M", "^"] and _rng.randf() < 0.3:
				_thicket(x + _rng.randf() * per_tile, v, row + _rng.randf_range(0.2, 0.9), size)
			for tree in iso.trees.sample_tile(t):
				var o: Transform3D = tree[1]
				var tx := x + o.origin.x * per_tile
				var past := row + 0.25 + o.origin.z
				var tq := at(tx, v + past)
				if map.path_at(tq, 0.25) >= 0:
					continue
				var spot := Vector3(tx * S, _far_y(tq, past, size) - 0.02, _far_z(edge_at(tx), past))
				_tree(tree[0], Transform3D(o.basis.scaled(Vector3.ONE * DRAWN * size), spot), tree[2], 0 if size > 0.6 else 1, false)
		x += per_tile


## Open ground isn't a lawn: a patch of tall dry grass with a stone or a bush in it.
func _thicket(x: float, v: float, past: float, size: float) -> void:
	var S := IsoSlice.S
	var dry: Color = (pal["reed"][0] as Color).lerp(pal["hill"], _rng.randf())
	for n in _rng.randi_range(7, 14):
		var gx := x + _rng.randfn(0.0, 11.0)
		var gp := maxf(0.1, past + _rng.randfn(0.0, 0.25))
		var q := at(gx, v + gp)
		if map.path_at(q, 0.2) >= 0:
			continue
		_plant("tuft", _stand(Vector3(gx * S, _far_y(q, gp, size) - 0.01, _far_z(edge_at(gx), gp)), maxf(size, 0.5) * _rng.randf_range(1.0, 1.9)), dry.darkened(_rng.randf() * 0.2), 1.0)
	var q := at(x, v + past)
	if map.path_at(q, 0.3) >= 0:
		return
	var p := Vector3(x * S, _far_y(q, past, size), _far_z(edge_at(x), past))
	var r := _rng.randf()
	if r < 0.4:
		_rock(p, _rng.randf_range(0.08, 0.2) * size)
	elif r < 0.85:
		var s := DRAWN * size * _rng.randf_range(0.7, 1.15)
		_tree("Shrub_wood" if float(pal["snow"]) > 0.5 else "Shrub_full", _stand(p, s), iso.trees.leaf_now("shrub", _rng), 0 if size > 0.6 else 1, false)


## Past everything, a line of woods gone pale with distance.
func _build_treeline() -> void:
	var S := IsoSlice.S
	var x := _col0 - 30.0
	var last := _col0 + _edge_v.size() * COL + 30.0
	var winter := float(pal["snow"]) > 0.5
	var woods: Array = []
	# a mix of what grows around the pond
	for k in 400:
		if woods.size() >= 40:
			break
		for tree in iso.trees.sample_tile(Vector2i(_rng.randi() % map.width, _rng.randi() % map.height)):
			if not String(tree[0]).begins_with("Shrub"):
				woods.append(tree)
	if woods.is_empty():
		return
	while x < last:
		var tree: Array = woods[_rng.randi() % woods.size()]
		var s := _rng.randf_range(0.27, 0.39) * (0.9 if winter else 1.0)
		var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s * 1.15, s, s * 1.15))
		var roll := _bumps.get_noise_1d(x * 0.02) * 0.2
		_tree(tree[0], Transform3D(b, Vector3(x * S, -0.42 + roll, -10.6 - _rng.randf() * 0.8)), tree[2], 1, true)
		x += _rng.randf_range(7.0, 15.0)


# ------------------------------------------------------------ water and sky

func _build_water() -> void:
	var S := IsoSlice.S
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := -IsoSlice.STEP * 20.0
	var last := uw.world_w + IsoSlice.STEP * 20.0
	while x < last:
		var x2 := x + IsoSlice.STEP
		if not is_land(x) or not is_land(x2):
			var cols := []
			for px in [x, x2]:
				var zb := -_deep(edge_at(px))
				var d := clampf(uw.depth_at_x(px) / 7.5, 0.0, 1.0)
				cols.append([[IsoSlice.Z_FRONT, Color(d, 0, 0)], [zb * 0.45, Color(d, 0, 0)], [zb + 0.35, Color(d * 0.5, 0, 0.75)], [zb - 0.15, Color(0, 1, 1)]])
			for k in 3:
				var a: Array = cols[0][k]
				var b: Array = cols[1][k]
				var c: Array = cols[1][k + 1]
				var d2: Array = cols[0][k + 1]
				for pr in [[x, a], [x2, b], [x2, c], [x, a], [x2, c], [x, d2]]:
					st.set_color(pr[1][1])
					st.set_normal(Vector3.UP)
					st.add_vertex(Vector3(pr[0] * S, IsoSlice.ICE_TOP if uw.ice else 0.0, minf(pr[1][0], IsoSlice.ICE_CUT) if uw.ice else pr[1][0]))
		x = x2
	_mesh(st, _water_mat)


func _build_sky() -> void:
	var old := sl.camera.get_node_or_null("Sky")
	if old:
		_sky_mat = (old as MeshInstance3D).material_override
		return
	var mi := MeshInstance3D.new()
	mi.name = "Sky"
	var qm := QuadMesh.new()
	var h := UnderwaterView.H * IsoSlice.S
	qm.size = Vector2(h * UnderwaterView.W / UnderwaterView.H, h)
	mi.mesh = qm
	mi.position.z = -38.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://assets/shaders/slice_sky.gdshader")
	mi.material_override = _sky_mat
	sl.camera.add_child(mi)


## Each frame: the hour and the weather on the water, the sky and the far woods.
func tick(view_size: float) -> void:
	# after dark: moonlight enough to tell the banks from the water (IsoWorld sets the ambient
	# light back every frame, so this only lasts while the side view shows)
	var night := 1.0 - WorldClock.daylight()
	iso.env.ambient_light_energy = 0.5 + IsoWorld.LAMP_AMBIENT_LIFT * iso.lamp + NIGHT_LIFT * night
	var sky: Color = iso.env.background_color.lerp(Color(0.13, 0.17, 0.30), 0.75 * night)
	var light := clampf(iso.sun.light_energy, 0.0, 1.0)
	_water_mat.set_shader_parameter("sky", light)
	_water_mat.set_shader_parameter("sky_tint", sky)
	_sky_mat.set_shader_parameter("sky", sky)
	_sky_mat.set_shader_parameter("glow", sky.lerp(Color(1, 1, 1), 0.65).lerp(iso.sun.light_color, 0.3) * lerpf(0.35, 1.0, light))
	_sky_mat.set_shader_parameter("light", light)
	_sky_mat.set_shader_parameter("pan", uw.cam_x * 0.0012)
	var cover: float = {&"overcast": 0.95, &"rain": 1.0, &"foggy": 0.9, &"cold_front": 0.1}.get(WorldClock.weather, 0.35)
	_sky_mat.set_shader_parameter("cover", cover)
	(sl.camera.get_node("Sky") as Node3D).scale = Vector3.ONE * (view_size / (UnderwaterView.H * IsoSlice.S))
	var foggy := WorldClock.weather == &"foggy"
	_far_mat.set_shader_parameter("haze", 0.8 if foggy else 0.4)
	var grey := sky.get_luminance()
	var hz := sky.lerp(Color(grey, grey, grey), 0.45).lerp(Color(1, 1, 1), 0.3 * light).srgb_to_linear()
	_far_mat.set_shader_parameter("haze_color", Vector3(hz.r, hz.g, hz.b))
	_tree_mat.set_shader_parameter("haze", 0.35 if foggy else 0.0)
	_tree_mat.set_shader_parameter("haze_color", Vector3(hz.r, hz.g, hz.b))


# ------------------------------------------------------------ what stands there

## Where a map point behind the cast line is drawn: [spot, size], or [] if out of view.
func _place(q: Vector2) -> Array:
	var rel := q - uw._origin / TILE
	var x := uw.start_x + rel.dot(_line) / _tiles_per_px
	var v := rel.dot(_back)
	if x < _col0 - 40.0 or x > _col0 + _edge_v.size() * COL + 40.0 or v < 0.9:
		return []
	var S := IsoSlice.S
	if is_land(clampf(x, 0.0, uw.world_w)) and v * _unit < -STRIP_Z:
		var z := -v * _unit
		return [Vector3(x * S, near_y(x, z), z), 1.0]
	var edge := edge_at(x)
	var size := _size(edge)
	if v < edge:
		return [Vector3(x * S, 0.0, -_deep(v)), _size(v)]
	var past := v - edge
	if past > 6.5:
		return []
	return [Vector3(x * S, _far_y(q, past, size), _far_z(edge, past)), size]


func _turn() -> Basis:
	return Basis(Vector3(_line.x, 0, -_back.x), Vector3.UP, Vector3(_line.y, 0, -_back.y))


## Copies of the overworld's buildings and landmarks that fall in view.
func _copy_landmarks() -> void:
	var turn := _turn()
	# the shop is loose parts in the overworld: place them together
	var shop := iso.shop_rect.grow(0.7)
	var shop_at: Array = _place(iso.shop_rect.get_center()) if iso.shop_rect.size.x > 0.0 else []
	for parent in [iso, iso.landmarks, iso.content, iso.home, iso.story_props]:
		for c in parent.get_children():
			if not c is Node3D or c is MultiMeshInstance3D or c is Camera3D or c is Light3D or not (c as Node3D).visible:
				continue
			if c == iso.boat_model or c == iso.player_model or c.get_script() != null:
				continue
			var n := c as Node3D
			if n.position == Vector3.ZERO:
				continue    # (meshes built in place: terrain, water, roads)
			var p2 := Vector2(n.position.x, n.position.z)
			var spot: Array
			var off := Vector3.ZERO
			if shop.has_point(p2) and not shop_at.is_empty():
				spot = shop_at
				off = n.position - Vector3(iso.shop_rect.get_center().x, IsoWorld.H_GRASS, iso.shop_rect.get_center().y)
			else:
				spot = _place(p2)
				if not spot.is_empty():
					off.y = n.position.y - maxf(iso.ground_h(p2.x, p2.y), 0.0)
			if spot.is_empty():
				continue
			var s: float = spot[1] * DRAWN
			var d := n.duplicate(0) as Node3D
			for l in d.find_children("*", "Light3D", true, false):
				l.free()
			add_child(d)
			d.transform = Transform3D(turn.scaled(Vector3.ONE * s) * n.basis, (spot[0] as Vector3) + turn * off * s)


## The dock's planks and posts, where it stands behind the line.
func _build_dock() -> void:
	if not _has_dock:
		return
	var turn := _turn()
	var seen := {}
	var x := 0.0
	while x < uw.world_w:
		var v := 1.0
		var to := edge_at(x) + 1.0
		while v < to:
			var t := LakeMap.to_tile(at(x, v) * TILE)
			v += 0.4
			if seen.has(t) or map.char_at(t) != "D":
				continue
			seen[t] = true
			var spot := _place(Vector2(t) + Vector2(0.5, 0.5))
			if spot.is_empty():
				continue
			var s: float = spot[1] * DRAWN
			var root := Node3D.new()
			add_child(root)
			root.transform = Transform3D(turn.scaled(Vector3.ONE * s), Vector3((spot[0] as Vector3).x, 0.0, (spot[0] as Vector3).z))
			var along_y := map.char_at(t + Vector2i(0, 1)) == "D" or map.char_at(t + Vector2i(0, -1)) == "D"
			for k in 3:
				var o := -0.33 + k * 0.33
				var size := Vector3(0.3, 0.07, 1.02) if along_y else Vector3(1.02, 0.07, 0.3)
				iso._box(root, size, Vector3(o, IsoWorld.DOCK_H, 0) if along_y else Vector3(0, IsoWorld.DOCK_H, o), IsoWorld.C_PLANK.lightened(_rng.randf_range(0.0, 0.08)))
			for c in [Vector3(-0.42, -0.1, -0.42), Vector3(0.42, -0.1, 0.42)]:
				sl._cyl(root, 0.05, 0.9, c, IsoWorld.C_POST)
		x += 10.0


# ------------------------------------------------------------ plants, stones, logs

func _grass(q: Vector2) -> Color:
	var c: Color = _kind(q)[0]
	if c == pal["sand"]:
		c = pal["hill"]
	var g := c.lerp(pal["grass2"], _rng.randf() * 0.5)
	if float(pal["snow"]) > 0.5:
		g = (pal["reed"][_rng.randi() % 2] as Color).lerp(pal["grass"], _rng.randf() * 0.4)   # dead stalks through the snow
	return g.darkened(_rng.randf() * 0.16)


## One plant that suits the ground at a map point.
func _ground_plant(q: Vector2, p: Vector3, size: float, short: bool) -> void:
	var t := LakeMap.to_tile(q * TILE)
	var ch := map.char_at(t)
	var path := map.path_at(q, 0.1) >= 0
	if path or ch in ["=", "R", "Z", "U", "p", "H", "W", "O", "X"]:
		if not path or _rng.randf() > 0.06:
			return
	var snowy := float(pal["snow"]) > 0.5
	var r := _rng.randf()
	if ch == "m":
		if r < 0.12:
			_rock(p, _rng.randf_range(0.02, 0.05) * size)   # (bare mud, a few stones)
		return
	if ch in ["s", "K", "@"]:
		if r < 0.2:
			_plant("tuft", _stand(p, size * _rng.randf_range(0.6, 1.1)), _grass(q), 1.0)
		elif r < 0.3:
			_rock(p, _rng.randf_range(0.025, 0.06) * size)
		return
	if snowy and r > 0.35:
		return
	if ch in ["T", "C"] and not short and r < 0.22 and not snowy:
		_plant("fern", _stand(p, size * _rng.randf_range(0.7, 1.15)), iso.content._season_green().darkened(_rng.randf() * 0.2), 0.3)
		return
	if ch in ["T", "C"] and r < 0.5:
		return      # (leaf litter shows)
	if r > 0.94 and float(pal["bloom_amount"]) > 0.0 and not short:
		var s := size * _rng.randf_range(0.8, 1.2)
		_plant("stem", _stand(p, s), pal["grass"], 1.0)
		_plant("bloom", _stand(p, s), pal["bloom"], 1.0)
		return
	var tall := 0.45 if short else _rng.randf_range(0.55, 1.0)
	if ch == "M" and not short:
		tall *= 1.5
	_plant("tuft", _stand(p, size * tall), _grass(q), 1.0)


func _stand(p: Vector3, s: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p)


func _reed(p: Vector3, size: float) -> void:
	var s := size * _rng.randf_range(0.75, 1.2)
	var x := _stand(p, s)
	var col: Color = pal["reed"][_rng.randi() % 2]
	_plant("reed", x, col.darkened(_rng.randf() * 0.15), 1.0)
	if WorldClock.season != 0 and _rng.randf() < 0.45:
		_plant("cattail", x, Color(0.35, 0.22, 0.12), 1.0)


func _rock(p: Vector3, r: float) -> void:
	var c := SeasonLook.snowed(pal, Color(0.46, 0.45, 0.42).lightened(_rng.randf() * 0.18).darkened(_rng.randf() * 0.15), 0.5)
	var b := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3))
	_plant("rock", Transform3D(b.scaled(Vector3(r * _rng.randf_range(1.0, 1.5), r * 0.8, r)), p + Vector3(0, r * 0.2, 0)), c, 0.0)


func _log(p: Vector3, size: float) -> void:
	var yaw := _rng.randf_range(-0.5, 0.5)
	var half := Vector3(cos(yaw), _rng.randf_range(-0.04, 0.08), sin(yaw)) * 0.55 * size
	var bark := SeasonLook.snowed(pal, Color(0.36, 0.28, 0.2), 0.4)
	for m in [sl._stick(self, p - half, p + half, 0.06 * size, bark), sl._stick(self, p + half * 0.3, p + half * 0.5 + Vector3(0.05, 0.16, 0.05) * size, 0.015 * size, bark)]:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _plant(mesh: String, x: Transform3D, col: Color, sway: float) -> void:
	if not _plants.has(mesh):
		_plants[mesh] = [[], [], []]
	_plants[mesh][0].append(x)
	_plants[mesh][1].append(col)
	_plants[mesh][2].append(sway)


func _tree(key: String, x: Transform3D, leaf: Color, level: int, hazy: bool) -> void:
	var k := [key, level, hazy]
	if not _trees.has(k):
		_trees[k] = [[], []]
	_trees[k][0].append(x)
	_trees[k][1].append(leaf)


func _spawn_plants() -> void:
	for name in _plants:
		var b: Array = _plants[name]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _plant_mesh(name)
		mm.instance_count = b[0].size()
		for i in b[0].size():
			mm.set_instance_transform(i, b[0][i])
			mm.set_instance_color(i, b[1][i])
			mm.set_instance_custom_data(i, Color(b[2][i], 0, 0, 0))
		_batch(mm, _plant_mat)
	_plants.clear()


func _spawn_trees() -> void:
	for k in _trees:
		var b: Array = _trees[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true          # see IsoTrees._spawn
		mm.use_custom_data = true
		mm.mesh = iso.trees.mesh(k[0], k[1])
		mm.instance_count = b[0].size()
		for i in b[0].size():
			mm.set_instance_transform(i, b[0][i])
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, b[1][i])
		_batch(mm, _far_mat if k[2] else _tree_mat)
	_trees.clear()


## (No shadows: seen side-on and close together, plants would bury each other in them.)
func _batch(mm: MultiMesh, mat: Material) -> void:
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ------------------------------------------------------------ small meshes

static func _plant_mesh(name: String) -> Mesh:
	if _meshes.has(name):
		return _meshes[name]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match name:
		"tuft":
			for k in 9:
				var a := TAU * k / 9.0 + 0.4 * (k % 3)
				_blade(st, Vector3(cos(a), 0, sin(a)), 0.07 + 0.035 * (k % 3), 0.15 + 0.045 * ((k * 5) % 4), 0.014)
		"reed":
			for k in 5:
				var a := TAU * k / 5.0 + 0.7
				_blade(st, Vector3(cos(a), 0, sin(a)), 0.04 + 0.05 * (k % 3), 0.42 + 0.09 * ((k * 3) % 4), 0.013)
		"stem":
			_blade(st, Vector3(1, 0, 0), 0.02, 0.2, 0.006)
			_blade(st, Vector3(-0.4, 0, 0.9), 0.06, 0.11, 0.012)
		"fern":
			for k in 7:
				var a := TAU * k / 7.0 + 0.3
				_blade(st, Vector3(cos(a), 0, sin(a)), 0.24, 0.13, 0.04, 0.5)
		"bloom":
			_ball(st, Vector3(0.02, 0.205, 0), Vector3(0.026, 0.018, 0.026), 5)
		"cattail":
			_ball(st, Vector3(0.03, 0.6, 0.0), Vector3(0.018, 0.065, 0.018), 5)
		"rock":
			_ball(st, Vector3.ZERO, Vector3.ONE, 7)
	st.generate_normals()
	_meshes[name] = st.commit()
	return _meshes[name]


## A bent blade: dark at the root, light at the tip. `arch` drops the tip again (ferns).
static func _blade(st: SurfaceTool, d: Vector3, reach: float, h: float, w: float, arch := 0.0) -> void:
	var side := Vector3(-d.z, 0, d.x) * w
	var mid := d * reach * 0.4 + Vector3(0, h * (0.62 + arch * 0.6), 0)
	var tip := d * reach + Vector3(0, h * (1.0 - arch), 0)
	for v in [[-side, 0.55], [side, 0.55], [mid + side * 0.8, 0.9], [-side, 0.55], [mid + side * 0.8, 0.9], [mid - side * 0.8, 0.9], [mid - side * 0.8, 0.9], [mid + side * 0.8, 0.9], [tip, 1.12]]:
		st.set_color(Color(v[1], v[1], v[1]))
		st.add_vertex(v[0])


## A lumpy low-poly ball.
static func _ball(st: SurfaceTool, c: Vector3, r: Vector3, segs: int) -> void:
	st.set_smooth_group(0xFFFFFFFF)
	var rings := 4
	var p := func(i: int, j: int) -> Vector3:
		var a := TAU * (i % segs) / segs
		var b := PI * j / rings
		var lump := 1.0 + 0.14 * sin(float((i % segs) * 7 + j * 13))
		if j == 0 or j == rings:
			lump = 1.0
		return c + Vector3(cos(a) * sin(b), cos(b), sin(a) * sin(b)) * r * lump
	for j in rings:
		for i in segs:
			var shade := 1.08 - 0.12 * j
			st.set_color(Color(shade, shade, shade))
			for v in [p.call(i, j), p.call(i + 1, j), p.call(i + 1, j + 1), p.call(i, j), p.call(i + 1, j + 1), p.call(i, j + 1)]:
				st.add_vertex(v)
