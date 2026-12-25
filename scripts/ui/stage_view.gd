class_name StageView
extends TextureRect
## What the cooking and camp scenes share: a close-up 3D view drawn from the real lake
## world, at the very spot you stand by (the fire ring, your tent). Their props go on a
## "stage" laid onto the real ground there, so behind them are the real trees, water,
## sky, light and season. The ring or tent that the world draws at that spot is hidden
## while the scene is open (the stage brings its own), and so is the angler: you're the
## one looking. Without a world (a test, say) it falls back to a little world of its own.
##
## Stage units are real metres: X across, Z toward the camera, the ground at y 0, scaled
## down to the world's units (a tile is about 2.5 m). `gy(x, z)` is the real ground's
## height there, so things sit on it instead of floating over a slope.

const MODEL := "res://assets/models/pack/pack.glb"
## World units per metre (the angler is modelled in metres too).
const M := Angler.HEIGHT / Angler.RIG_HEIGHT
## The sun's shadow reach while a scene is open (the world's is for the far-off top view).
const SHADOW_NEAR := 14.0
## The blended ground patches' render layer: the stage's own lights skip it (in the
## compatibility renderer each extra light adds a blended surface over again: orange mud).
const PATCH_LAYER := 1 << 19

var selected := ""
var world: IsoWorld          # set before setup(); null = a little world of its own

var stage: Node3D
var _vp: SubViewport
var _cam: Camera3D
var _post_mat: ShaderMaterial   # this view's own copy of the painterly filter
var _parts := {}
var _things := {}            # key -> {base, holder, at, r}
var _ring: MeshInstance3D
var _lights: Array = []      # [Light3D, local position]: kept unscaled, out of the stage
var _hidden: Array = []      # world nodes hidden while open
var _clear := Vector3.ZERO   # (x, z, radius) in world units: what the stage stands in for
var _shadow_was := -1.0
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _done := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


## Sets up the view. `at` is the spot on the map (world x/z), `yaw` turns the stage so
## its +Z (where the camera is) faces that way, `cam` = [eye, target] in stage metres,
## `clear_r` = how far round `at` (or `clear_at`), in world units, the world's own camp
## props are hidden.
func open_stage(px: Vector2, at: Vector2, yaw: float, cam: Array, fov: float, clear_r: float, clear_at := Vector2.INF) -> void:
	custom_minimum_size = px
	size = px
	_rng.seed = hash(Vector2i(roundi(at.x * 10.0), roundi(at.y * 10.0)))
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	stage = Node3D.new()
	_cam = Camera3D.new()
	_cam.fov = fov
	if world and is_instance_valid(world):
		_vp.world_3d = world.get_world_3d()
		stage.position = Vector3(at.x, world.ground_h(at.x, at.y), at.y)
		stage.rotation.y = yaw
		stage.scale = Vector3.ONE * M
		world.add_child(stage)
		_cam.near = 0.02
		_cam.far = 90.0
		_cam.cull_mask = 0xFFFFF & ~(Angler.LAYER | Angler.OCCLUDER)
		_cam.environment = _sky_env()
		_vp.add_child(_cam)
		_cam.look_at_from_position(stage.to_global(cam[0]), stage.to_global(cam[1]))
		var c := at if clear_at == Vector2.INF else clear_at
		_clear = Vector3(c.x, c.y, clear_r)
		_hide_world()
		HomeBase.changed.connect(_rehide)
		HomeBase.world_changed.connect(_rehide)   # (a fire lit from in here)
		Camp.camp_moved.connect(_rehide)
		if world.sun:
			_shadow_was = world.sun.directional_shadow_max_distance
			world.sun.directional_shadow_max_distance = SHADOW_NEAR
	else:
		_vp.own_world_3d = true
		_vp.add_child(stage)
		_own_world()
		_cam.near = 0.05
		_cam.far = 20.0
		_vp.add_child(_cam)
		_cam.look_at_from_position(cam[0], cam[1])
	var scn := (load(MODEL) as PackedScene).instantiate()
	for n in scn.find_children("*", "MeshInstance3D", true, false):
		_parts[String(n.name)] = (n as MeshInstance3D).mesh
	scn.free()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.955
	tm.outer_radius = 1.0
	tm.rings = 48
	_ring = MeshInstance3D.new()
	_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color("ece4d0")
	_ring.material_override = rm
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	stage.add_child(_ring)
	_post_look()


## The game's painterly screen filter (main.gd's post_look), over this view too, so the
## scene reads as the same world.
func _post_look() -> void:
	if world == null or not is_instance_valid(world):
		return
	var post = world.get_parent().get("post")
	if post == null or not (post is CanvasItem) or (post as CanvasItem).material == null:
		return
	var copy := BackBufferCopy.new()   # (so the filter reads this view, not the world under the menu)
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = size
	r.material = (post as CanvasItem).material.duplicate()
	_post_mat = r.material
	add_child(r)


## Keeps the painterly brush off a spot (`at` in stage metres, `r` = how far across and
## up): it turns something as fine and soft as flames into blobs.
func keep_clear(at: Vector3, r: Vector2) -> void:
	if _post_mat == null:
		return
	var px := Vector2(_vp.size)
	var mid := _cam.unproject_position(stage.to_global(at))
	var side := _cam.unproject_position(stage.to_global(at) + _cam.global_basis.x * r.x * M)
	var k := mid.distance_to(side) / r.x
	_post_mat.set_shader_parameter("clear_spot", Vector4(mid.x / px.x, mid.y / px.y, r.x * k / px.x, r.y * k / px.y))


## The world's own light and colors, with a sky that fades to the horizon and a little
## distance haze: from down here you see far off, which the top view never does.
func _sky_env() -> Environment:
	var e: Environment = world.env.duplicate() if world.env else Environment.new()
	var sky_col: Color = e.background_color
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = sky_col.darkened(0.12)
	sm.sky_horizon_color = sky_col.lerp(Color(1, 1, 1), 0.35)
	sm.ground_horizon_color = sm.sky_horizon_color
	sm.ground_bottom_color = sky_col.darkened(0.5)
	sm.sun_angle_max = 1.0
	sm.sky_energy_multiplier = 1.0
	var sky := Sky.new()
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.fog_enabled = true
	e.fog_light_color = sm.sky_horizon_color
	e.fog_density = 0.012
	e.fog_sky_affect = 0.0
	if WorldClock.weather in [&"foggy", &"rain"]:
		e.fog_density = 0.05
	return e


## No world to borrow: a flat field under a sun of our own.
func _own_world() -> void:
	var day := WorldClock.daylight()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.04, 0.05, 0.08).lerp(Color(0.5, 0.6, 0.68), day)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.45, 0.5, 0.7).lerp(Color(0.84, 0.84, 0.82), day)
	env.environment.ambient_light_energy = lerpf(0.14, 0.45, day)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = lerpf(0.06, 0.75, day)
	sun.light_color = Color(0.6, 0.68, 0.95).lerp(Color(1.0, 0.95, 0.86), day)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 8.0
	_vp.add_child(sun)
	var g := PlaneMesh.new()
	g.size = Vector2(12, 12)
	_mesh(g, Vector3.ZERO, pal_col("grass"))


# ------------------------------------------------------------ the world around

func _hide_world() -> void:
	if _done:
		return   # (closed before a deferred _rehide got here: what's just been built stays in view)
	_hidden = _hidden.filter(is_instance_valid)   # (run again on a change: what's hidden stays on the list)
	if world.player_model:
		world.player_model.visible = false
		if not _hidden.has(world.player_model):
			_hidden.append(world.player_model)
	if world.trees:   # (the see-through circle round the angler would cut holes here)
		world.trees._see = 0.0
		for m in world.trees._mats:
			(m as ShaderMaterial).set_shader_parameter("see_amount", 0.0)
	# the camp props the world draws here (rings you built, the fire, your tent, your
	# home) and the props the map itself puts here (the island's old ring and its logs)
	var near: Array = world.get_children()
	if world.home and world.home._built:
		near.append_array(world.home._built.get_children())
	var own := _lights.map(func(l): return l[0])   # (the stage's lights hang off the world too)
	for ch in near:
		if not (ch is Node3D) or ch == stage or ch in own or ch is MultiMeshInstance3D or not (ch as Node3D).visible:
			continue
		# (meshes only: a light's box is its reach, and the world's fire light has to go too,
		# or it burns on at full strength an arm's length from this camera)
		if ch is GeometryInstance3D and (ch as GeometryInstance3D).get_aabb().size.length() > 3.0:
			continue   # (the ground, the water: nothing that big stands in for a camp prop)
		if not (ch is VisualInstance3D) and ch.get_parent() == world:
			continue   # (the world's own groups: trees, the angler's rig...)
		var p := (ch as Node3D).global_position
		if Vector2(p.x - _clear.x, p.z - _clear.y).length() <= _clear.z:
			(ch as Node3D).visible = false
			_hidden.append(ch)


## The world rebuilds its camp props when the fire's lit or the tent moves: hide again.
func _rehide() -> void:
	if not _done:
		_hide_world.call_deferred()


func _show_world() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			(n as Node3D).visible = true
	_hidden.clear()
	if world and is_instance_valid(world) and world.sun and _shadow_was > 0.0:
		world.sun.directional_shadow_max_distance = _shadow_was


func stop() -> void:
	if _done:
		return
	_done = true
	set_process(false)
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if HomeBase.changed.is_connected(_rehide):
		HomeBase.changed.disconnect(_rehide)
	if HomeBase.world_changed.is_connected(_rehide):
		HomeBase.world_changed.disconnect(_rehide)
	if Camp.camp_moved.is_connected(_rehide):
		Camp.camp_moved.disconnect(_rehide)
	_show_world()
	for l in _lights:
		if is_instance_valid(l[0]):
			(l[0] as Node).queue_free()
	_lights.clear()
	if stage and is_instance_valid(stage) and stage.get_parent() != _vp:
		stage.queue_free()


func _exit_tree() -> void:
	stop()


# ------------------------------------------------------------ building bits

## This season's color by name (season_look.gd), from the world when there is one.
func pal_col(key: String, i := 0) -> Color:
	var p: Dictionary = world.pal if world and is_instance_valid(world) else SeasonLook.palette(WorldClock.season)
	var v = p.get(key, Color(0.4, 0.5, 0.25))
	if v is Array:
		return v[i % (v as Array).size()] if not (v as Array).is_empty() else Color(0.4, 0.5, 0.25)
	return v


func snow() -> float:
	return float((world.pal if world and is_instance_valid(world) else SeasonLook.palette(WorldClock.season)).get("snow", 0.0))


## The real ground's height at stage (x, z), in stage metres.
func gy(x: float, z: float) -> float:
	if world == null or not is_instance_valid(world) or stage.get_parent() == _vp:
		return 0.0
	var p := stage.to_global(Vector3(x, 0, z))
	return (world.ground_h(p.x, p.z) - stage.global_position.y) / M


func part(n: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _parts.get(n)
	return mi


static func _mat(col: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = glow
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _mesh(mesh: Mesh, at: Vector3, col: Color, parent: Node3D = null, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = _mat(col, glow)
	(parent if parent else stage).add_child(mi)
	return mi


## Light energy for a stage light: in the world everything is M times smaller, and a
## light falls off with the square of the distance, so it's turned down to match.
func light_k() -> float:
	return M * M if stage.get_parent() != _vp else 1.0


## A light at a stage spot. Lights stay out of the stage's scale, so `range_m` is metres.
func add_light(l: Light3D, local: Vector3, range_m: float) -> void:
	l.light_cull_mask = 0xFFFFF & ~PATCH_LAYER
	if l is OmniLight3D:
		(l as OmniLight3D).omni_range = range_m * (M if stage.get_parent() != _vp else 1.0)
	if stage.get_parent() == _vp:
		l.position = local
		_vp.add_child(l)
	else:
		world.add_child(l)
		l.global_position = stage.to_global(local)
	_lights.append([l, local])


# ------------------------------------------------------------ the ground

## A patch of bare ground laid over the real ground: `inner` color in the middle, fading
## out (blended) into the world's own ground by `r` metres, mottled, a little stretched.
func ground_patch(center: Vector2, r: Vector2, inner: Color, outer: Color, lift := 0.006) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const RINGS := 9
	const SEGS := 36
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()
	noise.frequency = 3.0
	var pts := []
	for ri in RINGS + 1:
		var row := []
		var f := float(ri) / RINGS
		for si in SEGS:
			var a := TAU * si / SEGS
			var wob := 1.0 + 0.12 * noise.get_noise_2d(cos(a) * 2.0, sin(a) * 2.0)
			var x := center.x + cos(a) * r.x * f * wob
			var z := center.y + sin(a) * r.y * f * wob
			var n := noise.get_noise_2d(x, z)
			var c := inner.lerp(outer, smoothstep(0.35, 1.0, f)).lerp(inner.darkened(0.25), clampf(n, 0.0, 1.0) * 0.6)
			c = c.lightened(clampf(-n, 0.0, 1.0) * 0.12)
			c.a = 1.0 - smoothstep(0.55, 1.0, f)
			row.append([Vector3(x, gy(x, z) + lift, z), c])
		pts.append(row)
	for ri in RINGS:
		for si in SEGS:
			var s2 := (si + 1) % SEGS
			var q := [pts[ri][si], pts[ri][s2], pts[ri + 1][s2], pts[ri + 1][si]]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_color(q[idx][1])
				st.set_normal(Vector3.UP)
				st.add_vertex(q[idx][0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.render_priority = -1
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = PATCH_LAYER
	stage.add_child(mi)
	return mi


## Little things on the ground around the scene, kept off the `keep_out` circles
## ([Vector2 center, radius], stage metres): grass tufts, pebbles, twigs, fallen leaves.
## Spread over a box from `lo` to `hi` (x, z).
func scatter(lo: Vector2, hi: Vector2, keep_out: Array, tufts := 40, pebbles := 18, twigs := 10, leaves := 30) -> void:
	var root := Node3D.new()
	stage.add_child(root)
	var winter := snow() > 0.5
	var blade_cols := [pal_col("grass").darkened(0.15), pal_col("grass2"), pal_col("weed"), pal_col("grass").lightened(0.1)]
	if winter:   # dry stalks poking up through the snow
		blade_cols = [pal_col("reed", 0), pal_col("reed", 1), pal_col("fen")]
	var tuft_mat := StandardMaterial3D.new()
	tuft_mat.vertex_color_use_as_albedo = true
	tuft_mat.vertex_color_is_srgb = true
	tuft_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tuft_mat.roughness = 1.0
	for i in (tufts / 3 if winter else tufts):
		var p := _free_spot(lo, hi, keep_out)
		if p == Vector2.INF:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = _tuft(blade_cols, 0.6 + _rng.randf() * 0.7)
		mi.material_override = tuft_mat
		mi.position = Vector3(p.x, gy(p.x, p.y), p.y)
		mi.rotation.y = _rng.randf() * TAU
		root.add_child(mi)
	var stone_col := Color(0.5, 0.49, 0.46)
	for i in pebbles:
		var p := _free_spot(lo, hi, keep_out)
		if p == Vector2.INF:
			continue
		var s := SphereMesh.new()
		s.radius = _rng.randf_range(0.012, 0.035)
		s.height = s.radius * _rng.randf_range(0.9, 1.4)
		s.radial_segments = 6
		s.rings = 3
		var mi := _mesh(s, Vector3(p.x, gy(p.x, p.y) + s.height * 0.2, p.y), stone_col.darkened(_rng.randf() * 0.3).lightened(snow() * 0.3), root)
		mi.scale = Vector3(1.0, 0.6, _rng.randf_range(0.7, 1.3))
	for i in twigs:
		var p := _free_spot(lo, hi, keep_out)
		if p == Vector2.INF:
			continue
		var c := CylinderMesh.new()
		c.top_radius = 0.004
		c.bottom_radius = 0.007
		c.height = _rng.randf_range(0.08, 0.22)
		c.radial_segments = 4
		c.rings = 1
		var mi := _mesh(c, Vector3(p.x, gy(p.x, p.y) + 0.006, p.y), Color(0.36, 0.28, 0.2).darkened(_rng.randf() * 0.3), root)
		mi.rotation = Vector3(PI / 2.0, _rng.randf() * TAU, 0)
	var n_leaves := leaves * (2 if WorldClock.season == 2 else 1)
	for i in (n_leaves if not winter else leaves / 4):
		var p := _free_spot(lo, hi, keep_out)
		if p == Vector2.INF:
			continue
		var q := PlaneMesh.new()
		q.size = Vector2(0.035, 0.05) * _rng.randf_range(0.8, 1.3)
		var mi := _mesh(q, Vector3(p.x, gy(p.x, p.y) + 0.004 + i * 0.00003, p.y), pal_col("litter", _rng.randi()), root)
		mi.rotation = Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf() * TAU, _rng.randf_range(-0.2, 0.2))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _free_spot(lo: Vector2, hi: Vector2, keep_out: Array) -> Vector2:
	for tries in 12:
		var p := Vector2(_rng.randf_range(lo.x, hi.x), _rng.randf_range(lo.y, hi.y))
		var ok := true
		for k in keep_out:
			if p.distance_to(k[0]) < float(k[1]):
				ok = false
				break
		if ok:
			return p
	return Vector2.INF


## A tuft of grass: a handful of thin bent blades in one mesh (vertex colored).
func _tuft(cols: Array, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := _rng.randi_range(5, 9)
	for i in n:
		var a := _rng.randf() * TAU
		var lean := _rng.randf_range(0.1, 0.5)
		var tall := h * _rng.randf_range(0.05, 0.12)
		var wid := _rng.randf_range(0.006, 0.011)
		var base := Vector3(cos(a), 0, sin(a)) * _rng.randf_range(0.0, 0.03)
		var side := Vector3(-sin(a), 0, cos(a)) * wid
		var mid := base + Vector3(cos(a) * lean * tall * 0.4, tall * 0.55, sin(a) * lean * tall * 0.4)
		var tip := base + Vector3(cos(a) * lean * tall, tall, sin(a) * lean * tall)
		var c: Color = cols[_rng.randi() % cols.size()]
		var dark := c.darkened(0.35)
		var tri := [[base - side, dark], [base + side, dark], [mid + side * 0.6, c],
			[base - side, dark], [mid + side * 0.6, c], [mid - side * 0.6, c],
			[mid - side * 0.6, c], [mid + side * 0.6, c], [tip, c.lightened(0.15)]]
		for v in tri:
			st.set_color(v[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	return st.commit()


# ------------------------------------------------------------ things to pick

## `at` is a stage point (its y on the ground or on what it rests on); `r` sizes the ring.
func lay_thing(key: String, thing: Node3D, at: Vector3, r: Vector2) -> void:
	var base := Node3D.new()
	var holder := Node3D.new()
	holder.add_child(thing)
	base.add_child(holder)
	base.position = at
	stage.add_child(base)
	_things[key] = {"base": base, "holder": holder, "at": at, "r": r}


## Something only to look at.
func put(thing: Node3D, at: Vector3, yaw := 0.0) -> void:
	thing.position = at
	thing.rotation.y = yaw
	stage.add_child(thing)


func clear_things() -> void:
	for key in _things:
		(_things[key].base as Node3D).queue_free()
	_things.clear()


func keys() -> Array:
	return _things.keys()


func place_of(key: String) -> Vector2:
	var p: Vector3 = _things[key].at
	return Vector2(p.x, p.z)


## Lifts and turns what's picked, and rings it in pencil.
func _tick_things(dt: float, lift: float, can_pick := true) -> void:
	# the world shows the angler again every frame (iso_world: unless in the truck), so
	# keep him out of the shot each frame too (this runs after the world's own update)
	if not _done and world and is_instance_valid(world) and world.player_model:
		world.player_model.visible = false
	var k := 1.0 - exp(-dt * 7.0)
	for key in _things:
		var th: Dictionary = _things[key]
		var h: Node3D = th.holder
		var on: bool = key == selected and can_pick
		h.position.y = lerpf(h.position.y, lift + 0.005 * sin(_t * 3.0) if on else 0.0, k)
		h.rotation.y = lerp_angle(h.rotation.y, sin(_t * 1.4) * 0.14 if on else 0.0, k)
	_ring.visible = _things.has(selected) and can_pick
	if _ring.visible:
		var th: Dictionary = _things[selected]
		_ring.position = th.at + Vector3(0, 0.008, 0)
		_ring.scale = Vector3(th.r.x, 0.06, th.r.y)
