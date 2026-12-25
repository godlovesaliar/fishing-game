class_name IsoTrees
extends Node3D
## The woods of the 3D overworld: red maple, oak, birch, pitch pine, white pine,
## Atlantic white cedar and shrubs. The models come from tools/blender/build_trees.py
## (assets/models/trees/trees.glb); every one shares the material in tree.gdshader.
##
## Each kind is drawn as instanced meshes in chunks of the map, at one of two
## levels of detail picked from the camera's zoom. A tree's leaf color for the
## season travels in its instance custom data, so one mesh does all four seasons;
## in winter the hardwoods swap to their bare meshes.

const MODELS := "res://assets/models/trees/trees.glb"
## Camera size (orthographic height in tiles) where the detail steps down. The two
## levels carry the same clumps of leaves, so the step is hard to spot.
const LOD_ZOOM := [8.5]
const LOD_SLACK := 0.6          # so sitting on a threshold doesn't flicker
## Tiles per batch at each level. Small up close, so the camera draws few trees at
## full detail; wide further out, where a tree is cheap and draw calls are what cost.
const CHUNKS := [8.0, 16.0]
const SHADOW_CHUNK := 16.0
## A shadow can't tell the second model of a kind from the first, so the shadow
## casters draw both as one batch.
const FAR_TWIN := {"RedMapleB": "RedMapleA", "OakB": "OakA", "PitchPineB": "PitchPineA", "WhitePineB": "WhitePineA", "CedarB": "CedarA"}
## Shadow casters are the rough L2 models pulled in a little, so a tree's own leaves
## aren't all left in the shade of its simpler stand-in.
const SHADOW_SHRINK := 0.84

const MAPLES := ["RedMapleA", "RedMapleB"]
const OAKS := ["OakA", "OakB"]
const PITCH := ["PitchPineA", "PitchPineB"]
const WHITE := ["WhitePineA", "WhitePineB"]
const CEDARS := ["CedarA", "CedarB"]
## Which of a fall palette's six leaf colors each hardwood turns
## (reds and oranges for maple, russets for oak, yellow for birch).
const FALL := {"maple": [0, 1, 3, 1], "oak": [4, 5, 3, 4], "birch": [2, 2, 5], "shrub": [0, 3, 4]}

var world: IsoWorld
var material: ShaderMaterial          # the shadow casters' copy; the levels have their own (for the cross-fade)
var _mats: Array[ShaderMaterial] = []
var lod := -1
var _fade_from := -1      # the level fading out while `lod` fades in, or -1
var _fade := 0.0
const FADE_TIME := 0.45
## See-through around the angler: how much of the trees in front of him thin away at
## the middle of the circle (all of it at the middle, thinning to none at the rim), and the
## circle's radius in tiles, growing a little as the camera zooms out.
const SEE_AMOUNT := 1.0
const SEE_RADIUS := 1.2
const SEE_RADIUS_PER_ZOOM := 0.04
const SEE_LIFT := 0.45        # circle centers on his chest, not his feet
var _see := 0.0           # eases on and off with the overworld
var _meshes := {}        # "RedMapleA_full" -> [Mesh, Mesh, Mesh]
var _batches := {}       # mesh key -> {"x": [Transform3D], "c": [Color]}
var _levels: Array = [[], []]   # the MultiMeshInstance3Ds of each level of detail
var _rng := RandomNumberGenerator.new()
var _stands := FastNoiseLite.new()
## Every tree (not the shrubs) by its tile, for chopping: tile -> [Vector2 (x, z)].
var tree_spots := {}
var _registering := true
var _clears: Array = []   # [center, radius]: no trees where the landmarks stand (Landmarks.clearings)
var _felled := {}          # snapped spot -> true: trees cut down (HomeBase.felled)
var _moved := {}           # spots cut in another season, already matched to a tree here
var _open := {}            # tile -> true: cleared for good (HomeBase.cleared), brush and all


func build(w: IsoWorld) -> void:
	world = w
	_rng.seed = 90210
	_stands.seed = 7
	_stands.frequency = 0.045
	_load_meshes()
	_clears = Landmarks.clearings(w.map)
	material = ShaderMaterial.new()
	material.shader = load("res://assets/shaders/tree.gdshader")
	material.set_shader_parameter("snow", float(w.pal["snow"]))
	for l in CHUNKS.size():
		_mats.append(material.duplicate())
	# the same lake in the same season as last time: the same woods (Loading.cache)
	var key_now := "%s:%d" % [w._map_key, hash(w.pal)]
	var kept: Dictionary = Loading.kept("trees:" + w._map_id())
	if kept.get("key", "") == key_now:
		_batches = kept.batches.duplicate(true)
		tree_spots = kept.spots.duplicate(true)
		_rng.state = kept.rng
	else:
		await _plant()
		Loading.keep_put("trees:" + w._map_id(), {"key": key_now, "batches": _batches.duplicate(true),
				"spots": tree_spots.duplicate(true), "rng": _rng.state})
	for key in _batches:
		await Loading.breathe()
		for l in 2:
			_spawn(_meshes[key][l], _batches[key]["x"], _batches[key]["c"], CHUNKS[l], l)
	var far := {}
	for key in _batches:
		var parts := String(key).split("_")
		var to := "%s_%s" % [FAR_TWIN.get(parts[0], parts[0]), parts[1]]
		if not far.has(to):
			far[to] = {"x": [], "c": []}
		far[to]["x"].append_array(_batches[key]["x"])
		far[to]["c"].append_array(_batches[key]["c"])
	_batches = far
	_show(_lod_for(w.zoom, -1))
	# Shadows come from the simplest models whatever the zoom: the sun's view takes in
	# far more woods than the camera does. Added a beat later so the world doesn't give
	# these shadow-only meshes a see-through twin for the angler (IsoWorld._occlude).
	_add_shadows.call_deferred()


## Plants another lake's woods ahead of time into Loading.cache (IsoWorld.prefetch).
func prefetch(w: IsoWorld) -> void:
	world = w
	_rng.seed = 90210
	_stands.seed = 7
	_stands.frequency = 0.045
	_load_meshes()
	_clears = Landmarks.clearings(w.map)
	var key_now := "%s:%d" % [w._map_key, hash(w.pal)]
	if Loading.kept("trees:" + w._map_id()).get("key", "") == key_now:
		return
	await _plant()
	Loading.keep_put("trees:" + w._map_id(), {"key": key_now, "batches": _batches.duplicate(true),
			"spots": tree_spots.duplicate(true), "rng": _rng.state})


func _add_shadows() -> void:
	for key in _batches:
		var xs: Array = []
		for x: Transform3D in _batches[key]["x"]:
			xs.append(Transform3D(x.basis.scaled(Vector3(SHADOW_SHRINK, 0.92, SHADOW_SHRINK)), x.origin))
		_spawn(_meshes[key][2], xs, _batches[key]["c"], SHADOW_CHUNK, -1)
	_batches.clear()
	_hide_felled()


func _process(dt: float) -> void:
	if world == null or world.camera == null:
		return
	_update_see_through(dt)
	if _fade_from >= 0:
		# One level dissolves into the other through a dither pattern, each drawing the
		# pixels the other leaves out, so a tree never pops or goes see-through.
		_fade += dt / FADE_TIME
		var edge := 1.0 - clampf(_fade, 0.0, 1.0)
		_mats[_fade_from].set_shader_parameter("dither_to", edge)
		_mats[lod].set_shader_parameter("dither_from", edge)
		if _fade >= 1.0:
			_show(lod)
		return
	var want := _lod_for(world.camera.size, lod)
	if want != lod:
		_fade_from = lod
		_fade = 0.0
		lod = want
		_mats[lod].set_shader_parameter("dither_from", 1.0)
		for n: MultiMeshInstance3D in _levels[lod]:
			n.visible = true


## Keeps the see-through circle on the angler, whatever the camera's turn and zoom
## (the shader works it out in the camera's own view, so both come for free).
func _update_see_through(dt: float) -> void:
	var who := world.player_model
	var on := who != null and is_instance_valid(who) and who.is_visible_in_tree()
	_see = move_toward(_see, SEE_AMOUNT if on else 0.0, dt * 3.0)
	var center := (who.global_position if on else Vector3.ZERO) + Vector3(0, SEE_LIFT, 0)
	var radius := SEE_RADIUS + world.camera.size * SEE_RADIUS_PER_ZOOM
	for m in _mats:
		m.set_shader_parameter("see_center", center)
		m.set_shader_parameter("see_radius", radius)
		m.set_shader_parameter("see_amount", _see)


func _show(level: int) -> void:
	lod = level
	_fade_from = -1
	for l in _levels.size():
		_mats[l].set_shader_parameter("dither_from", 0.0)
		_mats[l].set_shader_parameter("dither_to", 2.0)
		for n: MultiMeshInstance3D in _levels[l]:
			n.visible = l == level


func _lod_for(size: float, from: int) -> int:
	var l := 0
	for i in LOD_ZOOM.size():
		# leaving a level takes a little more zoom than entering it
		var edge: float = LOD_ZOOM[i] + (LOD_SLACK if from <= i else -LOD_SLACK) * (1.0 if from >= 0 else 0.0)
		if size > edge:
			l = i + 1
	return l


func _load_meshes() -> void:
	var scene := (load(MODELS) as PackedScene).instantiate()
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var parts := String(n.name).rsplit("_L", true, 1)
		if parts.size() != 2:
			continue
		if not _meshes.has(parts[0]):
			_meshes[parts[0]] = [null, null, null]
		_meshes[parts[0]][int(parts[1])] = (n as MeshInstance3D).mesh
	scene.free()


# ------------------------------------------------------------ planting

func _plant() -> void:
	var winter := float(world.pal["snow"]) > 0.5
	for y in range(-IsoWorld.MARGIN, world.map.height + IsoWorld.MARGIN):
		if y % Loading.every(4) == 0:
			await Loading.breathe()
		var each := Loading.every(1 << 20, 32)   # (getting it ready ahead: a few tiles at a time)
		for x in range(-IsoWorld.MARGIN, world.map.width + IsoWorld.MARGIN):
			if x % each == each - 1:
				await Loading.breathe()
			_plant_tile(x, y, winter)


## Whatever grows on one map tile, added to the batches.
func _plant_tile(x: int, y: int, winter: bool) -> void:
	var map := world.map
	var pal := world.pal
	var t := Vector2i(x, y)
	var tc := map.char_at(t)
	if tc == "C":
		# Atlantic white cedar swamp: narrow dark spires packed tight,
		# with a red maple here and there and blueberry underneath
		for k in 2:
			if _rng.randf() < 0.35:
				continue
			var p := _spot(x, y, 0.35)
			if _rng.randf() < 0.05:
				_hardwood(MAPLES, "maple", p, _rng.randf_range(0.75, 1.0), winter)
				continue
			var cs := _rng.randf_range(0.8, 1.25)
			var cg: Color = (pal["cedar"] as Color).lightened(_rng.randf_range(0.0, 0.08))
			_add(_pick(CEDARS) + "_full", p, Vector3(cs * _rng.randf_range(0.9, 1.15), cs, cs * _rng.randf_range(0.9, 1.15)), cg)
		if _rng.randf() < 0.18:
			_shrub(_spot(x, y, 0.45), winter)
		return
	if tc != "T":
		# brush along the edge of the woods
		if (tc == "." or tc == ",") and _rng.randf() < 0.22 and _near(t, "T"):
			_shrub(_spot(x, y, 0.4), winter)
		return
	if not map.in_bounds(t) and _rng.randf() < 0.35:
		return
	var p := _spot(x, y, 0.22)
	var s := _rng.randf_range(0.8, 1.2)
	# Stands: the mix drifts between piney and leafy across the map, pitch pine
	# takes the sandy ground, red maple the wet edge of the cedar swamp.
	var piney := 0.5 + 0.5 * _stands.get_noise_2d(x, y)
	var r := _rng.randf()
	if _near(t, "C") and r < 0.55:
		_hardwood(MAPLES, "maple", p, s, winter)
	elif (_near(t, "s") or _near(t, "K")) and r < 0.6:
		_conifer(PITCH, p, s)
	elif r < lerpf(0.2, 0.75, piney):
		if _rng.randf() < 0.5:
			_conifer(PITCH, p, s)
		else:
			_conifer(WHITE, p, s * 0.95)
	else:
		var h := _rng.randf()
		if h < 0.46:
			_hardwood(MAPLES, "maple", p, s, winter)
		elif h < 0.86:
			_hardwood(OAKS, "oak", p, s, winter)
		else:
			_hardwood(["Birch"], "birch", p, s * 0.95, winter)
	if _rng.randf() < 0.3:
		_shrub(_spot(x, y, 0.45), winter)


## What grows on a tile, for drawing the same woods somewhere else (the fishing view's
## far bank): [[mesh key, Transform3D with the tree's spot inside the tile, leaf color], ...].
## The kinds follow the same rules as the overworld; the individual trees are its own.
func sample_tile(t: Vector2i) -> Array:
	var keep_batches := _batches
	var keep_state := _rng.state
	_batches = {}
	_rng.seed = hash(t)
	_registering = false
	_plant_tile(t.x, t.y, float(world.pal["snow"]) > 0.5)
	_registering = true
	var out: Array = []
	for key in _batches:
		for i in _batches[key]["x"].size():
			var x: Transform3D = _batches[key]["x"][i]
			x.origin -= Vector3(t.x, x.origin.y, t.y)
			out.append([key, x, _batches[key]["c"][i]])
	_batches = keep_batches
	_rng.state = keep_state
	return out


## A leaf color for one more tree of a kind, from someone else's dice.
func leaf_now(kind: String, rng: RandomNumberGenerator) -> Color:
	var keep := _rng
	_rng = rng
	var c := _leaf(kind)
	_rng = keep
	return c


func mesh(key: String, level: int) -> Mesh:
	return _meshes[key][level]


func _spot(x: int, y: int, wander: float) -> Vector3:
	var p := Vector3(x + 0.5 + _rng.randf_range(-wander, wander), 0.0, y + 0.5 + _rng.randf_range(-wander, wander))
	p.y = world.ground_h(p.x, p.z)
	return p


func _pick(names: Array) -> String:
	return names[_rng.randi() % names.size()]


func _near(t: Vector2i, ch: String) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if world.map.char_at(t + d) == ch:
			return true
	return false


func _conifer(names: Array, p: Vector3, s: float) -> void:
	var g: Color = (world.pal["pine"] as Color).lightened(_rng.randf_range(0.0, 0.1))
	if names == PITCH:
		g = g.lerp(Color(0.24, 0.36, 0.14), 0.45)      # pitch pine runs yellower than white pine
	_add(_pick(names) + "_full", p, Vector3(s, s * _rng.randf_range(0.92, 1.1), s), g)


func _hardwood(names: Array, kind: String, p: Vector3, s: float, winter: bool) -> void:
	var size := Vector3(s, s * _rng.randf_range(0.92, 1.1), s)
	var leaf := _leaf(kind)
	# winter: bare, except the odd oak that hangs on to its brown leaves
	var bare := winter and not (kind == "oak" and _rng.randf() < 0.12)
	if winter and not bare:
		leaf = Color(0.50, 0.36, 0.25).lightened(_rng.randf_range(-0.06, 0.06))
	_add(_pick(names) + ("_wood" if bare else "_full"), p, size, leaf)


func _shrub(p: Vector3, winter: bool) -> void:
	var s := _rng.randf_range(0.8, 1.35)
	_add("Shrub_wood" if winter else "Shrub_full", p, Vector3(s * _rng.randf_range(0.9, 1.3), s, s * _rng.randf_range(0.9, 1.3)), _leaf("shrub"))


## This season's leaf color for one tree.
func _leaf(kind: String) -> Color:
	var pal := world.pal
	var leaves: Array = pal["leaves"]
	if WorldClock.season == 2 and leaves.size() >= 6 and FALL.has(kind):
		var turn: Array = FALL[kind]
		return (leaves[turn[_rng.randi() % turn.size()]] as Color).lightened(_rng.randf_range(-0.05, 0.08))
	return SeasonLook.leaf(pal, _rng)


func _cleared(p: Vector2) -> bool:
	for c in _clears:
		if p.distance_to(c[0]) < float(c[1]):
			return true
	return false


func _add(key: String, p: Vector3, size: Vector3, leaf: Color) -> void:
	if not _meshes.has(key):
		return
	var spin := _rng.randf() * TAU
	var at := Vector2(p.x, p.z)
	if _registering and (_cleared(at) or world.map.path_at(at, 0.45 if key.begins_with("Shrub") else 0.3) >= 0):   # (none on the paths)
		_rng.randf()   # (same draws as a planted tree, so the rest of the woods don't move)
		return
	if not _batches.has(key):
		_batches[key] = {"x": [], "c": []}
	_batches[key]["x"].append(Transform3D(Basis(Vector3.UP, spin).scaled(size), p))
	if _registering and not key.begins_with("Shrub"):
		var tk := Vector2i(floori(p.x), floori(p.z))
		if not tree_spots.has(tk):
			tree_spots[tk] = []
		tree_spots[tk].append(Vector2(p.x, p.z))
	_batches[key]["c"].append(Color(leaf.r, leaf.g, leaf.b, _rng.randf()))


## One batch of instances per chunk of the map. `level` is the level of detail the
## batch belongs to, or -1 for shadow casters (always on, never seen themselves).
func _spawn(mesh: Mesh, xforms: Array, colors: Array, chunk: float, level: int) -> void:
	var groups := {}
	for i in xforms.size():
		var o: Vector3 = (xforms[i] as Transform3D).origin
		var cell := Vector2i(floori(o.x / chunk), floori(o.z / chunk))
		if not groups.has(cell):
			groups[cell] = []
		groups[cell].append(i)
	for cell in groups:
		var idx: Array = groups[cell]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true          # unused, but without it the Compatibility renderer feeds the shader black
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = idx.size()
		for j in idx.size():
			mm.set_instance_transform(j, xforms[idx[j]])
			mm.set_instance_color(j, Color.WHITE)
			mm.set_instance_custom_data(j, colors[idx[j]])
		# the tallest tree at its biggest, so a chunk is never culled while a crown still shows
		mm.custom_aabb = AABB(Vector3(cell.x * chunk - 2.0, -1.0, cell.y * chunk - 2.0), Vector3(chunk + 4.0, 7.0, chunk + 4.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = material if level < 0 else _mats[level]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if level < 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		if level >= 0:
			_levels[level].append(mmi)


# ------------------------------------------------------------ chopping

static func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * 100.0), roundi(p.y * 100.0))


## The standing tree nearest a point (tiles), or Vector2.INF if none is within reach.
func nearest_tree(at: Vector2, reach: float) -> Vector2:
	var best := Vector2.INF
	var best_d := reach
	var t0 := Vector2i(floori(at.x), floori(at.y))
	var r := ceili(reach)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			for p: Vector2 in tree_spots.get(t0 + Vector2i(dx, dy), []):
				var d := at.distance_to(p)
				if d <= best_d and not _felled.has(_key(p)) and not _open.has(Vector2i(p.floor())):
					best_d = d
					best = p
	return best


## Is a standing tree's trunk, or a stump still in the ground, inside a box (tiles)?
func trunk_in(c: Vector2, h: float, half_len: float, half_w: float) -> bool:
	var r := Vector2(half_len, half_w).length()
	for y in range(floori(c.y - r), floori(c.y + r) + 1):
		for x in range(floori(c.x - r), floori(c.x + r) + 1):
			var t := Vector2i(x, y)
			if _open.has(t):
				continue
			for p: Vector2 in tree_spots.get(t, []):
				if _in_box(p - c, h, half_len, half_w) and not _felled.has(_key(p)):
					return true
	if GameState.at_home():
		for f in HomeBase.felled:
			if f.size() < 3 and _in_box(Vector2(float(f[0]), float(f[1])) - c, h, half_len, half_w):
				return true
	return false


static func _in_box(v: Vector2, h: float, half_len: float, half_w: float) -> bool:
	v = v.rotated(-h)
	return absf(v.x) <= half_len and absf(v.y) <= half_w


## Cuts trees down: every model of them (both levels of detail and the shadow) goes.
func fell(spots: Array) -> void:
	var moved: Array = []
	for p in spots:
		var at := Vector2(float(p[0]) if p is Array else p.x, float(p[1]) if p is Array else p.y)
		var here: Array = tree_spots.get(Vector2i(at.floor()), [])
		if here.any(func(q: Vector2) -> bool: return _key(q) == _key(at)):
			_felled[_key(at)] = true
		elif not _moved.has(_key(at)):
			_moved[_key(at)] = true
			moved.append(at)
	# the woods are planted a little differently each season: a tree you cut in another
	# season is the nearest one on its tile now
	for at: Vector2 in moved:
		var best := Vector2.INF
		for q: Vector2 in tree_spots.get(Vector2i(at.floor()), []):
			if not _felled.has(_key(q)) and at.distance_to(q) < at.distance_to(best):
				best = q
		if best != Vector2.INF:
			_felled[_key(best)] = true
	_hide_felled()


## Is a tree standing on this tile?
func standing_on(t: Vector2i) -> bool:
	return not _open.has(t) and tree_spots.get(t, []).any(func(q: Vector2) -> bool: return not _felled.has(_key(q)))


## Clears tiles for good: whatever grows there goes, brush too.
func clear_tiles(tiles: Array) -> void:
	for t: Vector2i in tiles:
		_open[t] = true
	if not tiles.is_empty():
		_hide_felled(tiles)


## `near`: only the batches over these tiles need looking at (empty: all of them).
func _hide_felled(near: Array = []) -> void:
	if _felled.is_empty() and _open.is_empty():
		return
	for c in get_children():
		if not c is MultiMeshInstance3D:
			continue
		var mm := (c as MultiMeshInstance3D).multimesh
		var box := mm.custom_aabb
		if not near.is_empty() and not near.any(func(t: Vector2i) -> bool: return box.has_point(Vector3(t.x + 0.5, 0.0, t.y + 0.5))):
			continue
		for i in mm.instance_count:
			var x := mm.get_instance_transform(i)
			if x.basis.x.length_squared() > 0.0 and (_felled.has(_key(Vector2(x.origin.x, x.origin.z)))
					or _open.has(Vector2i(floori(x.origin.x), floori(x.origin.z)))):
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), x.origin))
