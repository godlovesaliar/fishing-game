class_name IsoWorld
extends Node3D
## Prototype isometric 3D view of the lake. It renders the same map and
## mirrors the same angler and boat that the 2D overworld simulates, so the
## two looks can be compared with one key. 1 map tile = 1 meter-ish unit here.

const H_GRASS := 0.30
const H_PATH := 0.27
const H_SAND := 0.13
const H_RAMP := 0.04
const H_MUD := 0.07            # bare lakebed, when the lake's let down
const SHORE_H := -0.09
const BED_SCALE := 0.2
const DOCK_H := 0.36
const BRIDGE_H := 0.2        # plank footbridge, low over the water
const ROAD_MIN_H := 0.22      # roads stay this high where they cross water (culvert, dam)
const H_HILL := 0.65          # hillside below the road
const H_UP := 1.05            # hilltop, the road's level where the pond sits below it
const MARGIN := 10   # tiles of woods drawn past the map edge so the camera never sees the void

const C_GRASS := Color(0.36, 0.56, 0.21)    # summer; the world itself uses SeasonLook colors
const C_GRASS2 := Color(0.43, 0.61, 0.24)
const C_SAND := Color(0.74, 0.66, 0.49)
const C_PATH := Color(0.56, 0.44, 0.30)
const C_RAMP := Color(0.55, 0.55, 0.52)
const C_BED := Color(0.50, 0.46, 0.35)
const C_MUD := Color(0.36, 0.3, 0.22)
const C_BED_DEEP := Color(0.20, 0.23, 0.20)
const C_PLANK := Color(0.55, 0.40, 0.27)
const C_POST := Color(0.32, 0.23, 0.16)

var map: LakeMap
var ow: Overworld
var camera: Camera3D
var sun: DirectionalLight3D
var env: Environment
var world_env: WorldEnvironment
var player_model: Angler
var _last_state := -1
var boat_model: Node3D
var rod_mesh: MeshInstance3D
var lines: ImmediateMesh
var ripples: ImmediateMesh
var _occ_mat: ShaderMaterial
var night_lights: Array[Light3D] = []
var lamp := 0.0   # headlamp strength now, 0 to 1
## How much the headlamp lifts the night ambient (0.5 normally)
const LAMP_AMBIENT_LIFT := 0.4
var night_glows: Array[StandardMaterial3D] = []
var water_mat: ShaderMaterial
var zoom := 12.0
## Resting on the log by the fire: how far into the seat (0..1), what the hands do there,
## and the camera easing in (until you zoom yourself).
var _rest_w := 0.0
var _rest: RestPose
var _eat: EatPose           # something to eat or drink in hand (Camp.held)
var _rest_zoom := -1.0
var _rest_own := false   # you zoomed while sitting: the camera is yours till you get up
const REST_ZOOM := 6.5
const LOG_TOP := 0.12           # the log's height (HomeProps._ring)
const LOG_KNEES := 0.64         # knees up, clear of the ring's stones
const ZOOM_MIN := 2.5          # close enough to see the angler's clothes
const ZOOM_MAX := 22.0
var _corner_h: PackedFloat32Array
var _corner_wet: PackedByteArray
var _corner_p: PackedVector3Array   # where each corner of the ground mesh really is, margin included
var pool_levels := {}        # vernal pool center -> height of its water (before paths are humped over it)
var _tile_tri: PackedInt32Array     # the two triangles drawn for each tile, as six indices into _corner_p
var _map_key := ""   # this lake's layout, for what Loading.cache keeps between reloads
const PATH_LIFT := 0.01      # how far a path lies over the ground it's draped on
const PATH_LIFT_STEP := 0.0008   # and each later path a hair more, so crossings don't flicker
const PATH_MIN_H := 0.06     # the ground under a foot path stays this far out of the water
const ROAD_LIFT := 0.05
const JITTER := 0.32         # how far tile corners wander, so the ground never reads as a grid
var _rng := RandomNumberGenerator.new()
var _cam_target := Vector3.ZERO
var _t := 0.0
var pal: Dictionary = SeasonLook.palette(1)   # this season's colors (season_look.gd)
var fog_fx: WeatherFog
var trees: IsoTrees
var content: PondContent
var home: HomeProps
var lines_mesh: MeshInstance3D   # the roads and paths
## Bridge decks: where a road crosses a long stretch of water it runs level from bank to
## bank (the 'Gwam's Route 25) instead of dropping to ROAD_MIN_H. [a, b, ha, hb, half] per
## piece, heights without ROAD_LIFT. Short crossings (culverts) keep ROAD_MIN_H.
var _decks: Array = []
const DECK_MIN_SPAN := 2.5
var story_props: StoryProps
var truck_props: TruckProps
var landmarks: Landmarks
## The bait shop's box (x,z of the low corner, width, depth), front wall z and door x,
## and its wall / roof materials: story mode wears it down and fixes it up.
var shop_rect := Rect2()
var anglers: OtherAnglers
var shop_front_z := 0.0
var shop_door_x := 0.0
var shop_wall_mat: StandardMaterial3D
var shop_roof_mat: StandardMaterial3D
var shop_roof := Vector4.ZERO   # the shop's front slope: eave z, eave y, ridge z, ridge y (y above the ground)

## yaw 45°, pitch 30° (2:1 dimetric). Far enough back that, zoomed all the way out, the
## bottom edge of the orthographic view still starts above the ground and trees.
const CAM_OFFSET := Vector3(20.0, 16.33, 20.0)
## A point the camera looks at instead of the angler (the story's flyovers); INF: off.
var cam_override := Vector3.INF
var yaw := 0.0   # camera turned around the angler (radians); 0 is the classic view


func build(overworld: Overworld) -> void:
	ow = overworld
	map = overworld.map
	_rng.seed = 4242
	pal = SeasonLook.palette(WorldClock.season)
	_build_env()
	await _compute_corners()
	map.ground = ground_h   # (how far you can wade and the truck can ford)
	await Loading.step(0.25)
	await _build_terrain()
	await Loading.step(0.34)
	_build_water()
	await Loading.step(0.36)
	var n0 := get_child_count()
	await _build_trees()
	_occlude_children(n0)
	await Loading.step(0.50)
	_build_cover()
	_build_dock()
	await Loading.step(0.53)
	n0 = get_child_count()
	_build_shop()
	_occlude_children(n0)
	_build_roadside()
	await Loading.step(0.55)
	n0 = get_child_count()
	await _build_props()
	_occlude_children(n0)
	await Loading.step(0.56)
	await _build_lines()
	await Loading.step(0.70)
	content = PondContent.new()   # trails' props, jeeps, dam spillway, vernal pools, junk, shore plants
	add_child(content)
	await content.build(self)
	await Loading.step(0.80)
	home = HomeProps.new()   # the home base loop: pickups, stumps, dumpster, fire rings, your camp and home
	LookMask.tag(home)
	add_child(home)
	HomeBase.tree_near = func(at: Vector2, reach: float) -> Vector2: return trees.nearest_tree(at, reach)
	HomeBase.tree_fell = func(at: Vector2) -> void: trees.fell([at])
	HomeBase.tree_on = func(t: Vector2i) -> bool: return trees.standing_on(t)
	HomeBase.trees_clear = func(tiles: Array) -> void: trees.clear_tiles(tiles)
	home.build(self)
	HomeBase.water_changed.connect(refresh_water)
	await Loading.step(0.81)
	n0 = get_child_count()
	landmarks = Landmarks.new()   # east side: foundations, field trailer, survey stakes, rookery, boardwalk, wetland, plane
	LookMask.tag(landmarks)   # (these stay crisp in the Hybrid look, see look_mask.gd)
	add_child(landmarks)
	landmarks.build(self)
	anglers = OtherAnglers.new()   # other anglers (not at Turner): the local, the boats
	LookMask.tag(anglers)
	add_child(anglers)
	anglers.build(self)
	_occlude_children(n0)
	story_props = StoryProps.new()   # story mode: the dam jam, the barrel, the shop's wear
	LookMask.tag(story_props)
	add_child(story_props)
	story_props.build(self)
	truck_props = TruckProps.new()   # story mode: the old truck (in the woods, then wherever it's parked)
	LookMask.tag(truck_props)
	add_child(truck_props)
	truck_props.build(self)
	var cart_props := CartProps.new()   # story mode: the hand cart, parked or pushed
	add_child(cart_props)
	cart_props.build(self)
	var route_props := RouteProps.new()   # a drive between lakes: town signs and the trip's stands
	LookMask.tag(route_props)
	add_child(route_props)
	route_props.build(self)
	boat_model = _make_boat()
	add_child(boat_model)
	await Loading.step(0.83)
	player_model = Angler.new()
	add_child(player_model)
	await Loading.step(0.92)
	var lm := MeshInstance3D.new()
	lines = ImmediateMesh.new()
	lm.mesh = lines
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.vertex_color_use_as_albedo = true
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmat.no_depth_test = true
	lmat.render_priority = 11   # after the transparent water, or the water washes the aim out
	lm.material_override = lmat
	lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lm)
	# fish rings sit on the water and respect depth, so roads and banks cover them
	var rm := MeshInstance3D.new()
	ripples = ImmediateMesh.new()
	rm.mesh = ripples
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.vertex_color_use_as_albedo = true
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.render_priority = 10   # after the (transparent) water surface
	rm.material_override = rmat
	rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rm)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	camera.cull_mask = 0xFFFFF & ~(Angler.LAYER | Angler.OCCLUDER)   # the angler is drawn by the unfiltered pass
	camera.near = 0.1
	camera.far = 160.0
	add_child(camera)
	_cam_target = to3(ow.player.position)
	_place_camera(1.0)
	fog_fx = WeatherFog.new()
	add_child(fog_fx)
	fog_fx.setup(self, map)


func set_active(on: bool) -> void:
	visible = on
	if camera:
		camera.current = on


# ------------------------------------------------------------ coordinates

static func to3(p: Vector2, y: float = 0.0) -> Vector3:
	return Vector3(p.x / LakeMap.TILE, y, p.y / LakeMap.TILE)


static func to_px(v: Vector3) -> Vector2:
	return Vector2(v.x * LakeMap.TILE, v.z * LakeMap.TILE)


## Mouse position projected onto the water plane, in map pixels (for aiming).
func mouse_ground_px() -> Vector2:
	var mp := get_viewport().get_mouse_position()
	var o := camera.project_ray_origin(mp)
	var d := camera.project_ray_normal(mp)
	if absf(d.y) < 0.0001:
		return ow.player.position
	var t := -o.y / d.y
	return to_px(o + d * t)


func _wet(t: Vector2i) -> bool:
	return map.is_water(t) or map.char_at(t) == "D"


func _land_h(c: String) -> float:
	match c:
		"s", "@":
			return H_SAND
		"m":
			return H_MUD
		"p":
			return H_PATH
		"R":
			return H_RAMP
		"=", "Z":
			return H_PATH
		"M":
			return H_SAND
		"^":
			return H_HILL
		"u", "X":
			return H_UP
	return H_GRASS


## Land height of a tile; a road running past the hilltop sits up at hilltop level.
func _tile_land_h(t: Vector2i) -> float:
	var c := map.char_at(t)
	if c == "=":
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if map.char_at(t + Vector2i(dx, dy)) in ["u", "X"]:
					return H_UP
	return _land_h(c)


func _map_id() -> String:
	if _prefetch_data:
		return String(_prefetch_data.id)
	return String(ow.map_data.id) if ow and ow.map_data else ""


var _prefetch_data: MapData = null

## Works out another lake's ground, terrain, woods, houses, roads and shore plants ahead of time (while you
## drive toward it), a little each frame, into Loading.cache, so its load finds them
## ready. This IsoWorld is never in the tree; Loading frees it after.
func prefetch(data: MapData) -> void:
	_prefetch_data = data
	map = LakeMap.new()
	map.load_from(data.layout_path, Story.lake_state(data.id), Story.lake_ice(data.id))
	await HomeBase.prefetch(map)   # (its stones and island ring)
	if Loading.prefetch_stopped():
		return
	_rng.seed = 4242
	pal = SeasonLook.palette(WorldClock.season)
	await _compute_corners()
	if Loading.prefetch_stopped():
		return
	await _build_terrain()
	if Loading.prefetch_stopped():
		return
	trees = IsoTrees.new()
	add_child(trees)
	await trees.prefetch(self)
	if Loading.prefetch_stopped():
		return
	await _build_props()   # (the houses: kept as copies)
	if Loading.prefetch_stopped():
		return
	await _build_lines()
	if Loading.prefetch_stopped():
		return
	var plants := PondContent.new()
	add_child(plants)
	await plants.prefetch(self)


func _compute_corners() -> void:
	# the same lake again (a new season, the main menu, back off the bus): the ground's
	# shape only depends on the map, so it's kept from last time (Loading.cache)
	_map_key = "%s:%d" % [_map_id(), hash([map.chars, map.depth, map.lines, map.spots])]
	var kept: Dictionary = Loading.kept("corners:" + _map_id())
	if kept.get("key", "") == _map_key:
		_corner_h = kept.h.duplicate()
		_corner_wet = kept.wet.duplicate()
		_corner_p = kept.p.duplicate()
		_tile_tri = kept.tri.duplicate()
		pool_levels = kept.pools.duplicate()
		return
	var w := map.width + 1
	_corner_h.resize(w * (map.height + 1))
	_corner_wet.resize(w * (map.height + 1))
	for cy in map.height + 1:
		if cy % Loading.every(16) == 0:
			await Loading.breathe()
		for cx in map.width + 1:
			if cx % Loading.every(1 << 20, 128) == 127:
				await Loading.breathe()
			var wet := 0
			var depth_sum := 0.0
			var land_sum := 0.0
			var land_n := 0
			for t in [Vector2i(cx - 1, cy - 1), Vector2i(cx, cy - 1), Vector2i(cx - 1, cy), Vector2i(cx, cy)]:
				if _wet(t):
					wet += 1
					depth_sum += minf(map.depth_at_tile(t), LakeMap.DRAWN_M)
				else:
					land_sum += _tile_land_h(t)
					land_n += 1
			var h := 0.0
			if wet == 4:
				h = -maxf(0.15, depth_sum / 4.0 * BED_SCALE)
			elif wet > 0:
				h = SHORE_H
			else:
				h = land_sum / land_n
			_corner_h[cy * w + cx] = h
			_corner_wet[cy * w + cx] = wet
	await _smooth_corners()
	await _place_corners()
	await Loading.breathe()
	await _bank_paths()
	Loading.keep_put("corners:" + _map_id(), {"key": _map_key, "h": _corner_h.duplicate(), "wet": _corner_wet.duplicate(),
			"p": _corner_p.duplicate(), "tri": _tile_tri.duplicate(), "pools": pool_levels.duplicate()})


## Softens the tile steps into graded banks and gentle rises: a few blur passes, keeping
## open water below the surface and dry land above it so the shoreline stays put.
func _smooth_corners() -> void:
	var w := map.width + 1
	var hgt := map.height + 1
	for pass_i in 4:
		var src := _corner_h.duplicate()
		for cy in hgt:
			if cy % Loading.every(24) == 0:
				await Loading.breathe()
			for cx in w:
				if cx % Loading.every(1 << 20, 192) == 191:
					await Loading.breathe()
				var sum := 0.0
				var n := 0.0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var k := 2.0 if dx == 0 and dy == 0 else 1.0
						sum += src[clampi(cy + dy, 0, hgt - 1) * w + clampi(cx + dx, 0, w - 1)] * k
						n += k
				var i := cy * w + cx
				var hh := lerpf(src[i], sum / n, 0.7)
				if _corner_wet[i] == 4:
					hh = minf(hh, -0.06)
				elif _corner_wet[i] == 0:
					hh = maxf(hh, 0.04)
				_corner_h[i] = hh


func corner_h(cx: int, cy: int) -> float:
	cx = clampi(cx, 0, map.width)
	cy = clampi(cy, 0, map.height)
	return _corner_h[cy * (map.width + 1) + cx]


func _place_corners() -> void:
	var w := map.width + MARGIN * 2 + 1
	_corner_p.resize(w * (map.height + MARGIN * 2 + 1))
	for cy in range(-MARGIN, map.height + MARGIN + 1):
		if cy % Loading.every(32) == 0:
			await Loading.breathe()
		for cx in range(-MARGIN, map.width + MARGIN + 1):
			_corner_p[_corner_i(cx, cy)] = _jittered(cx, cy)
	_tile_tri.resize((w - 1) * (map.height + MARGIN * 2) * 6)
	var k := 0
	for y in range(-MARGIN, map.height + MARGIN):
		if y % Loading.every(32) == 0:
			await Loading.breathe()
		for x in range(-MARGIN, map.width + MARGIN):
			var a := _corner_i(x, y)
			var b := a + 1
			var d := a + w
			var c := d + 1
			var bd := hash(Vector2i(x, y)) & 1 == 1   # cut from b to d, or from a to c
			# (a corner nudged past the diagonal would fold the tile over: cut it the other way)
			if bd and (_tri_area(a, d, b) >= 0.0 or _tri_area(b, d, c) >= 0.0):
				bd = false
			elif not bd and (_tri_area(a, c, b) >= 0.0 or _tri_area(a, d, c) >= 0.0):
				bd = true
			for i in ([a, d, b, b, d, c] if bd else [a, c, b, a, d, c]):
				_tile_tri[k] = i
				k += 1


func _corner_i(cx: int, cy: int) -> int:
	return (cy + MARGIN) * (map.width + MARGIN * 2 + 1) + cx + MARGIN


## How high the ground stands round a vernal pool, which is where its water sits.
func _pool_level(c: Vector2, r: float) -> float:
	var h := ground_h(c.x, c.y)
	for k in range(1, 9):
		var q := c + Vector2(r * 0.8, 0).rotated(TAU * k / 9.0)
		h = maxf(h, ground_h(q.x, q.y))
	return h


## Where a foot path hugs the shore the bank under it is lifted clear of the water, and
## where it crosses a vernal pool it runs on a low hump, so it never goes under.
func _bank_paths() -> void:
	for sp in map.spots:
		if sp.kind == "vernal":
			pool_levels[sp.pos] = _pool_level(sp.pos, sp.args[0])
	for ln in map.lines:
		if ln.kind == "road":
			continue
		var half: float = float(ln.width) * 0.5
		var pts := LakeMap.curve(ln.points, 0.2)
		for i in pts.size():
			if i % Loading.every(1 << 20, 16) == 0:
				await Loading.breathe()
			var side := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized().orthogonal()
			for k in range(-2, 3):
				var q := pts[i] + side * half * k * 0.5
				var tri := _ground_tri(q.x, q.y)
				var low := PATH_MIN_H
				for sp in map.spots:
					if sp.kind == "vernal" and q.distance_to(sp.pos) < float(sp.args[0]) * 1.2:
						low = maxf(low, float(pool_levels[sp.pos]) + 0.035)
				if tri.x < 0 or _tri_h(tri, q.x, q.y) >= low:
					continue
				for c in [tri.x, tri.y, tri.z]:
					_lift_corner(c, low)


func _lift_corner(i: int, h: float) -> void:
	_corner_p[i].y = maxf(_corner_p[i].y, h)
	var w := map.width + MARGIN * 2 + 1
	var cx := i % w - MARGIN
	var cy := i / w - MARGIN
	if cx >= 0 and cy >= 0 and cx <= map.width and cy <= map.height:
		var k := cy * (map.width + 1) + cx
		_corner_h[k] = maxf(_corner_h[k], h)


## Twice a triangle's area seen from above; negative when it's wound to face up.
func _tri_area(ia: int, ib: int, ic: int) -> float:
	var a := _corner_p[ia]
	var b := _corner_p[ib]
	var c := _corner_p[ic]
	return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)


## Where a tile's triangles start in _tile_tri.
func _tile_i(x: int, y: int) -> int:
	return ((y + MARGIN) * (map.width + MARGIN * 2) + x + MARGIN) * 6


## The ground triangle under a point, as indices into _corner_p (x is -1 beyond the drawn woods).
func _ground_tri(x: float, z: float) -> Vector3i:
	var tx := floori(x)
	var tz := floori(z)
	var tri := _tri_in_tile(tx, tz, x, z)
	if tri.x >= 0:
		return tri
	for dz in range(-1, 2):   # a nudged corner can put the point in a neighbour
		for dx in range(-1, 2):
			if dx != 0 or dz != 0:
				tri = _tri_in_tile(tx + dx, tz + dz, x, z)
				if tri.x >= 0:
					return tri
	return tri


func _tri_in_tile(tx: int, tz: int, x: float, z: float) -> Vector3i:
	if tx < -MARGIN or tz < -MARGIN or tx >= map.width + MARGIN or tz >= map.height + MARGIN:
		return Vector3i(-1, 0, 0)
	var k := _tile_i(tx, tz)
	for i in [k, k + 3]:
		var a := _corner_p[_tile_tri[i]]
		var b := _corner_p[_tile_tri[i + 1]]
		var c := _corner_p[_tile_tri[i + 2]]
		if (b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x) <= 0.00001 \
				and (c.x - b.x) * (z - b.z) - (c.z - b.z) * (x - b.x) <= 0.00001 \
				and (a.x - c.x) * (z - c.z) - (a.z - c.z) * (x - c.x) <= 0.00001:
			return Vector3i(_tile_tri[i], _tile_tri[i + 1], _tile_tri[i + 2])
	return Vector3i(-1, 0, 0)


func _tri_h(tri: Vector3i, x: float, z: float) -> float:
	var a := _corner_p[tri.x]
	var n := (_corner_p[tri.y] - a).cross(_corner_p[tri.z] - a)
	return a.y - (n.x * (x - a.x) + n.z * (z - a.z)) / n.y


## Height of the ground as it is drawn, at a 3D x/z point.
func ground_h(x: float, z: float) -> float:
	var tri := _ground_tri(x, z)
	return corner_h(roundi(x), roundi(z)) if tri.x < 0 else _tri_h(tri, x, z)


## Height of what you walk on: the ground, or the path or road laid over it.
func surface_h(x: float, z: float) -> float:
	var h := ground_h(x, z)
	var on := map.path_at(Vector2(x, z))
	if on == LakeMap.ON_ROAD or map.char_at(Vector2i(floori(x), floori(z))) in ["U", "Z"] or _on_corner(Vector2(x, z)):
		var dk := _deck_h(Vector2(x, z))
		return (dk if dk > -50.0 else maxf(h, ROAD_MIN_H)) + ROAD_LIFT
	if map.on_ice(Vector2(x, z) * LakeMap.TILE):
		return maxf(h, LakeMap.ICE_H)
	return h if on < 0 else h + _path_lift(on)


## Lays a thing flat on the ground at `p`, turned by `yaw` and tipped with the slope under
## its footprint (`half`: half its size along its own x and z), so no end of it hangs in the
## air. Keeps its scale. For things that lie or stand on wheels; posts and walls stay upright
## (see `seat`).
func rest(n: Node3D, p: Vector2, yaw: float, half: Vector2, lift := 0.0) -> void:
	var ax := Vector2(cos(yaw), -sin(yaw))
	var az := Vector2(sin(yaw), cos(yaw))
	var h := []
	for s: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var q := p + ax * half.x * s.x + az * half.y * s.y
		h.append(ground_h(q.x, q.y))
	var sx: float = (h[1] + h[3] - h[0] - h[2]) / (4.0 * half.x)
	var sz: float = (h[2] + h[3] - h[0] - h[1]) / (4.0 * half.y)
	var x := Vector3(ax.x, sx, ax.y).normalized()
	var y := Vector3(az.x, sz, az.y).cross(x).normalized()
	var keep := n.scale
	n.basis = Basis(x, y, x.cross(y)).scaled_local(keep)
	n.position = Vector3(p.x, (h[0] + h[1] + h[2] + h[3]) * 0.25 + lift, p.y)


## Closes the gaps under a landmark built on level footing at `root`: posts, walls and steps
## that meet the ground there are carried down to the ground under their own corners, and
## small loose bits (stones, leaves) are dropped or raised onto theirs.
func seat(root: Node3D) -> void:
	_seat(root, root.transform, root.position.y)


func _seat(n: Node3D, t: Transform3D, y0: float) -> void:
	for ch in n.get_children():
		if not (ch is Node3D):
			continue
		var ct := t * (ch as Node3D).transform
		var mesh: Mesh = (ch as MeshInstance3D).mesh if ch is MeshInstance3D else null
		if mesh is BoxMesh or mesh is CylinderMesh:
			var e := mesh.get_aabb().size * 0.5
			var up := ct.basis.y.normalized()
			var low := INF          # its lowest corner
			var gap := -INF         # the most air under a bottom corner
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					for sy in [-1.0, 1.0]:
						var c := ct * Vector3(e.x * sx, e.y * sy, e.z * sz)
						low = minf(low, c.y)
						if sy < 0.0:
							gap = maxf(gap, c.y - ground_h(c.x, c.z))
			if low > y0 - 0.08 and low < y0 + 0.035 and up.y > 0.85:
				if up.y < 0.999 and e.y < 0.125:
					ch.position.y += ground_h(ct.origin.x, ct.origin.z) - y0
				elif gap > 0.005:
					gap = minf(gap + 0.01, 0.6)
					if mesh is BoxMesh:
						(mesh as BoxMesh).size.y += gap
					else:
						(mesh as CylinderMesh).height += gap
					ch.position -= (ch as Node3D).basis.y.normalized() * gap * 0.5
		_seat(ch, ct, y0)


func _path_lift(line: int) -> float:
	return PATH_LIFT + line * PATH_LIFT_STEP


# ------------------------------------------------------------ environment

func _build_env() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.65, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.62, 0.8)
	env.ambient_light_energy = 0.5
	# Filmic flattened and greyed the colors; AgX keeps them rich without going neon. Weather fog is drawn by WeatherFog instead of
	# Environment fog: with the orthographic camera every pixel is the same distance away,
	# so distance fog was just a flat grey veil over the whole screen.
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.1
	env.fog_enabled = false
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	# One stable shadow map over everything the camera can see; normal bias keeps the
	# low-poly trees from shimmering in their own shadow as the camera moves.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS   # Godot keeps split shadows texel-stable as the camera moves
	sun.directional_shadow_split_1 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_normal_bias = 2.0
	sun.shadow_bias = 0.05
	sun.shadow_blur = 1.5
	add_child(sun)


func _update_lighting() -> void:
	var h := WorldClock.hour()
	# key times: [hour, sun color, sun energy, ambient color, sky color, morning mist on the water]
	var keys := [
		[0.0, Color(0.55, 0.62, 0.9), 0.18, Color(0.16, 0.2, 0.32), Color(0.05, 0.07, 0.13), 0.2],
		[4.5, Color(0.55, 0.62, 0.9), 0.15, Color(0.18, 0.21, 0.32), Color(0.08, 0.1, 0.18), 0.45],
		[6.0, Color(1.0, 0.72, 0.5), 0.7, Color(0.55, 0.52, 0.64), Color(0.9, 0.74, 0.66), 0.9],
		[8.0, Color(1.0, 0.9, 0.76), 1.0, Color(0.5, 0.6, 0.76), Color(0.55, 0.72, 0.92), 0.5],
		[10.0, Color(1.0, 0.95, 0.86), 1.1, Color(0.5, 0.62, 0.8), Color(0.45, 0.66, 0.92), 0.0],
		[12.0, Color(1.0, 0.97, 0.9), 1.2, Color(0.5, 0.62, 0.8), Color(0.42, 0.64, 0.92), 0.0],
		[17.0, Color(1.0, 0.9, 0.72), 1.05, Color(0.52, 0.6, 0.74), Color(0.5, 0.66, 0.88), 0.0],
		[19.3, Color(1.0, 0.62, 0.4), 0.8, Color(0.52, 0.46, 0.6), Color(0.85, 0.6, 0.55), 0.1],
		[21.0, Color(0.55, 0.62, 0.9), 0.2, Color(0.2, 0.22, 0.34), Color(0.1, 0.11, 0.2), 0.2],
		[24.0, Color(0.55, 0.62, 0.9), 0.18, Color(0.16, 0.2, 0.32), Color(0.05, 0.07, 0.13), 0.2],
	]
	var a: Array = keys[0]
	var b: Array = keys[1]
	for i in keys.size() - 1:
		if h >= float(keys[i][0]) and h <= float(keys[i + 1][0]):
			a = keys[i]
			b = keys[i + 1]
			break
	var k := (h - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0]))
	var sun_col: Color = (a[1] as Color).lerp(b[1], k)
	var sun_e := lerpf(a[2], b[2], k)
	var amb: Color = (a[3] as Color).lerp(b[3], k)
	var sky: Color = (a[4] as Color).lerp(b[4], k)
	var mist := lerpf(a[5], b[5], k)
	var cloud := 0.0
	if WorldClock.weather == &"overcast" or WorldClock.weather == &"rain":
		sun_e *= 0.6
		var g := sky.get_luminance()
		sky = sky.lerp(Color(g, g, g * 1.04), 0.7)
		var ga := amb.get_luminance() * 1.1
		amb = amb.lerp(Color(ga, ga, ga * 1.05), 0.5)
		cloud = 0.3 if WorldClock.weather == &"overcast" else 0.6
	elif WorldClock.weather == &"foggy":
		# a fog day: soft grey light, banks of fog rolling through all day, thickest on the water
		sun_e *= 0.5
		var gf := sky.get_luminance()
		sky = sky.lerp(Color(gf, gf * 1.02, gf * 1.05), 0.8)
		var gaf := amb.get_luminance() * 1.15
		amb = amb.lerp(Color(gaf, gaf * 1.02, gaf * 1.06), 0.6)
		cloud = 0.65
		mist = maxf(mist, 0.75)
	elif WorldClock.weather == &"cold_front":
		mist *= 0.3   # dry, clear air behind the front
	sun.light_color = sun_col
	sun.light_energy = sun_e
	env.ambient_light_color = amb
	# with the headlamp on, your eyes get a bit more out of the dark: lift the night ambient
	# so paths, trees and the shore keep their shapes beyond the beam
	env.ambient_light_energy = 0.5 + LAMP_AMBIENT_LIFT * lamp
	env.background_color = sky
	if water_mat:
		water_mat.set_shader_parameter("sky", clampf(sun_e, 0.0, 1.0))
		water_mat.set_shader_parameter("sky_tint", sky)
	if fog_fx:
		fog_fx.mist = mist
		fog_fx.cloud = cloud
		var lightness := clampf(sun_e, 0.12, 1.0)
		fog_fx.color = sky.lerp(Color(1, 1, 1), 0.6).lerp(sun_col, 0.25) * lerpf(0.3, 1.0, lightness)
		fog_fx.shade = fog_fx.color.lerp(amb, 0.3) * 0.9
	# sun path: rises east (+x), sets west; the moon stands in at night
	# The sun steps every 6 game minutes (3 real seconds) instead of creeping every
	# frame: a shadow map re-aimed each frame makes every shadow edge shimmer.
	var hs := floorf(h * 10.0) / 10.0
	var day := clampf((hs - 5.0) / 16.0, 0.0, 1.0)
	var ang := day * PI
	var dir := Vector3(cos(ang), maxf(0.25, sin(ang)), 0.55).normalized()
	if h < 5.0 or h > 21.0:
		dir = Vector3(-0.4, 0.8, 0.5).normalized()
	sun.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP), Vector3.ZERO)
	var night := 1.0 - WorldClock.daylight()
	for l in night_lights:
		l.light_energy = night * 1.6
		l.visible = night > 0.05
	for m in night_glows:
		m.emission_energy_multiplier = 0.2 + night * 2.5


# ------------------------------------------------------------ terrain and water

## Corner position in 3D: the tile corner nudged by a fixed random offset.
func corner_pos(cx: int, cy: int) -> Vector3:
	return _corner_p[_corner_i(cx, cy)]


func _jittered(cx: int, cy: int) -> Vector3:
	var hsh := hash(Vector2i(cx, cy))
	var j := Vector2(float(hsh & 1023) / 1023.0 - 0.5, float((hsh >> 10) & 1023) / 1023.0 - 0.5) * 2.0 * JITTER
	return Vector3(cx + j.x, corner_h(cx, cy), cy + j.y)


func _build_terrain() -> void:
	# the same lake in the same season as last time: the same ground (Loading.cache)
	var tkey := "%s:%d" % [_map_key, hash(pal)]
	var kept: Dictionary = Loading.kept("terrain:" + _map_id())
	if kept.get("key", "") == tkey:
		var kmat := _ground_material()
		for m in kept.meshes:
			var kmi := MeshInstance3D.new()
			kmi.mesh = m
			kmi.material_override = kmat
			add_child(kmi)
		_rng.state = kept.rng   # (as if the colors had been rolled again)
		return
	var x0 := -MARGIN
	var y0 := -MARGIN
	var tw := map.width + MARGIN * 2
	var th := map.height + MARGIN * 2
	# one color per tile, then each corner blends its four tiles so colors fade, not step
	var tile_c := PackedColorArray()
	tile_c.resize(tw * th)
	var tile_k := PackedVector3Array()   # ground kind per tile (grass, sand, forest floor) for ground.gdshader
	tile_k.resize(tw * th)
	for y in th:
		if y % Loading.every(16) == 0:
			await Loading.breathe()
		for x in tw:
			if x % Loading.every(1 << 20, 128) == 127:
				await Loading.breathe()
			tile_c[y * tw + x] = _tile_color(Vector2i(x + x0, y + y0))
			tile_k[y * tw + x] = _tile_kind(Vector2i(x + x0, y + y0))
	var corner_c := PackedColorArray()
	corner_c.resize((tw + 1) * (th + 1))
	var corner_k := PackedVector3Array()
	corner_k.resize((tw + 1) * (th + 1))
	for cy in th + 1:
		if cy % Loading.every(16) == 0:
			await Loading.breathe()
		for cx in tw + 1:
			if cx % Loading.every(1 << 20, 192) == 191:
				await Loading.breathe()
			var c := Color(0, 0, 0)
			for dy in [-1, 0]:
				for dx in [-1, 0]:
					c += tile_c[clampi(cy + dy, 0, th - 1) * tw + clampi(cx + dx, 0, tw - 1)]
			corner_c[cy * (tw + 1) + cx] = c / 4.0
			var kk := Vector3.ZERO
			for dy in [-1, 0]:
				for dx in [-1, 0]:
					kk += tile_k[clampi(cy + dy, 0, th - 1) * tw + clampi(cx + dx, 0, tw - 1)]
			corner_k[cy * (tw + 1) + cx] = kk / 4.0
	# built in 16 x 16 tile chunks: the camera skips chunks it can't see, and the
	# Compatibility renderer only lights a mesh with spot and omni lights (the headlamp,
	# lanterns) when the mesh is small, not one sheet across the whole map
	const CHUNK := 16
	var tools := {}
	for y in th:
		if y % Loading.every(8) == 0:
			await Loading.breathe()
		for x in tw:
			if x % Loading.every(1 << 20, 128) == 127:
				await Loading.breathe()
			var key := Vector2i(x / CHUNK, y / CHUNK)
			var st: SurfaceTool = tools.get(key)
			if st == null:
				st = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				st.set_smooth_group(0xFFFFFFFF)   # faceted low poly, but no longer square
				tools[key] = st
			var gx := x + x0
			var gy := y + y0
			var k := _tile_i(gx, gy)
			for i in range(k, k + 6):
				var ci := _tile_tri[i]   # (the colors are laid out corner for corner like _corner_p)
				st.set_color(corner_c[ci])
				st.set_uv(Vector2(corner_k[ci].x, corner_k[ci].y))
				st.set_uv2(Vector2(corner_k[ci].z, 0.0))
				st.add_vertex(_corner_p[ci])
	var mat := _ground_material()
	var meshes: Array = []
	for key in tools:
		await Loading.breathe()
		var st: SurfaceTool = tools[key]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = mat
		add_child(mi)
		meshes.append(mi.mesh)
	Loading.keep_put("terrain:" + _map_id(), {"key": tkey, "meshes": meshes, "rng": _rng.state})


## Ground kind for the detail shader: x = grass, y = sand, z = forest floor (rest is dirt).
func _tile_kind(t: Vector2i) -> Vector3:
	if _wet(t):
		return Vector3(0, 0.6, 0)   # pond bottom: muddy sand
	match map.char_at(t):
		"s", "@", "K":
			return Vector3(0, 1, 0)
		"m":
			return Vector3(0, 0.6, 0)
		"p":
			return Vector3(0.3, 0, 0)
		"=", "R", "Z", "U":
			return Vector3.ZERO
		"T":
			return Vector3(0.25, 0, 0.75)
		"C":
			return Vector3(0.15, 0, 0.85)
		_:
			return Vector3(1, 0, 0)


func _ground_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/ground.gdshader")
	m.set_shader_parameter("snow", float(pal["snow"]))
	var lit: Array = pal["litter"]
	m.set_shader_parameter("litter_a", lit[0])
	m.set_shader_parameter("litter_b", lit[1])
	m.set_shader_parameter("litter_c", lit[2])
	m.set_shader_parameter("bloom", pal["bloom"])
	m.set_shader_parameter("bloom_amount", float(pal["bloom_amount"]))
	return m


func _tile_color(t: Vector2i) -> Color:
	var c := map.char_at(t)
	var n := _rng.randf_range(-0.02, 0.02)
	var col: Color
	if _wet(t):
		var d := map.depth_at_tile(t) / 7.5
		col = C_BED.lerp(C_BED_DEEP, clampf(d, 0.0, 1.0))
		if map.cover_at_tile(t) == "weeds":
			col = col.lerp(pal["weed"], 0.5)
	else:
		var grass: Color = pal["grass"]
		var grass2: Color = pal["grass2"]
		match c:
			"s", "@":
				col = pal["sand"]
			"m":
				col = C_MUD.lerp(C_BED, _rng.randf() * 0.35)   # wet lakebed
			"p":
				col = grass.lerp(pal["path"], 0.55)
			"R":
				col = C_RAMP
			",":
				col = grass2
			"=":
				col = grass.lerp(Color(0.45, 0.43, 0.38), 0.5)   # road shoulder; the asphalt is drawn on top
			"Z":
				col = Color(0.6, 0.59, 0.55)    # concrete dam
			"M":
				col = pal["fen"]   # bog and shrub fen
			"C":
				col = pal["moss"]   # dark cedar-swamp moss
			"^":
				col = pal["hill"]   # dry hillside grass
			"u", "X":
				col = pal["lawn"]   # mown lawns up top
			_:
				col = grass if _rng.randf() < 0.7 else grass2
		if float(pal["snow"]) > 0.0 and _rng.randf() < 0.12:
			col = col.lerp(pal["fen"], 0.45)   # brown grass showing through the snow
	return Color(col.r + n, col.g + n, col.b + n)


func _build_water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in map.height:
		for x in map.width:
			var any_low := corner_h(x, y) < 0.0 or corner_h(x + 1, y) < 0.0 or corner_h(x, y + 1) < 0.0 or corner_h(x + 1, y + 1) < 0.0
			if not any_low:
				continue
			var cs := [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x + 1, y + 1), Vector2i(x, y + 1)]
			var verts: Array[Vector3] = []
			var cols: Array[Color] = []
			for c in cs:
				var h := corner_h(c.x, c.y)
				var depth := clampf(-h / (7.5 * BED_SCALE), 0.0, 1.0)
				var shore := 1.0 if h > -0.12 else 0.0
				var cp := corner_pos(c.x, c.y)
				verts.append(Vector3(cp.x, 0.0, cp.z))
				cols.append(Color(depth, shore, 0.0))
			for i in [0, 2, 1, 0, 3, 2]:
				st.set_color(cols[i])
				st.set_normal(Vector3.UP)
				st.add_vertex(verts[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://assets/shaders/water.gdshader")
	if ow.map_data:
		water_mat.set_shader_parameter("shallow_color", ow.map_data.water_shallow)
		water_mat.set_shader_parameter("deep_color", ow.map_data.water_deep)
		water_mat.set_shader_parameter("clear_alpha", ow.map_data.surface_opacity if ow.map_data.surface_opacity > 0.0 else lerpf(0.92, 0.6, ow.map_data.clarity))
	if map.frozen:
		water_mat.set_shader_parameter("ice", 1.0)
		mi.position.y = LakeMap.ICE_H
	mi.material_override = water_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	refresh_water()


## The pond's water as the cleanup has left it (HomeBase.apply_water sets the map's colors).
func refresh_water() -> void:
	if water_mat == null or ow.map_data == null:
		return
	HomeBase.apply_water(ow.map_data)
	water_mat.set_shader_parameter("shallow_color", ow.map_data.water_shallow)
	water_mat.set_shader_parameter("deep_color", ow.map_data.water_deep)
	water_mat.set_shader_parameter("clear_alpha", ow.map_data.surface_opacity)
	water_mat.set_shader_parameter("murk", (1.0 - HomeBase.health) if ow.map_data.id == &"turner_pond" else 0.0)


func _vc_material(unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true   # palette constants are picked in sRGB
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _mat(c: Color, rough := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# ------------------------------------------------------------ props

## Instanced props, split into 16 x 16 tile chunks so the camera only draws the
## chunks it can see (the whole lake in one batch is millions of triangles).
func _multimesh(mesh: Mesh, xforms: Array, colors: Array, mat: Material = null) -> void:
	const CHUNK := 16.0
	var groups := {}
	for i in xforms.size():
		var o: Vector3 = (xforms[i] as Transform3D).origin
		var key := Vector2i(floori(o.x / CHUNK), floori(o.z / CHUNK))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(i)
	if mat == null:
		mat = _vc_material()
	for key in groups:
		var idx: Array = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = idx.size()
		for j in idx.size():
			mm.set_instance_transform(j, xforms[idx[j]])
			mm.set_instance_color(j, colors[idx[j]])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		add_child(mmi)


## The woods are their own node: models, placement and levels of detail in iso_trees.gd.
func _build_trees() -> void:
	trees = IsoTrees.new()
	add_child(trees)
	await trees.build(self)
	map.trunk_in = trees.trunk_in
	map.landmark_at = trees._cleared


func _build_cover() -> void:
	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 0.7
	rock.radial_segments = 6
	rock.rings = 3
	var blade := BoxMesh.new()
	blade.size = Vector3(0.03, 0.55, 0.03)
	var pad := CylinderMesh.new()
	pad.top_radius = 0.17
	pad.bottom_radius = 0.17
	pad.height = 0.012
	pad.radial_segments = 8
	pad.rings = 1
	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.09
	log_mesh.bottom_radius = 0.12
	log_mesh.height = 1.8
	log_mesh.radial_segments = 6
	log_mesh.rings = 1
	var xr := []
	var cr := []
	var xw := []
	var cw := []
	var xp := []
	var cp := []
	var xl := []
	var cl := []
	for y in map.height:
		for x in map.width:
			var t := Vector2i(x, y)
			var cv := map.cover_at_tile(t)
			var c := Vector3(x + 0.5, 0, y + 0.5)
			match cv:
				"rock":
					for i in 2:
						var s := _rng.randf_range(0.35, 0.75)
						var p := c + Vector3(_rng.randf_range(-0.3, 0.3), 0, _rng.randf_range(-0.3, 0.3))
						var gh := ground_h(p.x, p.z)
						p.y = gh + 0.05
						if not _shoreline(t):
							# out in the pond a rock sits on the bottom, under the surface
							s = minf(s, maxf(0.12, (-gh - 0.06) / 0.35))
						xr.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * 0.8, s * 0.9)), p))
						cr.append(SeasonLook.snowed(pal, Color(0.45, 0.45, 0.43).lightened(_rng.randf_range(0.0, 0.15)), 0.5))
				"weeds":
					var emergent := _shoreline(t)   # grass along the edge stands out of the water
					for i in 7:
						var p := c + Vector3(_rng.randf_range(-0.45, 0.45), 0.02, _rng.randf_range(-0.45, 0.45))
						var b := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.35))
						if not emergent:
							# submerged weed bed: rooted on the bottom, tops below the surface
							var gh2 := ground_h(p.x, p.z)
							var hgt := maxf(0.05, -gh2 - 0.06)
							b = b.scaled(Vector3(1, hgt / 0.55, 1))
							p.y = gh2 + hgt * 0.5
						xw.append(Transform3D(b, p))
						cw.append((pal["weed"] as Color).lightened(_rng.randf_range(0.0, 0.15)))
				"lily":
					for i in 4:
						# lily_pad.gdshader rides the pad on the swell, a hair above the water
						var p := c + Vector3(_rng.randf_range(-0.38, 0.38), 0.02, _rng.randf_range(-0.38, 0.38))
						var s := _rng.randf_range(0.7, 1.2)
						var white := _rng.randf() >= 0.85
						if white:
							# lift the rarer white pads a hair so they sit on top of any green they
							# overlap instead of sharing its height and flickering (stays under the mats)
							p.y += 0.004
						xp.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, 1, s)), p))
						cp.append(pal["lily_flower"] if white else pal["lily"])
				"wood":
					if _rng.randf() < 0.6:
						var ang := _rng.randf() * TAU
						if _shoreline(t):
							# a blowdown from the bank, its end poking out of the water
							var b := Basis(Vector3.UP, ang) * Basis(Vector3.FORWARD, PI / 2 - 0.12)
							xl.append(Transform3D(b, c + Vector3(0, -0.02, 0)))
						else:
							# a sunken log or stump field: lying on the bottom, out of sight from above
							var b2 := Basis(Vector3.UP, ang) * Basis(Vector3.FORWARD, PI / 2)
							xl.append(Transform3D(b2, c + Vector3(0, ground_h(c.x, c.z) + 0.1, 0)))
						cl.append(Color(0.36, 0.28, 0.2))
	# shore boulders on the rocky point
	for y in map.height:
		for x in map.width:
			var t := Vector2i(x, y)
			if map.is_walkable(t) and map.char_at(t) in ["s", "."] and _near_cover(t, "rock") and _rng.randf() < 0.5:
				var p := Vector3(x + 0.5 + _rng.randf_range(-0.3, 0.3), 0, y + 0.5 + _rng.randf_range(-0.3, 0.3))
				p.y = ground_h(p.x, p.z)
				var s := _rng.randf_range(0.3, 0.6)
				xr.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * 0.7, s)), p))
				cr.append(Color(0.5, 0.5, 0.47))
	_multimesh(rock, xr, cr)
	_multimesh(blade, xw, cw)
	var pad_mat := ShaderMaterial.new()
	pad_mat.shader = load("res://assets/shaders/lily_pad.gdshader")
	_multimesh(pad, xp, cp, pad_mat)
	if not xl.is_empty():
		_multimesh(log_mesh, xl, cl)


## A water tile right at the bank (touching land).
func _shoreline(t: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not _wet(t + d):
			return true
	return false


func _near_cover(t: Vector2i, kind: String) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if map.cover_at_tile(t + Vector2i(dx, dy)) == kind:
				return true
	return false


func _build_dock() -> void:
	var plank := BoxMesh.new()
	plank.size = Vector3(1.0, 0.07, 0.3)
	var post := CylinderMesh.new()
	post.top_radius = 0.05
	post.bottom_radius = 0.05
	post.height = 1.4
	post.radial_segments = 5
	post.rings = 1
	var xp := []
	var cp := []
	var xs := []
	var cs := []
	var lantern_at := Vector3.ZERO
	var far_y := 9999
	for y in map.height:
		for x in map.width:
			if map.char_at(Vector2i(x, y)) != "D":
				continue
			for k in 3:
				var vertical := map.char_at(Vector2i(x, y - 1)) == "D" or map.char_at(Vector2i(x, y + 1)) == "D"
				var b := Basis(Vector3.UP, PI / 2) if vertical else Basis.IDENTITY
				var off := Vector3(0, 0, -0.33 + k * 0.33)
				if vertical:
					off = Vector3(-0.33 + k * 0.33, 0, 0)
				xp.append(Transform3D(b, Vector3(x + 0.5, DOCK_H, y + 0.5) + off))
				cp.append(C_PLANK.lightened(_rng.randf_range(-0.05, 0.08)))
			for corner in [Vector3(0.08, 0, 0.08), Vector3(0.92, 0, 0.92)]:
				xs.append(Transform3D(Basis.IDENTITY, Vector3(x, DOCK_H - 0.7, y) + corner))
				cs.append(C_POST)
			if y < far_y:
				far_y = y
				lantern_at = Vector3(x + 0.85, DOCK_H, y + 0.15)
	if xp.is_empty():
		return
	_multimesh(plank, xp, cp)
	_multimesh(post, xs, cs)
	# lantern post at the end of the dock
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.03
	pm.bottom_radius = 0.03
	pm.height = 0.9
	pole.mesh = pm
	pole.material_override = _mat(C_POST)
	pole.position = lantern_at + Vector3(0, 0.45, 0)
	add_child(pole)
	_add_lamp(lantern_at + Vector3(0, 0.95, 0), 4.0)


func _add_lamp(pos: Vector3, rng_dist: float, parent: Node3D = null) -> void:
	if parent == null:
		parent = self
	var glow := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.08
	gm.height = 0.16
	glow.mesh = gm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.4)
	glow.material_override = mat
	glow.position = pos
	parent.add_child(glow)
	night_glows.append(mat)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.72, 0.42)
	light.omni_range = rng_dist
	light.position = pos
	parent.add_child(light)
	night_lights.append(light)


func _build_shop() -> void:
	var n0 := get_child_count()
	_build_shop_parts()
	for i in range(n0, get_child_count()):   # the shop stays crisp in the Hybrid look
		LookMask.tag(get_child(i))


func _build_shop_parts() -> void:
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for y in map.height:
		for x in map.width:
			if map.char_at(Vector2i(x, y)) in ["H", "W", "O"]:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if hi.x < 0:
		return
	var w := float(hi.x - lo.x + 1)
	var d := float(hi.y - lo.y + 1)
	var center := Vector3(lo.x + w / 2.0, H_GRASS, lo.y + d / 2.0)
	var door_x := float(map.shop_door.x) + 0.5
	var front_z := lo.y + d - 0.1
	shop_rect = Rect2(lo.x, lo.y, w, d)
	shop_front_z = front_z
	shop_door_x = door_x
	# the kit's shingled shop; its walls and roof take these two colours, which
	# StoryProps fades and patches with Story.shop_level
	shop_wall_mat = _mat(Color(0.82, 0.78, 0.66))
	shop_wall_mat.vertex_color_use_as_albedo = true
	shop_wall_mat.vertex_color_is_srgb = true
	shop_roof_mat = _mat(Color(0.52, 0.24, 0.2))
	shop_roof_mat.vertex_color_use_as_albedo = true
	shop_roof_mat.vertex_color_is_srgb = true
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.35, 0.45, 0.5)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.75, 0.4)
	night_glows.append(glow)
	var shop := TownKit.bait_shop(w, d, door_x - center.x, shop_wall_mat, shop_roof_mat, glow)
	shop.position = center
	add_child(shop)
	var rl: Vector4 = shop.get_meta("roof")
	shop_roof = Vector4(center.z + rl.x, rl.y, center.z + rl.z, rl.w)
	# sign board
	var sign := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(1.4, 0.3, 0.06)
	sign.mesh = sm
	sign.material_override = _mat(Color(0.86, 0.8, 0.6))
	sign.position = Vector3(center.x, H_GRASS + 1.1, front_z + 0.02)   # (just under the eaves)
	add_child(sign)
	if not GameState.at_home():   # (another lake's bait shop: its name on the board)
		var name_l := Label3D.new()
		name_l.text = String(Story.counter(Story.GLEN).shop).to_upper()
		name_l.font_size = 30
		name_l.pixel_size = 0.0036
		name_l.modulate = Color(0.2, 0.32, 0.22)
		name_l.outline_size = 0
		name_l.position = Vector3(center.x, H_GRASS + 1.06, front_z + 0.05)
		add_child(name_l)
	_add_lamp(Vector3(door_x + 0.45, H_GRASS + 1.0, front_z + 0.2), 5.0)


# ------------------------------------------------------------ models

func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = _mat(col)
	mi.position = pos
	parent.add_child(mi)
	return mi


## The jon boat (tools/blender/build_boat.py), modelled in real metres like the angler:
## bow down +X, waterline at y 0. Spots aboard are in those boat metres.
const BOAT_MODEL := "res://assets/models/boat/boat.glb"
const BOAT_SCALE := Angler.HEIGHT / Angler.RIG_HEIGHT
const BOAT_STAND := Vector3(-0.45, 0.11, 0.0)   # standing to cast, between the benches
const BOAT_SEAT := Vector3(-0.93, 0.11, 0.3)    # on the stern bench, left hand on the tiller
## The canoe (tools/blender/build_canoe.py), where the map's boat is one: same scale
## and axes, with its paddle (scripts/iso/canoe_paddle.gd has the spots aboard).
const CANOE_MODEL := "res://assets/models/boat/canoe.glb"
## The bass boat is built in code, same scale and axes.
const BassBoat := preload("res://scripts/iso/bass_boat.gd")
var _boat_spot := BOAT_SEAT
var _boat_prop: Node3D
var _boat_built := false
var _paddle: CanoePaddle       # the canoe's paddle (null in the jon boat)


func is_canoe() -> bool:
	return ow != null and ow.boat.kind == &"canoe" and ResourceLoader.exists(CANOE_MODEL)


func is_bass() -> bool:
	return ow != null and ow.boat.kind == &"bass"


## Where the angler fishes from (on his feet in the jon boat, still seated in the
## canoe) and sits to drive, in boat metres.
func boat_stand() -> Vector3:
	return CanoePaddle.SEAT if is_canoe() else BassBoat.STAND if is_bass() else BOAT_STAND


func boat_seat() -> Vector3:
	return CanoePaddle.SEAT if is_canoe() else BassBoat.SEAT if is_bass() else BOAT_SEAT
var _wake: BoatWake            # prop wash, wake and bow spray


## The boat changed kind (a rental at another lake's boatyard): a new model, paddle and wake.
func rebuild_boat() -> void:
	if boat_model:
		boat_model.queue_free()
	if _wake:
		_wake.queue_free()
		_wake = null
	_boat_prop = null
	_paddle = null
	_boat_built = false
	if player_model and player_model.pose:
		player_model.pose.paddle = null
		player_model.pose.paddle_target = 0.0
	boat_model = _make_boat()
	add_child(boat_model)
	_boat_spot = boat_seat()


## Your other boat at Turner (main._spare_boat), standing where you left it.
var _spare: Node3D
var _spare_is := {}

## The model that's the canoe: the live boat, or the spare while you use your own at Turner.
func canoe_node() -> Node3D:
	return _spare if _spare and _spare_is.get("kind", &"") == &"canoe" else boat_model


## True when it had to change.
func show_spare(s: Dictionary) -> bool:
	if s == _spare_is:
		if _spare and not s.ashore:   # (afloat: the same gentle rock as the live one)
			_spare.position.y = sin(_t * 1.6 + 1.0) * 0.012 + 0.02
			_spare.rotation.x = sin(_t * 1.2 + 0.5) * 0.012
		return false
	_spare_is = s.duplicate()
	if _spare:
		_spare.queue_free()
		_spare = null
	if s.is_empty():
		return true
	_spare = Node3D.new()
	LookMask.tag(_spare)
	if s.kind == &"bass":
		var bb := BassBoat.model()
		bb.scale = Vector3.ONE * BOAT_SCALE
		_spare.add_child(bb)
	else:
		var path := CANOE_MODEL if s.kind == &"canoe" else BOAT_MODEL
		if ResourceLoader.exists(path):
			var m := (load(path) as PackedScene).instantiate() as Node3D
			m.scale = Vector3.ONE * BOAT_SCALE
			_spare.add_child(m)
	add_child(_spare)
	var at := to3(s.pos)
	if s.ashore:   # (keel up, as _beached_boat lays it)
		at.y = ground_h(at.x, at.z) + 0.56 * BOAT_SCALE
		_spare.rotation = Vector3(PI, -float(s.heading), 0.0)
	else:
		at.y = 0.02
		_spare.rotation = Vector3(0.0, -float(s.heading), 0.0)
	_spare.position = at
	return true


func _make_boat() -> Node3D:
	var root := Node3D.new()
	LookMask.tag(root)
	if is_bass():
		var bb := BassBoat.model()
		bb.scale = Vector3.ONE * BOAT_SCALE
		root.add_child(bb)
		_boat_built = true
		return root
	var canoe := is_canoe()
	var path := CANOE_MODEL if canoe else BOAT_MODEL
	if ResourceLoader.exists(path):
		var m := (load(path) as PackedScene).instantiate() as Node3D
		m.scale = Vector3.ONE * BOAT_SCALE
		root.add_child(m)
		_boat_built = true
		# (the side view makes a second boat for itself: the first one is the world's)
		if canoe:
			var pd := CanoePaddle.new()
			m.add_child(pd)
			if _paddle == null:
				_paddle = pd
		elif _boat_prop == null:
			_boat_prop = m.find_child("Prop", true, false) as Node3D
		return root
	_box(root, Vector3(1.5, 0.22, 0.62), Vector3(0, 0.05, 0), Color(0.42, 0.48, 0.43))
	_box(root, Vector3(1.36, 0.06, 0.5), Vector3(0, 0.14, 0), Color(0.3, 0.34, 0.31))
	_box(root, Vector3(0.14, 0.06, 0.5), Vector3(-0.2, 0.18, 0), Color(0.6, 0.48, 0.32))
	_box(root, Vector3(0.14, 0.06, 0.5), Vector3(0.35, 0.18, 0), Color(0.6, 0.48, 0.32))
	_box(root, Vector3(0.2, 0.32, 0.18), Vector3(-0.82, 0.26, 0), Color(0.18, 0.19, 0.2))
	_box(root, Vector3(0.06, 0.3, 0.06), Vector3(-0.86, 0.0, 0), Color(0.18, 0.19, 0.2))
	return root


func _make_angler() -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	_box(body, Vector3(0.1, 0.24, 0.08), Vector3(0, 0.12, -0.06), Color(0.3, 0.27, 0.24))
	_box(body, Vector3(0.1, 0.24, 0.08), Vector3(0, 0.12, 0.06), Color(0.3, 0.27, 0.24))
	_box(body, Vector3(0.18, 0.28, 0.28), Vector3(0, 0.38, 0), Color(0.28, 0.42, 0.5))
	_box(body, Vector3(0.2, 0.2, 0.3), Vector3(0, 0.42, 0), Color(0.45, 0.52, 0.38))   # vest
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.1
	hm.height = 0.2
	hm.radial_segments = 8
	hm.rings = 4
	head.mesh = hm
	head.material_override = _mat(Color(0.85, 0.68, 0.53))
	head.position = Vector3(0, 0.62, 0)
	body.add_child(head)
	_box(body, Vector3(0.22, 0.06, 0.22), Vector3(0, 0.7, 0), Color(0.72, 0.3, 0.24))
	_box(body, Vector3(0.1, 0.02, 0.18), Vector3(0.13, 0.68, 0), Color(0.72, 0.3, 0.24))
	rod_mesh = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.006
	cm.bottom_radius = 0.015
	cm.height = 1.3
	cm.radial_segments = 4
	cm.rings = 1
	rod_mesh.mesh = cm
	rod_mesh.material_override = _mat(Color(0.15, 0.13, 0.12))
	rod_mesh.position = Vector3(0.35, 0.65, 0.1)
	rod_mesh.rotation = Vector3(0, 0, -0.95)
	body.add_child(rod_mesh)
	return root


# ------------------------------------------------------------ per frame

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom - 1.0, ZOOM_MIN, ZOOM_MAX)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom + 1.0, ZOOM_MIN, ZOOM_MAX)


func _process(dt: float) -> void:
	if not visible:
		if _eat:
			_eat.free = false
		return
	_t += dt
	_update_lighting()
	var p := ow.player
	var b := ow.boat
	# boat
	var bpos := to3(b.position)
	if _boat_built:
		# The built boat rocks gently and rides a touch high: its deck (0.11 m up) has to
		# clear the water's ripples (0.03 either way) at the low end of every bob and pitch.
		bpos.y = sin(_t * 1.7) * 0.012 + 0.02
		boat_model.position = bpos
		var roll := sin(_t * 1.3) * 0.012
		if _paddle:
			# the canoe is tippier, and heels toward the paddle on each pull
			roll = sin(_t * 1.3) * 0.016 + b.paddle_side * b.stroke_power * 0.03 * maxf(0.0, sin(b.stroke * TAU))
		var pitch := sin(_t * 1.1) * 0.015
		if b.skeg:   # (up on plane: the bow lifts as it gets going, and a bent prop shakes it)
			pitch += 0.07 * clampf(absf(b.speed) / b.max_speed, 0.0, 1.0)
			if Story.prop == "bent" and absf(b.speed) > 6.0:
				roll += sin(_t * 41.0) * 0.012
		boat_model.rotation = Vector3(roll, -b.heading, pitch)
		if _wake == null:
			_wake = BoatWake.new()
			add_child(_wake)
			if _paddle:
				_wake.set_hull(0.86, 0.05, false)
			elif is_bass():
				_wake.set_hull(1.08, 0.4, true)
		_wake.position = Vector3(bpos.x, 0.04, bpos.z)
		_wake.rotation.y = -b.heading
		_wake.drive(absf(b.speed) / maxf(b.max_speed, 1.0), dt)
	else:
		bpos.y = sin(_t * 1.7) * 0.02 - 0.02
		boat_model.position = bpos
		boat_model.rotation = Vector3(sin(_t * 1.3) * 0.02, -b.heading, sin(_t * 1.1) * 0.025)
	# angler
	var ppos := to3(p.position)
	var driving: bool = p.in_boat and p.state == Player.State.BOAT and not p.rod_out()   # (rod out: up on his feet with it)
	if _boat_prop:
		_boat_prop.rotate_x(dt * b.speed * 0.6)
	if p.in_boat and _boat_built:
		# seated (at the tiller, or with the paddle) while under way, on his feet amidships to fish
		_boat_spot = _boat_spot.lerp(boat_seat() if driving else boat_stand(), clampf(dt * 6.0, 0.0, 1.0))
		ppos = boat_model.transform * (_boat_spot * BOAT_SCALE)
	elif p.in_boat:
		ppos = bpos + Vector3(0, 0.12, 0)
	else:
		var tile := LakeMap.to_tile(p.position)
		var under := map.char_at(tile)
		ppos.y = DOCK_H + 0.04 if under == "D" else (BRIDGE_H + 0.04 if under == "F" else surface_h(ppos.x, ppos.z))
	var pace := Vector2(ppos.x - player_model.position.x, ppos.z - player_model.position.z).length() / maxf(dt, 0.0001)
	_rest_w = move_toward(_rest_w, 1.0 if p.resting else 0.0, dt / 0.4)
	if _rest_w > 0.0:
		var seat := Vector3(p.rest_seat.x, ground_h(p.rest_seat.x, p.rest_seat.y), p.rest_seat.y)
		ppos = ppos.lerp(seat, smoothstep(0.0, 1.0, _rest_w))
		pace = 0.0 if p.resting else pace
	player_model.position = ppos
	player_model.visible = not p.driving   # (in the cab, at the wheel)
	var face: Vector2 = p.aim_dir if p.state == Player.State.AIM else p.facing
	_beached_boat(b, ppos)
	# in the canoe he stays on the seat, facing the bow, and turns at the waist to cast
	player_model.seated = (p.in_boat and _paddle != null) or p.resting
	_rest_tick(p)
	_eat_tick(p)
	player_model.portage = b.carried and is_canoe()
	player_model.rod_stowed = p.rod_stowed   # (Square; casting takes it out)
	var twist := 0.0
	if player_model.seated and not p.resting:
		face = Vector2.from_angle(b.heading)
		if p.state == Player.State.AIM or p.state == Player.State.FLIGHT:
			twist = clampf(-angle_difference(b.heading, p.aim_dir.angle()), -1.4, 1.4)
		elif p.busy_t > 0.0 and p.wave_dir != Vector2.ZERO:   # (waving someone off)
			twist = clampf(-angle_difference(b.heading, p.wave_dir.angle()), -1.4, 1.4)
	player_model.pose.sit_twist = twist
	# Mixamo rigs face +Z; the map's angle 0 is +X
	player_model.rotation.y = lerp_angle(player_model.rotation.y, -atan2(face.y, face.x) + PI / 2.0, clampf(dt * 12.0, 0.0, 1.0))
	match p.state:
		Player.State.AIM:
			player_model.aim()
		Player.State.FLIGHT:
			if _last_state == Player.State.AIM:
				player_model.release()
		_:
			if _last_state == Player.State.FLIGHT:
				player_model.follow_through()
			if player_model.state == "cast" and player_model._hold_top:
				player_model.play("idle", 0.3)   # aim cancelled: lower the rod
			var seated := "paddle" if _paddle else "drive"
			if driving and _boat_built and player_model.anim.has_animation("a/" + seated):
				if not player_model.busy():
					player_model.play(seated, 0.3)
			elif player_model.state != "cast":
				if not player_model.stepped.is_connected(p.footstep):
					player_model.stepped.connect(p.footstep)
				player_model.locomote(0.0 if p.in_boat else pace, p.in_boat, p.jogging, p.carrying != "")
	if _paddle:
		var paddling: bool = driving and player_model.state == "paddle"
		_paddle.tick(dt, b, paddling)
		player_model.pose.paddle = _paddle
		player_model.pose.paddle_target = 1.0 if paddling else 0.0
	_last_state = p.state
	# camera
	if cam_override != Vector3.INF:
		_cam_target = cam_override   # (the opening's flyover)
	else:
		_cam_target = _cam_target.lerp(ppos, clampf(dt * 4.0, 0.0, 1.0))
	_place_camera(dt)
	_draw_lines()


## On the log: hips at its height, and RestPose told where the fire is.
func _rest_tick(p: Player) -> void:
	if p.in_boat:
		player_model.pose.chair_hip = 0.0
	if p.resting:
		if _rest == null:
			_rest = RestPose.on(player_model)
		player_model.pose.chair_hip = LOG_TOP / (player_model.scale.x * Angler.HEIGHT / Angler.RIG_HEIGHT) + 0.1
		player_model.pose.chair_reach = LOG_KNEES
		var c := HomeBase.ring_spot(p.rest_ring)
		_rest.fire_at = player_model.skeleton.global_transform.affine_inverse() * Vector3(c.x, ground_h(c.x, c.y), c.y)
		_rest.lit = HomeBase.fire_lit() and HomeBase.fire_tile == p.rest_ring
		if _rest_zoom < 0.0:
			_rest_zoom = zoom
	else:
		_rest_zoom = -1.0
		_rest_own = false
	if _rest:
		_rest.resting = p.resting
		_rest.busy = Camp.is_holding()   # (you're eating: no whittling)


## Food or a drink in the left hand, walking or by the fire: whether that hand's free for it.
func _eat_tick(p: Player) -> void:
	if _eat == null:
		if not Camp.is_holding():
			return
		_eat = EatPose.on(player_model)
	_eat.free = p.state == Player.State.WALK and not p.in_boat and not p.driving and not p.placing and p.carrying == "" \
		and p.busy_t <= 0.0 and not player_model.busy() and not player_model.fishing and not player_model.rest_line \
		and player_model.state in ["idle", "walk", "stride", "jog"]


## D-pad left/right on the log: the next thing to do with your hands (see RestPose.next).
func next_idle(step := 1) -> void:
	if _rest and _rest.resting:
		_rest.next(step)


## How bright the headlamp should be now, 0 to 1: after dark, with one that's switched on.
static func lamp_wanted() -> float:
	if not GameState.has_gear(&"headlamp") or not GameState.headlamp_on:
		return 0.0
	return clampf((0.35 - WorldClock.daylight()) / 0.25, 0.0, 1.0)


func _place_camera(_dt: float) -> void:
	# Right stick up / down zooms, left / right turns the camera around the angler
	# (Z / X on the keyboard). It's only used for the rod while fishing.
	if camera.current:
		var rs := GameInput.right_stick()
		if absf(rs.y) > 0.25 and absf(rs.y) >= absf(rs.x):
			zoom = clampf(zoom + rs.y * _dt * 14.0, ZOOM_MIN, ZOOM_MAX)
		var turn := Input.get_axis("cam_left", "cam_right")
		if absf(rs.x) > 0.25 and absf(rs.x) > absf(rs.y):
			turn = rs.x
		yaw = wrapf(yaw - turn * _dt * 2.2, -PI, PI)
		# walking and aiming follow the camera: stick up is always "into the screen"
		GameInput.move_rotation = -PI / 4.0 - yaw
	var want := zoom
	if _rest_zoom >= 0.0 and not _rest_own:
		if zoom != _rest_zoom:
			zoom = clampf(camera.size + zoom - _rest_zoom, ZOOM_MIN, ZOOM_MAX)   # (from where it is now)
			_rest_own = true
			want = zoom
		else:
			want = minf(zoom, REST_ZOOM)
	camera.size = lerpf(camera.size, want, 0.15 if _rest_w <= 0.0 or _rest_own else 0.05)
	# the headlamp comes on after dark, if you own one and haven't switched it off
	# (fades in through dusk, and eases on and off when switched)
	lamp = move_toward(lamp, lamp_wanted(), _dt * 3.0)
	player_model.set_lamp(lamp)
	camera.global_transform = Transform3D(Basis.IDENTITY, _cam_target + Basis(Vector3.UP, yaw) * CAM_OFFSET)
	camera.look_at(_cam_target, Vector3.UP)
	if fog_fx:
		fog_fx.update_view(camera, _cam_target)


func _draw_lines() -> void:
	lines.clear_surfaces()
	ripples.clear_surfaces()
	var p := ow.player
	var have := false
	# ripples from the shared "read the water" cues
	var cues = ow.cues
	if not cues._rings.is_empty():
		ripples.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for r in cues._rings:
			var k: float = r.age / r.life
			var c := to3(r.pos, 0.03)
			var rad := (0.05 + k * 0.45) if r.kind == "swirl" else (0.1 + k * 0.5)
			var col := Color(1, 1, 1, 0.55 * (1.0 - k))
			for i in 12:
				var a0 := TAU * i / 12.0
				var a1 := TAU * (i + 1) / 12.0
				_seg(c + Vector3(cos(a0), 0, sin(a0)) * rad, c + Vector3(cos(a1), 0, sin(a1)) * rad, col, 0.06, ripples)
		ripples.surface_end()
	if p.state == Player.State.AIM:
		if not have:
			lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			have = true
		# The aim dashes and landing ring keep the same size on screen at every zoom:
		# they're sized for the normal view (ICON_ZOOM) and shrink with the camera.
		var k := _icon_scale()
		var origin := player_model.position + Vector3(0, 0.05, 0)
		var dist: float = p.cast_distance(p.power) / LakeMap.TILE
		var max_d: float = p.cast_distance(1.0) / LakeMap.TILE
		var dir := Vector3(p.aim_dir.x, 0, p.aim_dir.y)
		var gap := 0.4 * k
		var steps := int(max_d / gap)
		for i in steps:
			var d0 := i * gap + gap * 0.5
			var col := Color(1, 1, 1, 0.9) if d0 < dist else Color(1, 1, 1, 0.25)
			var q := origin + dir * d0
			q.y = 0.05
			_seg(q, q + dir * 0.18 * k, col, 0.06 * k)
		var land := origin + dir * dist
		land.y = 0.04
		var water: bool = map.is_water(LakeMap.to_tile(to_px(land))) and not map.frozen
		var mc := Color(0.6, 1.0, 0.7) if water else Color(1.0, 0.5, 0.4)
		var ring := 0.25 * k
		for i in 16:
			var a0 := TAU * i / 16.0
			var a1 := TAU * (i + 1) / 16.0
			_seg(land + Vector3(cos(a0), 0, sin(a0)) * ring, land + Vector3(cos(a1), 0, sin(a1)) * ring, mc, 0.06 * k)
	elif p.state == Player.State.FLIGHT and not p.flight_waiting():
		if not have:
			lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			have = true
		var tip := player_model.rod_tip_position()
		var fp: Vector2 = p.flight_point()
		var t := clampf(p._flight_t / Player.FLIGHT_TIME, 0.0, 1.0)
		var lp := to3(p._flight_from.lerp(p._flight_to, t), 0.1 + sin(t * PI) * 1.5)
		# real fishing line: a hair's width on screen (LINE_PX), whatever the zoom
		_seg(tip, lp, Color(1, 1, 1, 0.6), _px_to_world(LINE_PX) * 0.5)
	if have:
		lines.surface_end()


## Aim icons are drawn at this camera zoom's size; zooming in shrinks them to match.
const ICON_ZOOM := 12.0
## On-screen thickness of the cast line in flight, in pixels.
const LINE_PX := 1.5


func _icon_scale() -> float:
	return camera.size / ICON_ZOOM


## World units covered by `px` screen pixels (orthographic camera, height kept).
func _px_to_world(px: float) -> float:
	var h := camera.get_viewport().get_visible_rect().size.y
	return camera.size / maxf(h, 1.0) * px


## A line segment as a thin camera-facing quad, so it survives the look filters.
func _seg(a: Vector3, b: Vector3, col: Color, w: float = 0.06, into: ImmediateMesh = null) -> void:
	var m := into if into else lines
	var side := (b - a).cross(camera.global_transform.basis.z).normalized() * w
	for v in [a - side, b - side, b + side, a - side, b + side, a + side]:
		m.surface_set_color(col)
		m.surface_add_vertex(v)


## Gives every mesh added since child `from` a key-coloured twin on the occluder layer.
func _occlude_children(from: int) -> void:
	if not Angler.CRISP:
		return
	for i in range(from, get_child_count()):
		_occlude(get_child(i))


func _occlude(n: Node) -> void:
	for c in n.get_children():
		_occlude(c)
	if not (n is MeshInstance3D or n is MultiMeshInstance3D):
		return
	if (n as VisualInstance3D).layers & Angler.OCCLUDER:
		return
	if _occ_mat == null:
		_occ_mat = ShaderMaterial.new()
		_occ_mat.shader = Shader.new()
		_occ_mat.shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nvoid fragment() { ALBEDO = vec3(1.0, 0.0, 1.0); }\n"
	var twin: GeometryInstance3D
	if n is MultiMeshInstance3D:
		twin = MultiMeshInstance3D.new()
		(twin as MultiMeshInstance3D).multimesh = (n as MultiMeshInstance3D).multimesh
	else:
		twin = MeshInstance3D.new()
		(twin as MeshInstance3D).mesh = (n as MeshInstance3D).mesh
	twin.material_override = _occ_mat
	twin.layers = Angler.OCCLUDER
	twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(twin)


## Screen position (canvas coords) above the angler, for the power meter.
func angler_screen_pos() -> Vector2:
	return camera.unproject_position(player_model.position + Vector3(0, 1.1, 0))


# ------------------------------------------------------------ roads, culvert, swamp

## Road deck over the culvert, guardrails along the water, stepping stones down to it,
## cedar-swamp reeds on the bog.
func _build_roadside() -> void:
	var road_chars := "=UZ"
	var deck := BoxMesh.new()
	deck.size = Vector3(1.0, 0.12, 1.0)
	var rail := BoxMesh.new()
	rail.size = Vector3(1.0, 0.07, 0.04)   # stretched between posts
	var post := BoxMesh.new()
	post.size = Vector3(0.05, 0.32, 0.05)
	var stone := CylinderMesh.new()
	stone.top_radius = 0.14
	stone.bottom_radius = 0.17
	stone.height = 0.05
	stone.radial_segments = 6
	stone.rings = 1
	var reed := BoxMesh.new()
	reed.size = Vector3(0.02, 0.4, 0.02)
	var xd := []
	var cd := []
	var xr := []
	var cr := []
	var xpost := []
	var cpost := []
	var xs := []
	var cs := []
	var xreed := []
	var creed := []
	var rail_pts: Array[Vector3] = []
	for y in map.height:
		for x in map.width:
			var t := Vector2i(x, y)
			var c := map.char_at(t)
			if c == "F":   # plank footbridge: three planks across, a post at each end
				for k in 3:
					xd.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 0.4, 0.3)), Vector3(x + 0.5, BRIDGE_H, y + 0.2 + k * 0.3)))
					cd.append(C_PLANK.lightened(_rng.randf_range(-0.05, 0.08)))
				for side in [0.05, 0.95]:
					xpost.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.4, 2.0, 1.4)), Vector3(x + 0.5, BRIDGE_H - 0.1, y + side)))
					cpost.append(C_POST)
			elif c == "K" and HomeBase.premade_rings.has(t):   # the island's old fire ring (other camps you build yourself)
				_build_camp(Vector3(x + 0.5, ground_h(x + 0.5, y + 0.5), y + 0.5), self, false)
			if c == "M":
				for k in 6:
					var p := Vector3(x + _rng.randf(), 0, y + _rng.randf())
					p.y = ground_h(p.x, p.z) + 0.18
					var tilt := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.3))
					xreed.append(Transform3D(tilt, p))
					creed.append((pal["reed"][0] as Color).lerp(pal["reed"][1], _rng.randf()))
	for pair in [[deck, xd, cd], [rail, xr, cr], [post, xpost, cpost], [stone, xs, cs], [reed, xreed, creed]]:
		if not (pair[1] as Array).is_empty():
			_multimesh(pair[0], pair[1], pair[2])


func _near_water(t: Vector2i, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if map.is_water(t + Vector2i(dx, dy)):
				return true
	return false


## The suggested campsite: a canvas tent, a stone fire ring that glows at night, two log seats.
func _build_camp(at: Vector3, parent: Node3D, tent_and_fire: bool) -> void:
	var tent := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.9, 0.6, 1.1)
	tent.mesh = pm
	tent.material_override = _mat(Color(0.24, 0.4, 0.28))   # forest-green canvas, stands out on sand
	tent.position = at + Vector3(-0.35, 0.3, -0.3)
	tent.rotation.y = 0.4
	if tent_and_fire:
		parent.add_child(tent)
		if Angler.CRISP:
			_occlude(tent)
	for i in 8:
		var a := TAU * i / 8.0
		var st := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.07
		sm.radial_segments = 5
		sm.rings = 2
		st.mesh = sm
		st.material_override = _mat(Color(0.5, 0.49, 0.46))
		st.position = at + Vector3(0.5 + cos(a) * 0.16, 0.03, 0.4 + sin(a) * 0.16)
		if parent == self:
			st.position.y = ground_h(st.position.x, st.position.z) + 0.03
		parent.add_child(st)
	for k in 2:
		var lg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 0.5
		cm.radial_segments = 6
		cm.rings = 1
		lg.mesh = cm
		lg.material_override = _mat(Color(0.4, 0.3, 0.2))
		lg.rotation = Vector3(PI / 2, 0, 0)
		var lie := Node3D.new()   # (lying on the ground there, along its slope)
		parent.add_child(lie)
		lie.add_child(lg)
		lg.position.y = 0.055
		var lp := Vector2(at.x + 0.5 + (k * 2 - 1) * 0.38, at.z + 0.4)
		if parent == self:
			rest(lie, lp, 0.0, Vector2(0.06, 0.25))
		else:
			lie.position = Vector3(lp.x, at.y, lp.y)
	if tent_and_fire:
		_add_lamp(at + Vector3(0.5, 0.08, 0.4), 3.0, parent)


# ------------------------------------------------------------ smooth roads and paths

const PIKE_W := 2.8   # one side of the Mass Pike (tools/gen_pike.py)
const LINE_LOOK := {
	"road": [Color(0.31, 0.31, 0.3), 0.06],    # old asphalt
	"lot": [Color(0.34, 0.34, 0.33), 0.03],    # paved parking lot (the 'Gwam ramp)
	"dirt": [Color(0.46, 0.39, 0.29), 0.05],   # fire lane
	"trail": [Color(0.5, 0.43, 0.32), 0.04],   # worn foot path
	"foot": [Color(0.47, 0.39, 0.28), 0.05],   # trails through the woods (Turner Pond)
	"overgrown": [Color(0.42, 0.42, 0.26), 0.06],   # faint side paths, grassed over
	"gravel": [Color(0.38, 0.35, 0.3), 0.1],  # roadside pull-off
	"deer": [Color(0.36, 0.33, 0.22), 0.08],  # a deer trail: trodden ferns and swamp floor
}


## Roads and paths as smooth ribbons along curved center lines (from the layout), draped
## on the ground triangle by triangle (surface_h is the same surface, for feet), lifted over the culvert and the dam; guardrails where a road runs
## by the water; stepping stones down the walk-down trail.
func _build_lines() -> void:
	_find_decks()
	var kept: Dictionary = Loading.kept("lines:" + _map_id())
	if kept.get("key", "") == _map_key:   # (the same lake as last time: same roads)
		_index_corners(kept.corners)
		_add_lines(kept.mesh, kept.paint, kept.mm)
		return
	_find_joins()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paint := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trail_ends: Array[Vector2] = []
	for ln in map.lines:
		if ln.kind == "trail" and (ln.points as PackedVector2Array).size() > 0:
			trail_ends.append((ln.points as PackedVector2Array)[0])
	var rail_posts := {-1: [], 1: []}
	var xr := []
	var cr := []
	var xp := []
	var cp := []
	var xs := []
	var cs := []
	for li in map.lines.size():
		await Loading.breathe()
		var ln: Dictionary = map.lines[li]
		var look: Array = LINE_LOOK.get(ln.kind, LINE_LOOK["trail"])
		var half: float = float(ln.width) * 0.5
		var pts := LakeMap.curve(ln.points, 0.5)
		if pts.size() < 2:
			continue
		var road: bool = ln.kind == "road"
		var one_way: bool = road and _map_id() == "route_turner_onota" and absf(float(ln.width) - PIKE_W) < 0.01
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var was_deck := false
		var prev_cl := Vector3.ZERO
		var prev_cr := Vector3.ZERO
		var last_post := {-1: Vector3.INF, 1: Vector3.INF}
		var dist_along := 0.0
		for i in pts.size():
			if i % Loading.every(48) == 0:
				await Loading.breathe()
			var p := pts[i]
			var tdir := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var side := Vector2(-tdir.y, tdir.x)
			var lp := p + side * half
			var rp := p - side * half
			var l := Vector3(lp.x, _line_h(lp, road), lp.y)
			var r := Vector3(rp.x, _line_h(rp, road), rp.y)
			var shade: float = float(absi(hash(i + int(p.x * 7.0))) % 100) / 100.0 * float(look[1])
			var col: Color = (look[0] as Color).lightened(shade)
			if i > 0:
				if road:
					_drape_road(st, li, [prev_l, l, r, prev_r], col)
					_road_skirt(st, prev_l, l, li)
					_road_skirt(st, r, prev_r, li)
					var deck := _on_deck([prev_l, l, r, prev_r])
					if deck != was_deck and i > 1:   # (closes the hairline where a level piece meets the draped road)
						_road_skirt(st, prev_l, prev_r, li, col)
					was_deck = deck
				else:
					_drape(st, [prev_l, l, r, prev_r], _path_lift(li), false, col)
				if road:
					if _line_stops(li, (pts[i - 1] + p) * 0.5):   # (no center line through an intersection)
						prev_l = l
						prev_r = r
						dist_along += p.distance_to(pts[i - 1])
						continue
					if one_way and posmod(i, 6) >= 2:   # (the Mass Pike: a dashed white line)
						prev_l = l
						prev_r = r
						dist_along += p.distance_to(pts[i - 1])
						continue
					# double yellow center line
					for off in ([0.0] if one_way else [-0.05, 0.05]):
						var a1: Vector2 = pts[i - 1] + Vector2(-((pts[i] - pts[i - 1]).normalized().y), (pts[i] - pts[i - 1]).normalized().x) * off
						var a2: Vector2 = p + side * off
						var w2 := side * 0.025
						var line_col := Color(0.86, 0.86, 0.82) if one_way else Color(0.8, 0.66, 0.24)
						if _on_deck([prev_l, l, r, prev_r]):   # (on the level piece itself, which can stand over the ground under its middle)
							var h1 := (prev_l.y + prev_r.y) * 0.5
							var h2 := (l.y + r.y) * 0.5
							var strip: Array[Vector3] = [Vector3(a1.x + w2.x, h1, a1.y + w2.y), Vector3(a2.x + w2.x, h2, a2.y + w2.y),
									Vector3(a2.x - w2.x, h2, a2.y - w2.y), Vector3(a1.x - w2.x, h1, a1.y - w2.y)]
							_add_fan(paint, strip, 0.012, line_col)
							continue
						_drape(paint, [to_v3(a1 + w2), to_v3(a2 + w2), to_v3(a2 - w2), to_v3(a1 - w2)], ROAD_LIFT + 0.006, true, line_col)
			prev_l = l
			prev_r = r
			if i > 0:
				dist_along += p.distance_to(pts[i - 1])
			# guardrail posts every ~0.8 tiles on a side that runs by the water
			if road:
				for sgn in [-1, 1]:
					var sp: Vector2 = p + side * (half + 0.12) * sgn
					var near_trail := false
					for te in trail_ends:
						if te.distance_to(sp) < 1.4:
							near_trail = true
					if near_trail or _in_other_road(sp, li, 0.25) or not _near_water(Vector2i(floori(sp.x), floori(sp.y)), 2):
						last_post[sgn] = Vector3.INF
						continue
					var post := Vector3(sp.x, _line_h(sp, true), sp.y)
					if last_post[sgn] == Vector3.INF or (last_post[sgn] as Vector3).distance_to(post) > 0.8:
						var rusty := _near_dam(Vector2i(floori(sp.x), floori(sp.y)))   # Old Fall River Rd: rusted brown rail
						# (the road stands a little over the ground beside it: down to that)
						var foot := clampf(post.y - ground_h(sp.x, sp.y) + 0.02, 0.01, 0.3)
						xp.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, (0.31 + foot) / 0.32, 1.0)), post + Vector3(0, (0.31 - foot) * 0.5, 0)))
						cp.append(Color(0.33, 0.2, 0.12) if rusty else Color(0.5, 0.51, 0.5))
						if last_post[sgn] != Vector3.INF:
							var a3: Vector3 = last_post[sgn]
							var dd := post - a3
							var len := dd.length()
							if len < 1.6:
								var fwd := dd / len
								var sd := fwd.cross(Vector3.UP).normalized()
								xr.append(Transform3D(Basis(fwd * len, Vector3.UP, sd), (a3 + post) * 0.5 + Vector3(0, 0.26, 0)))
								cr.append(Color(0.42, 0.2, 0.1) if rusty else Color(0.6, 0.62, 0.62))
						last_post[sgn] = post
			elif ln.kind == "trail" and i % 1 == 0:
				var sp2 := p + side * randf_range(-0.15, 0.15)
				if map.path_at(sp2, 0.25) == LakeMap.ON_ROAD:   # (the stones stop at the edge of a road)
					continue
				xs.append(Transform3D(Basis(Vector3.UP, randf() * TAU), Vector3(sp2.x, surface_h(sp2.x, sp2.y) - 0.015, sp2.y)))
				cs.append(Color(0.62, 0.6, 0.56))
	await Loading.breathe()
	_build_corners(st)
	st.generate_normals()
	var road_mesh := st.commit()
	paint.generate_normals()
	var paint_mesh := paint.commit()
	var rail := BoxMesh.new()
	rail.size = Vector3(1.0, 0.07, 0.04)
	var postm := BoxMesh.new()
	postm.size = Vector3(0.05, 0.32, 0.05)
	var stone := CylinderMesh.new()
	stone.top_radius = 0.14
	stone.bottom_radius = 0.17
	stone.height = 0.05
	stone.radial_segments = 6
	stone.rings = 1
	var mm := [[rail, xr, cr], [postm, xp, cp], [stone, xs, cs]]
	Loading.keep_put("lines:" + _map_id(), {"key": _map_key, "mesh": road_mesh, "paint": paint_mesh, "mm": mm, "corners": _road_corners})
	_add_lines(road_mesh, paint_mesh, mm)


# ---- where roads meet
# Every road lies at the same height, so two that overlapped used to fight over the same
# pixels. Each is now cut away where an earlier one already lies, the inside corners are
# rounded off, and the center line stops at the crossing.

const JOIN_CELL := 2.0
const CORNER_R := 1.1           # the rounding of an intersection's inside corners (tiles)
const CORNER_REACH := 10.0      # how far from the crossing two roads can still be merging
var _join_grid := {}            # Vector2i cell -> [[line, slice outline, a, b, half], ...]
var _join_ends := {}            # line -> [[other line, point], ...]: where it ends on another road
var _joins: Array = []          # [point, line, line]
var _road_corners: Array = []   # the rounded corners' outlines
var _corner_cells := {}         # Vector2i tile -> the corners touching it


func _find_joins() -> void:
	_join_grid = {}
	_join_ends = {}
	_joins = []
	var curves := {}
	for li in map.lines.size():
		if map.lines[li].kind != "road":
			continue
		var half: float = float(map.lines[li].width) * 0.5
		var pts := LakeMap.curve(map.lines[li].points, 0.5)
		if pts.size() < 2:
			continue
		curves[li] = pts
		var pl := Vector2.ZERO
		var pr := Vector2.ZERO
		for i in pts.size():
			var side := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			side = Vector2(-side.y, side.x) * half
			if i > 0:
				_join_put([li, PackedVector2Array([pl, pts[i] + side, pts[i] - side, pr]), pts[i - 1], pts[i], half])
			pl = pts[i] + side
			pr = pts[i] - side
	for li: int in curves:
		var pts: PackedVector2Array = curves[li]
		for e: Vector2 in [pts[0], pts[-1]]:
			var seen := {}
			for s: Array in _join_near(e, 0.3):
				if s[0] == li or seen.has(s[0]):
					continue
				seen[s[0]] = true
				if not _join_ends.has(li):
					_join_ends[li] = []
				_join_ends[li].append([s[0], e])
				_add_join(e, li, s[0])
		for i in range(1, pts.size()):
			for s: Array in _join_near((pts[i - 1] + pts[i]) * 0.5, 0.0):
				if s[0] < li:
					var x = Geometry2D.segment_intersects_segment(pts[i - 1], pts[i], s[2], s[3])
					if x != null:
						_add_join(x, li, s[0])


func _add_join(p: Vector2, a: int, b: int) -> void:
	for j in _joins:
		if (j[0] as Vector2).distance_to(p) < 1.0 and mini(j[1], j[2]) == mini(a, b) and maxi(j[1], j[2]) == maxi(a, b):
			return
	_joins.append([p, a, b])


func _join_put(s: Array) -> void:
	var lo: Vector2 = s[1][0]
	var hi := lo
	for p: Vector2 in s[1]:
		lo = lo.min(p)
		hi = hi.max(p)
	for y in range(floori(lo.y / JOIN_CELL), floori(hi.y / JOIN_CELL) + 1):
		for x in range(floori(lo.x / JOIN_CELL), floori(hi.x / JOIN_CELL) + 1):
			var c := Vector2i(x, y)
			if not _join_grid.has(c):
				_join_grid[c] = []
			_join_grid[c].append(s)


## The road slices that reach within `pad` of `p`.
func _join_near(p: Vector2, pad: float) -> Array:
	var out: Array = []
	var lo := ((p - Vector2.ONE * maxf(pad, 0.0)) / JOIN_CELL).floor()
	var hi := ((p + Vector2.ONE * maxf(pad, 0.0)) / JOIN_CELL).floor()
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			for s: Array in _join_grid.get(Vector2i(x, y), []):
				if Geometry2D.get_closest_point_to_segment(p, s[2], s[3]).distance_to(p) <= float(s[4]) + pad:
					out.append(s)
	return out


func _in_other_road(p: Vector2, li: int, pad: float) -> bool:
	return _join_near(p, pad).any(func(s): return s[0] != li)


## True where road `li`'s center line breaks off at `p`: inside another road, unless that
## one only comes up to this one and ends.
func _line_stops(li: int, p: Vector2) -> bool:
	for s: Array in _join_near(p, 0.15):
		if s[0] == li:
			continue
		var ends_here := false
		for e: Array in _join_ends.get(s[0], []):
			if e[0] == li and (e[1] as Vector2).distance_to(p) < CORNER_REACH:
				ends_here = true
		if not ends_here:
			return true
	return false


## One slice of a road, without the parts an earlier road already covers.
func _drape_road(st: SurfaceTool, li: int, quad: Array, col: Color) -> void:
	var flat := PackedVector2Array()
	var mid := Vector2.ZERO
	for v: Vector3 in quad:
		flat.append(Vector2(v.x, v.z))
		mid += Vector2(v.x, v.z) * 0.25
	var over: Array = []
	for s: Array in _join_near(mid, mid.distance_to(flat[0]) + 0.1):
		if s[0] < li and not over.has(s[1]) and not Geometry2D.intersect_polygons(flat, s[1]).is_empty():
			over.append(s[1])
	if over.is_empty():
		_drape(st, quad, ROAD_LIFT, true, col)
		return
	# (a hair lower under the seam, so no ground shows through between the two)
	_drape(st, quad, ROAD_LIFT - 0.012, true, col)
	_drape_pieces(st, _cut_away([flat], over), col)


func _cut_away(pieces: Array, over: Array) -> Array:
	for o: PackedVector2Array in over:
		var left: Array = []
		for pc: PackedVector2Array in pieces:
			for c: PackedVector2Array in Geometry2D.clip_polygons(pc, o):
				if not Geometry2D.is_polygon_clockwise(c) and _area(c) > 0.0005:
					left.append(c)
		pieces = left
	return pieces


func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return absf(a) * 0.5


## Any flat outlines, laid on the ground as asphalt.
func _drape_pieces(st: SurfaceTool, pieces: Array, col: Color) -> void:
	for pc: PackedVector2Array in pieces:
		var t := Geometry2D.triangulate_polygon(pc)
		for i in range(0, t.size(), 3):
			_drape(st, [to_v3(pc[t[i]]), to_v3(pc[t[i + 1]]), to_v3(pc[t[i + 2]])], ROAD_LIFT, true, col)


## The side of a road down to the ground, except where it runs into another road.
func _road_skirt(st: SurfaceTool, a: Vector3, b: Vector3, li: int, col := Color(0.45, 0.44, 0.4)) -> void:
	if _in_other_road(Vector2(a.x + b.x, a.z + b.z) * 0.5, li, -0.02):
		return
	var dn := Vector3(0, 0.18, 0)
	for v in [a, a - dn, b - dn, a, b - dn, b]:
		st.set_color(col)
		st.add_vertex(v)


## The rounded inside corners of every intersection, and the outside of a bend where two
## roads meet end to end.
func _build_corners(st: SurfaceTool) -> void:
	_road_corners = []
	for j in _joins:
		var at: Vector2 = j[0]
		if _is_pike(j[1]) or _is_pike(j[2]):
			continue
		var near: Array = []
		for s: Array in _join_near(at, CORNER_REACH):
			if (s[0] == j[1] or s[0] == j[2]) and not near.has(s[1]):
				near.append(s[1])
		var ends := 0
		for k in [[j[1], j[2]], [j[2], j[1]]]:
			for e: Array in _join_ends.get(k[0], []):
				if e[0] == k[1] and (e[1] as Vector2).distance_to(at) < 0.5:
					ends += 1
		var shape: Array = near.duplicate()
		if ends == 2:   # end to end: round off the elbow
			var disc := PackedVector2Array()
			var rad := minf(float(map.lines[j[1]].width), float(map.lines[j[2]].width)) * 0.5
			for k in 24:
				disc.append(at + Vector2.from_angle(TAU * k / 24.0) * rad)
			shape.append(disc)
		var fill: Array = []
		for u: PackedVector2Array in _merged(shape):
			# (worked out much larger than life: the rounding's steps are a fixed size)
			var up := Transform2D.IDENTITY.scaled(Vector2.ONE * 50.0)
			for big: PackedVector2Array in Geometry2D.offset_polygon(up * u, CORNER_R * 50.0, Geometry2D.JOIN_ROUND):
				if not Geometry2D.is_polygon_clockwise(big):
					for sm: PackedVector2Array in Geometry2D.offset_polygon(big, -CORNER_R * 50.0, Geometry2D.JOIN_ROUND):
						fill.append(up.affine_inverse() * sm)
		var others: Array = near.duplicate()
		for s: Array in _join_near(at, CORNER_REACH):   # (any third road through here)
			if s[0] != j[1] and s[0] != j[2]:
				others.append(s[1])
		for c: PackedVector2Array in _cut_away(fill, others + _road_corners):
			var far := false
			for p in c:
				far = far or p.distance_to(at) > CORNER_REACH - 0.6
			if far or _area(c) < 0.01:
				continue
			_road_corners.append(c)
			_drape_pieces(st, [c], (LINE_LOOK.road[0] as Color).lightened(0.03))
			for i in c.size():
				var a := c[i]
				var b := c[(i + 1) % c.size()]
				_road_skirt(st, Vector3(b.x, _line_h(b, true), b.y), Vector3(a.x, _line_h(a, true), a.y), -1)
	_index_corners(_road_corners)


func _is_pike(li: int) -> bool:
	return _map_id() == "route_turner_onota" and absf(float(map.lines[li].width) - PIKE_W) < 0.01


## Overlapping outlines joined into as few as they make.
func _merged(polys: Array) -> Array:
	var out: Array = []
	for q: PackedVector2Array in polys:
		var cur := q
		var apart: Array = []
		for o: PackedVector2Array in out:
			var solid: Array = []
			for m: PackedVector2Array in Geometry2D.merge_polygons(cur, o):
				if not Geometry2D.is_polygon_clockwise(m):
					solid.append(m)
			if solid.size() == 1:
				cur = solid[0]
			else:
				apart.append(o)
		apart.append(cur)
		out = apart
	return out


func _index_corners(corners: Array) -> void:
	_road_corners = corners
	_corner_cells = {}
	for c: PackedVector2Array in corners:
		var lo := c[0]
		var hi := c[0]
		for p in c:
			lo = lo.min(p)
			hi = hi.max(p)
		for y in range(floori(lo.y), floori(hi.y) + 1):
			for x in range(floori(lo.x), floori(hi.x) + 1):
				var t := Vector2i(x, y)
				if not _corner_cells.has(t):
					_corner_cells[t] = []
				_corner_cells[t].append(c)


func _on_corner(p: Vector2) -> bool:
	for c: PackedVector2Array in _corner_cells.get(Vector2i(floori(p.x), floori(p.y)), []):
		if Geometry2D.is_point_in_polygon(p, c):
			return true
	return false


func _on_deck(quad: Array) -> bool:
	return not _decks.is_empty() and quad.all(func(v): return _deck_h(Vector2(v.x, v.z)) > -50.0)


## The roads and paths' meshes into the world, with the guardrails and stepping stones.
func _add_lines(road_mesh: Mesh, paint_mesh: Mesh, mm: Array) -> void:
	lines_mesh = MeshInstance3D.new()
	lines_mesh.mesh = road_mesh
	lines_mesh.material_override = _vc_material()
	# (part of the ground: a road that threw a shadow would look like a strip floating over it)
	lines_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lines_mesh)
	_deck_shadows()
	var pm := MeshInstance3D.new()
	pm.mesh = paint_mesh
	pm.material_override = _vc_material()
	pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pm)
	for pair in mm:
		if not (pair[1] as Array).is_empty():
			_multimesh(pair[0], pair[1], pair[2])


## The bridges' shadows on the water: their decks again, a little under the road, seen only by the sun.
func _deck_shadows() -> void:
	if _decks.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for d in _decks:
		var a: Vector2 = d[0]
		var b: Vector2 = d[1]
		var side := (b - a).normalized().orthogonal() * float(d[4])
		var q := [Vector3(a.x + side.x, d[2], a.y + side.y), Vector3(b.x + side.x, d[3], b.y + side.y),
				Vector3(b.x - side.x, d[3], b.y - side.y), Vector3(a.x - side.x, d[2], a.y - side.y)]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.add_vertex(q[i] - Vector3(0, 0.15, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _vc_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(mi)


## Near the dam (Old Fall River Rd), where the guardrail is old rusted steel.
func _near_dam(t: Vector2i) -> bool:
	for dy in range(-6, 7):
		for dx in range(-16, 17):
			if map.char_at(t + Vector2i(dx, dy)) == "Z":
				return true
	return false


func _line_h(p: Vector2, road: bool) -> float:
	var h := ground_h(p.x, p.y)
	if road:
		var dk := _deck_h(p)
		if dk > -50.0:
			return dk + ROAD_LIFT
	return maxf(h, ROAD_MIN_H) + ROAD_LIFT if road else h + PATH_LIFT


## The deck height at `p` if it is on a bridge (without ROAD_LIFT), else -100.
func _deck_h(p: Vector2) -> float:
	for d in _decks:
		var a: Vector2 = d[0]
		var ab: Vector2 = d[1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if (a + ab * t).distance_to(p) <= float(d[4]) + 0.35:
			return maxf(lerpf(float(d[2]), float(d[3]), t), ground_h(p.x, p.y))
	return -100.0


## Finds the bridge decks (see _decks) along every road line.
func _find_decks() -> void:
	_decks.clear()
	for ln in map.lines:
		if ln.kind != "road":
			continue
		var pts := LakeMap.curve(ln.points, 0.5)
		var half: float = float(ln.width) * 0.5
		var i := 0
		while i < pts.size():
			if ground_h(pts[i].x, pts[i].y) >= ROAD_MIN_H:
				i += 1
				continue
			var j := i
			while j + 1 < pts.size() and ground_h(pts[j + 1].x, pts[j + 1].y) < ROAD_MIN_H:
				j += 1
			var a := i - 1
			var b := j + 1
			i = j + 1
			if a < 0 or b >= pts.size():
				continue
			# out past the banks' slope, to where the road is back at its usual height
			for n in 14:
				if a > 0 and ground_h(pts[a - 1].x, pts[a - 1].y) > ground_h(pts[a].x, pts[a].y) - 0.02:
					a -= 1
				if b < pts.size() - 1 and ground_h(pts[b + 1].x, pts[b + 1].y) > ground_h(pts[b].x, pts[b].y) - 0.02:
					b += 1
			var span := 0.0
			for k in range(a, b):
				span += pts[k].distance_to(pts[k + 1])
			if span < DECK_MIN_SPAN:
				continue
			var ha := maxf(ground_h(pts[a].x, pts[a].y), ROAD_MIN_H)
			var hb := maxf(ground_h(pts[b].x, pts[b].y), ROAD_MIN_H)
			var run := 0.0
			for k in range(a, b):
				var seg := pts[k].distance_to(pts[k + 1])
				_decks.append([pts[k], pts[k + 1], lerpf(ha, hb, run / span), lerpf(ha, hb, (run + seg) / span), half])
				run += seg


## What's been draped into `st` as part of the ground: lit like it, with no shadow of its own.
func ground_paint(st: SurfaceTool) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _vc_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func to_v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


## Lays a flat quad (its x and z) over the ground: cut along the ground's own triangles, so
## it follows every facet and nothing pokes through. A road stays at deck height over low spots.
func _drape(st: SurfaceTool, quad: Array, lift: float, road: bool, col: Color) -> void:
	var flat := PackedVector2Array()
	for v: Vector3 in quad:
		flat.append(Vector2(v.x, v.z))
	if road and not _decks.is_empty():   # on a bridge: one level quad, not draped
		var deck: Array[Vector3] = []
		for f in flat:
			var dk := _deck_h(f)
			if dk < -50.0:
				break
			deck.append(Vector3(f.x, dk, f.y))
		if deck.size() == flat.size():
			_add_fan(st, deck, lift, col)
			return
	var lo := flat[0]
	var hi := flat[0]
	for f in flat:
		lo = lo.min(f)
		hi = hi.max(f)
	for ty in range(maxi(floori(lo.y) - 1, -MARGIN), mini(floori(hi.y) + 1, map.height + MARGIN - 1) + 1):
		for tx in range(maxi(floori(lo.x) - 1, -MARGIN), mini(floori(hi.x) + 1, map.width + MARGIN - 1) + 1):
			var k := _tile_i(tx, ty)
			for i in [k, k + 3]:
				var tri := Vector3i(_tile_tri[i], _tile_tri[i + 1], _tile_tri[i + 2])
				var face := PackedVector2Array()
				for c in [tri.x, tri.y, tri.z]:
					face.append(Vector2(_corner_p[c].x, _corner_p[c].z))
				for piece: PackedVector2Array in Geometry2D.intersect_polygons(flat, face):
					var pts: Array[Vector3] = []
					for p in piece:
						pts.append(Vector3(p.x, _tri_h(tri, p.x, p.y), p.y))
					if road:
						_add_fan(st, _cut_at(pts, ROAD_MIN_H, true), lift, col)
						_add_fan(st, _cut_at(pts, ROAD_MIN_H, false), lift, col)
					else:
						_add_fan(st, pts, lift, col)


## The part of a polygon above height `h` as it is, or the part below it raised to `h`.
func _cut_at(pts: Array[Vector3], h: float, above: bool) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if (a.y >= h) == above:
			out.append(Vector3(a.x, maxf(a.y, h), a.z))
		if (a.y >= h) != (b.y >= h):
			out.append(a.lerp(b, (h - a.y) / (b.y - a.y)))
	return out


func _add_fan(st: SurfaceTool, pts: Array[Vector3], lift: float, col: Color) -> void:
	var up := Vector3(0, lift, 0)
	for i in range(1, pts.size() - 1):
		var a := pts[0]
		var b := pts[i]
		var c := pts[i + 1]
		var area := (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
		if absf(area) < 0.000001:
			continue
		for v: Vector3 in ([a, b, c] if area < 0.0 else [a, c, b]):
			st.set_color(col)
			st.add_vertex(v + up)


# ------------------------------------------------------------ your camp and traps

var _trap_node: Node3D


## Your tent (and the fire rings, the fire and the home you build) are drawn by HomeProps.
func refresh_camp() -> void:
	if home:
		home._refresh_built()


func refresh_traps() -> void:
	if _trap_node:
		_trap_node.queue_free()
	_trap_node = Node3D.new()
	add_child(_trap_node)
	for tr in Camp.traps_here():
		var t: Vector2i = tr.tile
		# the float marking the trap line, on the water just off the bank
		var best := Vector3(t.x + 0.5, 0.0, t.y + 0.5)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if map.is_water(t + d):
				best = Vector3(t.x + d.x + 0.5, 0.02, t.y + d.y + 0.5)
				break
		var buoy := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.07
		sm.height = 0.12
		buoy.mesh = sm
		buoy.material_override = _mat(Color(0.85, 0.5, 0.15))
		buoy.position = best
		_trap_node.add_child(buoy)
		var stake := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.025
		cm.height = 0.4
		stake.mesh = cm
		stake.material_override = _mat(C_POST)
		stake.position = Vector3(t.x + 0.5, ground_h(t.x + 0.5, t.y + 0.5) + 0.2, t.y + 0.5)
		_trap_node.add_child(stake)



# ------------------------------------------------------------ buildings on the hill

## The little white church and the houses along the roads, facing the street.
func _build_props() -> void:
	# the same lake again: the houses, driveways and cars from last time, copied (the kit
	# builds every house's mesh by hand, the slowest part of a town), with the lots they
	# took and the tiles they moved (Loading.cache)
	var key := "%s:%d" % [_map_key, WorldClock.season]
	var kept: Dictionary = Loading.kept("props:" + _map_id())
	if kept.get("key", "") == key:
		for n: Node in kept.nodes:
			add_child(n.duplicate())
		_lots.append_array(kept.lots.duplicate(true))
		for y: int in kept.rows:
			map.chars[y] = kept.rows[y]
		return
	var n0 := get_child_count()
	var lots0 := _lots.size()
	var chars0: PackedStringArray = PackedStringArray(map.chars)
	await _place_props()
	var nodes: Array = []
	for i in range(n0, get_child_count()):
		var c := get_child(i)
		if not c.is_queued_for_deletion():
			nodes.append(c.duplicate())
	var rows := {}
	for y in map.chars.size():
		if y >= chars0.size() or map.chars[y] != chars0[y]:
			rows[y] = map.chars[y]
	Loading.keep_put("props:" + _map_id(), {"key": key, "nodes": nodes,
			"lots": _lots.slice(lots0).duplicate(true), "rows": rows})


func _place_props() -> void:
	for pr in map.props:
		await Loading.breathe()
		var pos: Vector2 = pr.pos
		var root := Node3D.new()
		root.position = Vector3(pos.x, ground_h(pos.x, pos.y), pos.y)
		root.rotation.y = float(pr.angle)
		add_child(root)
		if pr.kind == "church":
			_church(pos, root)
		else:
			_house(pos, root)


## Houses come from the kit (scripts/iso/town_kit.gd: cape, saltbox, ranch, colonial, each
## house its own colours and details), turned so the front door and the driveway face the
## nearest street whatever angle the map gave (Booker: most faced away from their road).
## Some have a car in the drive.
const TownKit := preload("res://scripts/iso/town_kit.gd")
const HOUSE_STYLES := ["cape", "cape", "cape", "colonial", "colonial", "ranch", "ranch", "saltbox"]
const HOUSE_SCALE := 1.35       # (Booker: they read small beside the angler; door about 0.9 vs his 0.78)
const STREET_MAX_WIDTH := 4.0   # (houses don't front onto a divided highway like Route 25)
var _streets: Array = []        # [curve points, half width] per street a house can face


## The white church (TownKit.church), its door and steps turned to the nearest street
## (Booker: it stood sideways), set back behind a front walk and clear of the houses.
func _church(pos: Vector2, root: Node3D) -> void:
	var c := TownKit.church(WorldClock.season == 3)
	c.scale = Vector3.ONE * HOUSE_SCALE
	c.set_meta("scale", HOUSE_SCALE)
	root.add_child(c)
	LookMask.tag(c)
	var pos0 := pos
	var road := nearest_street(pos)
	if not road.is_empty():
		var to: Vector2 = road.point - pos
		root.rotation.y = atan2(to.x, to.y)
		var fwd := Vector2(sin(root.rotation.y), cos(root.rotation.y))
		var right := Vector2(fwd.y, -fwd.x)
		var e: Rect2 = c.get_meta("extent")
		var gap := to.length() - float(road.half) - e.end.y * HOUSE_SCALE
		if gap < 0.5:
			pos -= fwd * (0.5 - gap)
		var first := pos
		var placed := false
		for back in [0.0, 0.5, 1.0, 1.5]:
			for slide in [0.0, 0.6, -0.6, 1.2, -1.2]:
				var p2: Vector2 = first - fwd * float(back) + right * float(slide)
				if _lot_free(_lot_rect(p2, root.rotation.y, c)):
					pos = p2
					placed = true
					break
			if placed:
				break
		if not placed:
			pos = first
	_lots.append(_lot_rect(pos, root.rotation.y, c))
	root.position = Vector3(pos.x, ground_h(pos.x, pos.y), pos.y)
	var ec: Rect2 = c.get_meta("extent_core")
	ec = Rect2(ec.position * HOUSE_SCALE, ec.size * HOUSE_SCALE)
	var ax := Vector2(cos(root.rotation.y), -sin(root.rotation.y))
	var az := Vector2(sin(root.rotation.y), cos(root.rotation.y))
	var cc := ec.get_center()
	_move_lot_tiles(pos0, [pos + ax * cc.x + az * cc.y, ax, az, ec.size * 0.5], 2.6)


func _house(pos: Vector2, root: Node3D, attempt := 0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash(Vector2i(roundi(pos.x * 10.0), roundi(pos.y * 10.0)))) + attempt * 7919
	var style: String = HOUSE_STYLES[rng.randi() % HOUSE_STYLES.size()]
	if attempt > 0:
		style = ["colonial", "saltbox", "cape"][attempt % 3]   # (narrower ones for a tight lot)
	var h := TownKit.house(style, rng, WorldClock.season == 3)
	LookMask.tag(h)
	# a tight lot (the map spaces some houses 4 tiles apart): no driveway, then a size smaller
	var compact := attempt >= 2
	var hs := HOUSE_SCALE * (0.85 if attempt >= 3 else 1.0)
	h.scale = Vector3.ONE * hs
	h.set_meta("scale", hs)
	if compact:
		h.set_meta("extent", h.get_meta("extent_core"))
	root.add_child(h)
	var road := nearest_street(pos)
	if road.is_empty():
		_lots.append(_lot_rect(pos, root.rotation.y, h))
		return
	var pos0 := pos
	var to: Vector2 = road.point - pos
	root.rotation.y = atan2(to.x, to.y)
	var size: Vector2 = h.get_meta("size") * hs
	var fwd := Vector2(sin(root.rotation.y), cos(root.rotation.y))
	var right := Vector2(fwd.y, -fwd.x)
	# a front yard: set back from the street if its steps would be on the road
	var gap := to.length() - float(road.half) - size.y * 0.5
	if gap < 0.8:
		pos -= fwd * (0.8 - gap)
	# room of its own (Booker: no overlapping): slide along the street or back a little
	# until it clears the houses already built and every road; still no room: a narrower
	# house, then no driveway, then a size smaller, and at last an empty lot
	var placed := false
	for back in [0.0, 0.6, 1.2]:
		for slide in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, 2.4, -2.4]:
			var p2: Vector2 = pos - fwd * float(back) + right * float(slide)
			var lot := _lot_rect(p2, root.rotation.y, h)
			if _lot_free(lot):
				pos = p2
				_lots.append(lot)
				placed = true
				break
		if placed:
			break
	if not placed:
		if attempt < 4:
			h.free()
			_house(pos0, root, attempt + 1)
		else:
			_move_lot_tiles(pos0, [])   # (no room at all: an empty lot you can walk across)
			root.queue_free()
		return
	root.position = Vector3(pos.x, ground_h(pos.x, pos.y), pos.y)
	_move_lot_tiles(pos0, [pos, right, fwd, size * 0.5])
	if compact:
		return
	# the driveway: from beside the house straight out to the street's edge
	var start := pos + right * float(h.get_meta("drive_x")) * hs + fwd * (size.y * 0.5 - 0.35)
	# (straight out the front until it meets a street's edge)
	var dir := fwd
	var length := 0.0
	while length < 9.0:
		var r2 := nearest_street(start + dir * length)
		if (r2.point as Vector2).distance_to(start + dir * length) <= float(r2.half):
			break
		length += 0.25
	if length < 0.4 or length >= 9.0:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := Vector2(dir.y, -dir.x) * 0.31
	var col := Color(0.34, 0.34, 0.35) if rng.randf() < 0.6 else Color(0.6, 0.56, 0.47)
	var step := 0.5
	var k := 0.0
	while k < length:
		var seg := minf(step, length - k)
		var a := start + dir * k
		var b := start + dir * (k + seg)
		_drape(st, [to_v3(a + half_w), to_v3(b + half_w), to_v3(b - half_w), to_v3(a - half_w)], 0.012, false, col)
		k += step
	add_child(ground_paint(st))
	if length > 2.4 and rng.randf() < 0.5:
		var kinds := ["sedan", "sedan", "wagon", "pickup", "pickup"]
		var car := TownKit.car(kinds[rng.randi() % kinds.size()], rng)
		LookMask.tag(car)
		car.scale = Vector3.ONE * BOAT_SCALE
		var at := start + dir * 1.25
		rest(car, at, atan2(-dir.x, -dir.y), Vector2(0.35, 0.7), 0.012)   # nosed in toward the house
		add_child(car)


## The map blocks walking on a house's "X" tiles; a house moved off them (turned to its
## street, set back, slid over for room) takes its blocking with it: the old tiles go back
## to yard, the tiles under the house itself become "X". `body` = [centre, x, z, half size].
func _move_lot_tiles(orig: Vector2, body: Array, clear_r := 1.4) -> void:
	var c := Vector2i(orig.floor())
	var cr := int(ceil(clear_r))
	for dy in range(-cr, cr + 1):
		for dx in range(-cr, cr + 1):
			var t := c + Vector2i(dx, dy)
			if (Vector2(t) + Vector2(0.5, 0.5)).distance_to(orig) < clear_r and map.char_at(t) == "X":
				_set_char(t, ".")
	if body.is_empty():
		return
	var reach := int(ceil(body[3].length())) + 1
	var bc := Vector2i((body[0] as Vector2).floor())
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var t := bc + Vector2i(dx, dy)
			var d: Vector2 = Vector2(t) + Vector2(0.5, 0.5) - body[0]
			if absf(d.dot(body[1])) < body[3].x - 0.2 and absf(d.dot(body[2])) < body[3].y - 0.2 and map.char_at(t) == ".":
				_set_char(t, "X")


func _set_char(t: Vector2i, c: String) -> void:
	if t.y < 0 or t.y >= map.chars.size() or t.x < 0 or t.x >= map.chars[t.y].length():
		return
	var row: String = map.chars[t.y]
	map.chars[t.y] = row.substr(0, t.x) + c + row.substr(t.x + 1)


## A house's ground plan in the world: [centre, x axis, z axis, half extents] (tiles).
func _lot_rect(p: Vector2, yaw: float, h: Node3D) -> Array:
	var e: Rect2 = h.get_meta("extent")
	var k: float = h.get_meta("scale", HOUSE_SCALE)
	e = Rect2(e.position * k, e.size * k)
	var ax := Vector2(cos(yaw), -sin(yaw))
	var az := Vector2(sin(yaw), cos(yaw))
	var c := e.get_center()
	return [p + ax * c.x + az * c.y, ax, az, e.size * 0.5]


## Clear of the other lots (separating axes) and of every road (corners, edge midpoints).
func _lot_free(lot: Array) -> bool:
	for o in _lots:
		var apart := false
		for axis in [lot[1], lot[2], o[1], o[2]]:
			var d := absf((lot[0] - o[0]).dot(axis))
			var ra: float = absf((lot[1] as Vector2).dot(axis)) * lot[3].x + absf((lot[2] as Vector2).dot(axis)) * lot[3].y
			var rb: float = absf((o[1] as Vector2).dot(axis)) * o[3].x + absf((o[2] as Vector2).dot(axis)) * o[3].y
			if d > ra + rb + 0.15:
				apart = true
				break
		if not apart:
			return false
	for sx in [-1.0, 0.0, 1.0]:
		for sz in [-1.0, 0.0, 1.0]:
			var q: Vector2 = lot[0] + lot[1] * lot[3].x * sx + lot[2] * lot[3].y * sz
			if _on_road(q):
				return false
	return true


## Whether p is on any road (the highway too), from the same spatial index as the streets.
func _on_road(p: Vector2) -> bool:
	for seg in _road_segs_near(p):
		if Geometry2D.get_closest_point_to_segment(p, seg[0], seg[1]).distance_to(p) < float(seg[2]) + 0.1:
			return true
	return false


const ROAD_CELL := 8.0
var _road_grid := {}           # Vector2i cell -> [[a, b, half, is street], ...]
var _lots: Array = []          # ground plans of the houses (and church) built so far


func _road_segs_near(p: Vector2) -> Array:
	if _road_grid.is_empty():
		for ln in map.lines:
			if not (ln.kind in ["road", "dirt"]):
				continue
			var half := float(ln.width) * 0.5
			var street := float(ln.width) < STREET_MAX_WIDTH
			var pts := LakeMap.curve(ln.points, 0.5)
			for i in pts.size() - 1:
				var seg := [pts[i], pts[i + 1], half, street]
				var lo := Vector2i(((pts[i].min(pts[i + 1]) - Vector2.ONE * (half + 0.5)) / ROAD_CELL).floor())
				var hi := Vector2i(((pts[i].max(pts[i + 1]) + Vector2.ONE * (half + 0.5)) / ROAD_CELL).floor())
				for cy in range(lo.y, hi.y + 1):
					for cx in range(lo.x, hi.x + 1):
						var key := Vector2i(cx, cy)
						if not _road_grid.has(key):
							_road_grid[key] = []
						_road_grid[key].append(seg)
		_road_grid[Vector2i(-99999, -99999)] = []   # (built, even on a map with no roads)
	return _road_grid.get(Vector2i((p / ROAD_CELL).floor()), [])


## The nearest point on a street (a road or dirt road a house could front onto) to p:
## {"point", "half"} or {} if the map has none.
func nearest_street(p: Vector2) -> Dictionary:
	if _streets.is_empty():
		for ln in map.lines:
			if ln.kind in ["road", "dirt"] and float(ln.width) < STREET_MAX_WIDTH:
				_streets.append([LakeMap.curve(ln.points, 0.5), float(ln.width) * 0.5])
	var best := {}
	var best_d := INF
	for s in _streets:
		var pts: PackedVector2Array = s[0]
		for i in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
			var d := p.distance_squared_to(q)
			if d < best_d:
				best_d = d
				best = {"point": q, "half": s[1]}
	return best


## Walls and a gable roof.
func _building(root: Node3D, size: Vector3, wall: Color, roof_c: Color, roof_h: float) -> void:
	_box(root, size, Vector3(0, size.y * 0.5, 0), wall)
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(size.x + 0.2, roof_h, size.z + 0.2)
	roof.mesh = pm
	roof.material_override = _mat(roof_c)
	roof.position = Vector3(0, size.y + roof_h * 0.5, 0)
	root.add_child(roof)



## The canoe out of the water: turned over on the ground where it was left, or up over
## the angler's head on a portage.
## Carrying the canoe (tools/blender/build_canoe.py), in canoe metres: he walks under its
## middle (Booker, 2026-12-21: centered, not toward one end), on his shoulders this far
## under the hull's rim line (the yoke's height once turned over).
const YOKE_AT := 0.0
const YOKE_UNDER := 0.381


func _beached_boat(b: Boat, ppos: Vector3) -> void:
	if not (b.ashore or b.carried):
		return
	var at := to3(b.position)
	var rim := 0.56 * BOAT_SCALE   # (the gunwales, under the hull once it's turned over)
	if b.carried and is_canoe():
		# the yoke on his shoulders (AnglerPose works out where they are each frame), the
		# canoe turned with him so his hands stay on the gunwales
		var yaw: float = player_model.rotation.y - PI / 2.0
		boat_model.rotation = Vector3(PI, yaw, 0.0)   # keel up, bow ahead of him
		var fwd := Basis.from_euler(boat_model.rotation) * Vector3.RIGHT
		var yoke: Vector3 = player_model.skeleton.global_transform * player_model.pose.yoke
		boat_model.position = yoke + Vector3(0, YOKE_UNDER * BOAT_SCALE, 0) - fwd * (YOKE_AT * BOAT_SCALE)
	else:
		if b.carried:
			at = ppos + Vector3(0, Angler.HEIGHT * 0.8 + rim, 0)   # rims on the shoulders, hull over the head
		else:
			at.y = ground_h(at.x, at.z) + rim
		boat_model.position = at
		boat_model.rotation = Vector3(PI, -b.heading, 0.0)   # keel up
	if _wake:
		_wake.drive(0.0, 0.016)
