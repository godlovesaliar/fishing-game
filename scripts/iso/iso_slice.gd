class_name IsoSlice
extends Node3D
## The side-on fishing view drawn as a cross-section of the 3D lake.
##
## UnderwaterView still runs the 2D game (x along the cast, y down into the
## water) and samples the lakebed from the map along the cast line. This node
## builds that same bed profile in 3D, with the same low-poly weeds, rocks,
## logs, dock, boat and angler as the isometric overworld, and mirrors the
## lure, bobber and fish into it as 3D models. It shares the overworld's sun,
## sky, fog and painterly filter, so the two views read as one world.
## One underwater-view pixel = S units; the slice sits far from the lake so
## the isometric camera never sees it.

const S := 0.02
const HOME := Vector3(-600.0, 0.0, -600.0)
const Z_BACK := -1.8        # back wall of the water column
const Z_FRONT := 0.7        # the cut face, toward the camera
const PITCH := deg_to_rad(6.0)
const INTRO_TIME := 0.7
const STEP := 4.0           # px between bed profile samples
## The angler and boat at life size next to the fish: about 1.8 m tall at the
## view's 21 px per meter, so roughly four bass lengths.
const PEOPLE_SCALE := 1.1

const FISH_COLORS := {
	"largemouth": [Color(0.36, 0.43, 0.25), Color(0.80, 0.80, 0.66), Color(0.17, 0.2, 0.13)],
	"smallmouth": [Color(0.50, 0.42, 0.26), Color(0.78, 0.72, 0.58), Color(0.27, 0.21, 0.13)],
	"black_crappie": [Color(0.46, 0.48, 0.42), Color(0.78, 0.78, 0.72), Color(0.18, 0.2, 0.17)],
	"chain_pickerel": [Color(0.37, 0.45, 0.25), Color(0.8, 0.78, 0.6), Color(0.15, 0.2, 0.1)],
	"yellow_perch": [Color(0.66, 0.6, 0.27), Color(0.88, 0.85, 0.66), Color(0.2, 0.22, 0.1)],
	"brown_bullhead": [Color(0.33, 0.26, 0.18), Color(0.66, 0.6, 0.48), Color(0.17, 0.13, 0.1)],
	"banded_sunfish": [Color(0.4, 0.39, 0.27), Color(0.68, 0.65, 0.5), Color(0.1, 0.11, 0.08)],
}

var iso: IsoWorld
var uw: UnderwaterView
var camera: Camera3D
var active := false
var scene: Node3D            # rebuilt for every cast
var props: Node3D            # angler, boat, lure: kept between casts
var angler: Angler
var boat: Node3D
var rod: MeshInstance3D
var lure_model: Node3D
var bobber_model: Node3D
var bait_model: Node3D
var fish_models := {}        # FishActor -> Node3D
var weeds: Array[Node3D] = []
var _glow_mats: Array[StandardMaterial3D] = []   # unshaded water layers, dimmed at night
var _intro := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _built_lure := ""


func build(world: IsoWorld) -> void:
	iso = world
	position = HOME
	visible = false
	camera = Camera3D.new()
	camera.cull_mask = 0xFFFFF & ~(Angler.LAYER | Angler.OCCLUDER)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.05
	camera.far = 40.0
	add_child(camera)
	props = Node3D.new()
	add_child(props)
	angler = Angler.new()
	angler.show_rod = false   # the side view draws its own rod from hand to line
	angler.scale = Vector3.ONE * PEOPLE_SCALE
	props.add_child(angler)
	boat = iso._make_boat()
	boat.scale = Vector3.ONE * PEOPLE_SCALE
	props.add_child(boat)
	rod = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.01
	rm.bottom_radius = 0.02
	rm.height = 1.0
	rm.radial_segments = 4
	rm.rings = 1
	rod.mesh = rm
	rod.material_override = iso._mat(Color(0.15, 0.13, 0.12))
	props.add_child(rod)
	bobber_model = Node3D.new()
	_sphere(bobber_model, 0.05, Vector3(0, 0.02, 0), Color(0.85, 0.25, 0.2), Vector3(1, 0.7, 1))
	_sphere(bobber_model, 0.05, Vector3(0, -0.02, 0), Color(0.92, 0.92, 0.9), Vector3(1, 0.7, 1))
	props.add_child(bobber_model)


## Px in the underwater view -> local 3D point (surface at y = 0).
static func px(p: Vector2, z: float = 0.0) -> Vector3:
	return Vector3(p.x * S, -(p.y - UnderwaterView.SURF_Y) * S, z)


func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	visible = on
	camera.current = on


func begin(view: UnderwaterView) -> void:
	uw = view
	# same cast line, same slice: seed from where the angler stands and the cast direction
	_rng.seed = hash([Vector2i(uw._origin.round()), int(round(uw._line_dir.angle() * 20.0))])
	if scene:
		scene.queue_free()
	for f in fish_models:
		fish_models[f].queue_free()
	fish_models.clear()
	weeds.clear()
	_glow_mats.clear()
	scene = Node3D.new()
	add_child(scene)
	_build_bed()
	_build_water()
	_build_cover()
	_build_far_shore()
	_place_angler()
	_build_lure()
	_intro = INTRO_TIME
	_t = 0.0
	_update(0.0)


# ------------------------------------------------------------ building

func _bed_top(x: float) -> float:
	if uw.depth_at_x(x) <= 0.05:
		return UnderwaterView.SURF_Y - 8.0   # land above the waterline, as in the 2D view
	return uw.bottom_y(x)


func _build_bed() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := -STEP * 6.0
	var bottom := px(Vector2(0, UnderwaterView.H + 40.0)).y
	while x < uw.world_w + STEP * 6.0:
		var x2 := x + STEP
		var y1 := _bed_top(x)
		var y2 := _bed_top(x2)
		var land := uw.depth_at_x(x) <= 0.05
		var d := uw.depth_at_x(x) / 7.5
		var top_col: Color = IsoWorld.C_GRASS if land else Color(0.38, 0.35, 0.26).lerp(Color(0.16, 0.19, 0.17), clampf(d, 0.0, 1.0))
		var face_col: Color = Color(0.36, 0.28, 0.2) if land else top_col.darkened(0.25)
		var n := _rng.randf_range(-0.015, 0.015)
		top_col = Color(top_col.r + n, top_col.g + n, top_col.b + n)
		var a := px(Vector2(x, y1), Z_FRONT)
		var b := px(Vector2(x2, y2), Z_FRONT)
		var a2 := px(Vector2(x, y1), Z_BACK - 3.0)
		var b2 := px(Vector2(x2, y2), Z_BACK - 3.0)
		_quad(st, a2, b2, b, a, top_col)   # top surface, receding from the cut
		var a3 := Vector3(a.x, bottom, Z_FRONT)
		var b3 := Vector3(b.x, bottom, Z_FRONT)
		_quad(st, a, b, b3, a3, face_col)  # the cut face
		x = x2
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = iso._vc_material()
	scene.add_child(mi)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


func _water_mat(alpha: float, unshaded := false) -> StandardMaterial3D:
	var m := iso._vc_material(unshaded)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _build_water() -> void:
	# back wall and front tint follow the water column; the surface spans both
	var back := SurfaceTool.new()
	back.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front := SurfaceTool.new()
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shallow: Color = uw.map_data.water_shallow.darkened(0.1)
	var deep: Color = uw.map_data.water_deep.darkened(0.3)
	var x := -STEP * 6.0
	while x < uw.world_w + STEP * 6.0:
		var x2 := x + STEP
		if uw.depth_at_x(x) > 0.05 or uw.depth_at_x(x2) > 0.05:
			var y1 := maxf(_bed_top(x), UnderwaterView.SURF_Y)
			var y2 := maxf(_bed_top(x2), UnderwaterView.SURF_Y)
			var k1 := clampf(uw.depth_at_x(x) / 7.5, 0.0, 1.0)
			var k2 := clampf(uw.depth_at_x(x2) / 7.5, 0.0, 1.0)
			var s1 := px(Vector2(x, UnderwaterView.SURF_Y))
			var s2 := px(Vector2(x2, UnderwaterView.SURF_Y))
			var bdeep := px(Vector2(0, UnderwaterView.H + 40.0)).y
			for st_z in [[back, Z_BACK, 1.0], [front, Z_FRONT - 0.02, 0.0]]:
				var st: SurfaceTool = st_z[0]
				var z: float = st_z[1]
				var top_c := shallow
				var bot1 := shallow.lerp(deep, k1)
				var bot2 := shallow.lerp(deep, k2)
				if st_z[2] == 0.0:   # front tint: clear near the top, murkier down deep
					top_c = Color(shallow, 0.12)
					bot1 = Color(deep, lerpf(0.15, 0.5, k1))
					bot2 = Color(deep, lerpf(0.15, 0.5, k2))
				var bb1 := y1 if st_z[2] == 0.0 else UnderwaterView.H + 40.0
				var bb2 := y2 if st_z[2] == 0.0 else UnderwaterView.H + 40.0
				var p1 := Vector3(s1.x, s1.y, z)
				var p2 := Vector3(s2.x, s2.y, z)
				var q1 := px(Vector2(x, bb1), z)
				var q2 := px(Vector2(x2, bb2), z)
				if st_z[2] != 0.0:
					q1.y = bdeep
					q2.y = bdeep
				for pair in [[p1, top_c], [p2, top_c], [q2, bot2], [p1, top_c], [q2, bot2], [q1, bot1]]:
					st.set_color(pair[1])
					st.add_vertex(pair[0])
			var sc: Color = uw.map_data.water_shallow.darkened(0.15)
			_quad(surf, Vector3(s1.x, 0, Z_BACK - 3.0), Vector3(s2.x, 0, Z_BACK - 3.0), Vector3(s2.x, 0, Z_FRONT), Vector3(s1.x, 0, Z_FRONT), sc)
		x = x2
	var mb := MeshInstance3D.new()
	mb.mesh = back.commit()
	mb.material_override = iso._vc_material(true)
	_glow_mats.append(mb.material_override)
	mb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(mb)
	var mf := MeshInstance3D.new()
	mf.mesh = front.commit()
	mf.material_override = _water_mat(1.0, true)
	_glow_mats.append(mf.material_override)
	mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(mf)
	var ms := MeshInstance3D.new()
	ms.mesh = surf.commit()
	ms.material_override = _water_mat(0.8)
	ms.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(ms)
	# the waterline along the cut, a soft bright edge
	var line := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3((uw.world_w + STEP * 12.0) * S, 0.012, 0.01)
	line.mesh = lm
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.albedo_color = Color(0.85, 0.92, 0.9, 0.55)
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line.material_override = lmat
	line.position = Vector3(uw.world_w * 0.5 * S, 0.0, Z_FRONT)
	scene.add_child(line)


func _build_cover() -> void:
	var blade := BoxMesh.new()
	blade.size = Vector3(0.018, 1.0, 0.018)
	var x := 0.0
	var i := 0
	while x <= uw.world_w:
		var cv := uw.cover_at_x(x)
		var by := uw.bottom_y(x)
		match cv:
			"weeds":
				for k in 2:
					var top := UnderwaterView.SURF_Y + 6.0 + _rng.randf() * 14.0
					var h := (by - top) * S
					if h <= 0.05:
						continue
					var w := Node3D.new()
					w.position = px(Vector2(x + _rng.randf_range(-2, 2), by), _rng.randf_range(-1.6, 0.4))
					var mi := MeshInstance3D.new()
					mi.mesh = blade
					mi.scale = Vector3(1, h, 1)
					mi.position.y = h * 0.5
					mi.material_override = iso._mat(Color(0.28, 0.43, 0.24).lightened(_rng.randf() * 0.15))
					w.add_child(mi)
					w.set_meta("phase", _rng.randf() * TAU)
					scene.add_child(w)
					weeds.append(w)
			"lily":
				if i % 3 == 0:
					var pad := _cyl(scene, 0.11, 0.008, px(Vector2(x, UnderwaterView.SURF_Y), _rng.randf_range(-1.8, 0.3)) + Vector3(0, 0.006, 0), Color(0.33, 0.5, 0.28))
					pad.scale = Vector3(1, 1, _rng.randf_range(0.8, 1.2))
					var stem_h := (by - UnderwaterView.SURF_Y) * S
					var stem := _box(scene, Vector3(0.008, stem_h, 0.008), pad.position - Vector3(0, stem_h * 0.5, 0), Color(0.3, 0.42, 0.24))
					stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"rock":
				if i % 2 == 0:
					var r := (4.0 + absf(sin(i * 3.1)) * 5.0) * S
					var rock := _sphere(scene, r, px(Vector2(x, by), _rng.randf_range(-1.5, 0.3)) + Vector3(0, r * 0.3, 0), Color(0.45, 0.45, 0.43).lightened(_rng.randf() * 0.15), Vector3(1.2, 0.8, 1.0))
					rock.rotation.y = _rng.randf() * TAU
			"wood":
				if i % 5 == 0:
					var top := maxf(UnderwaterView.SURF_Y + 4.0, by - 1.6 * UnderwaterView.PPM_V)
					var a := px(Vector2(x - 10, by), _rng.randf_range(-1.2, 0.2))
					var b := px(Vector2(x + 14, top), a.z - 0.3)
					_stick(scene, a, b, 0.045, Color(0.36, 0.28, 0.2))
					var mid := a.lerp(b, 0.55)
					_stick(scene, mid, mid + Vector3(-0.18, 0.12, 0.1), 0.015, Color(0.33, 0.26, 0.19))
			"dock":
				if i % 2 == 0:
					_box(scene, Vector3(STEP * 2.0 * S, 0.05, 1.1), px(Vector2(x, UnderwaterView.SURF_Y - 4.0), -0.4), IsoWorld.C_PLANK)
				if i % 6 == 0:
					var ph := (by - UnderwaterView.SURF_Y + 6.0) * S
					for z in [-0.9, 0.1]:
						_cyl(scene, 0.03, ph, px(Vector2(x, UnderwaterView.SURF_Y - 6.0), z) - Vector3(0, ph * 0.5, 0), IsoWorld.C_POST)
		x += STEP
		i += 1


func _build_far_shore() -> void:
	# a band of shore and woods across the lake, behind the water
	var z0 := Z_BACK - 3.0
	var shore := _box(scene, Vector3((uw.world_w + 200.0) * S, 0.1, 2.4), Vector3(uw.world_w * 0.5 * S, 0.0, z0 - 1.2), IsoWorld.C_GRASS.darkened(0.15))
	shore.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_box(scene, Vector3((uw.world_w + 200.0) * S, 0.05, 0.4), Vector3(uw.world_w * 0.5 * S, 0.0, z0 - 0.1), IsoWorld.C_SAND)
	var x := -1.5
	while x < uw.world_w * S + 1.5:
		var p := Vector3(x + _rng.randf_range(-0.1, 0.1), 0.05, z0 - _rng.randf_range(0.35, 2.2))
		var s := _rng.randf_range(0.2, 0.34)
		if _rng.randf() < 0.6:
			var g := Color(0.17, 0.29, 0.21).lightened(_rng.randf_range(0.0, 0.12))
			_cyl(scene, 0.05 * s / 0.35, 0.6 * s, p + Vector3(0, 0.3 * s, 0), Color(0.33, 0.25, 0.18))
			_cone(scene, 0.5 * s, 0.9 * s, p + Vector3(0, 0.75 * s, 0), g)
			_cone(scene, 0.36 * s, 0.75 * s, p + Vector3(0, 1.25 * s, 0), g.lightened(0.05))
		else:
			var g2 := Color(0.33, 0.41, 0.22).lerp(Color(0.42, 0.45, 0.24), _rng.randf())
			_cyl(scene, 0.05 * s / 0.35, 0.6 * s, p + Vector3(0, 0.3 * s, 0), Color(0.33, 0.25, 0.18))
			_sphere(scene, 0.48 * s, p + Vector3(0, 0.85 * s, 0), g2, Vector3(1, 0.9, 1))
		x += _rng.randf_range(0.12, 0.26)


func _place_angler() -> void:
	var base := Vector2(uw.angler_x, UnderwaterView.SURF_Y)
	boat.visible = uw.in_boat
	if uw.in_boat:
		boat.position = px(base) + Vector3(0, -0.07, 0)
		boat.rotation.y = 0.0 if uw.dir > 0.0 else PI
		base.y -= 8.0
	elif uw.on_dock:
		_box(scene, Vector3(60.0 * S, 0.06, 1.0), px(Vector2(base.x, UnderwaterView.SURF_Y - 4.0), -0.25), IsoWorld.C_PLANK)
		for dx in [-24.0, 20.0]:
			_cyl(scene, 0.03, 40.0 * S, px(Vector2(base.x + dx, UnderwaterView.SURF_Y + 14.0), 0.15), IsoWorld.C_POST)
		base.y -= 6.0
	else:
		base.y = UnderwaterView.SURF_Y - 8.0
	angler.position = px(base, 0.15)
	angler.rotation.y = PI / 2.0 if uw.dir > 0.0 else -PI / 2.0   # Mixamo rig faces +Z
	angler.play("hold", 0.0)


func _build_lure() -> void:
	var l := uw.lure
	if lure_model:
		lure_model.queue_free()
	if bait_model:
		bait_model.queue_free()
	lure_model = Node3D.new()
	props.add_child(lure_model)
	var a := l.color_a
	var b := l.color_b
	match l.action:
		"flutter":
			_sphere(lure_model, 0.04, Vector3.ZERO, a, Vector3(1.5, 0.7, 0.8))
			_box(lure_model, Vector3(0.05, 0.025, 0.012), Vector3(0.01, 0.09, 0), b)
		"wobble":
			_sphere(lure_model, 0.05, Vector3.ZERO, a, Vector3(1.6, 0.8, 0.7))
			_box(lure_model, Vector3(0.04, 0.008, 0.04), Vector3(0.08, -0.02, 0), b)
		"drag":
			for k in 4:
				_sphere(lure_model, 0.018, Vector3(-k * 0.03, 0, 0), a)
		"hop":
			_sphere(lure_model, 0.025, Vector3(0.02, 0, 0), b)
			_sphere(lure_model, 0.03, Vector3(-0.03, 0, 0), a, Vector3(1.4, 0.7, 0.8))
		"walk":
			_sphere(lure_model, 0.05, Vector3.ZERO, a, Vector3(1.6, 0.9, 0.8))
			_box(lure_model, Vector3(0.012, 0.06, 0.06), Vector3(0.08, 0, 0), b)
		_:
			_sphere(lure_model, 0.025, Vector3.ZERO, b, Vector3(1.6, 0.8, 0.8))
			_box(lure_model, Vector3(0.012, 0.04, 0.03), Vector3(0.05, 0, 0), a)
	bait_model = Node3D.new()
	props.add_child(bait_model)
	if l.swims:
		_sphere(bait_model, 0.04, Vector3.ZERO, a, Vector3(1.7, 0.7, 0.6))
		_cone(bait_model, 0.03, 0.05, Vector3(-0.07, 0, 0), b).rotation.z = PI / 2
	else:
		for k in 4:
			_sphere(bait_model, 0.016, Vector3(sin(k) * 0.02, -k * 0.025, 0), a)


func _make_fish(f: FishActor) -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var cols: Array = FISH_COLORS.get(String(f.species.id), [Color(0.45, 0.48, 0.4), Color(0.8, 0.8, 0.72), Color(0.2, 0.2, 0.18)])
	var tex := f.species.sprite
	var sc := f.sprite.scale.x
	var length := (tex.get_width() if tex else 30) * sc * S
	var depth := (tex.get_height() if tex else 13) * sc * S * 0.8
	_sphere(body, 0.5, Vector3.ZERO, cols[0], Vector3(length * 0.82, depth, depth * 0.55))
	_sphere(body, 0.5, Vector3(0, -depth * 0.18, 0), cols[1], Vector3(length * 0.7, depth * 0.65, depth * 0.5))
	var sid := String(f.species.id)
	if sid == "largemouth":   # dark lateral band
		_box(body, Vector3(length * 0.6, depth * 0.14, depth * 0.57), Vector3(0, 0, 0), cols[2])
	elif sid == "brown_bullhead":   # whiskers
		for k in 3:
			_box(body, Vector3(length * 0.14, depth * 0.03, depth * 0.03), Vector3(length * 0.48, depth * (0.1 - k * 0.15), depth * 0.15), cols[2])
	elif sid == "smallmouth" or sid == "yellow_perch" or sid == "banded_sunfish":  # vertical bars
		for k in 4:
			_box(body, Vector3(length * 0.05, depth * 0.55, depth * 0.5), Vector3((k - 1.5) * length * 0.14, depth * 0.05, 0), cols[2])
	else:                                       # crappie speckles
		for k in 6:
			_box(body, Vector3(length * 0.06, length * 0.06, depth * 0.56), Vector3(_rng.randf_range(-0.3, 0.3) * length, _rng.randf_range(-0.1, 0.25) * depth, 0), cols[2])
	var tail := _cone(body, depth * 0.45, length * 0.28, Vector3(-length * 0.5, 0, 0), cols[0].darkened(0.1))
	tail.rotation.z = -PI / 2
	tail.scale = Vector3(1, 1, 0.25)
	var fin := _cone(body, length * 0.2, depth * 0.45, Vector3(-length * 0.02, depth * 0.45, 0), cols[0].darkened(0.15))
	fin.scale = Vector3(1, 1, 0.15)
	_sphere(body, depth * 0.09, Vector3(length * 0.32, depth * 0.1, depth * 0.27), Color(0.08, 0.08, 0.07))
	_sphere(body, depth * 0.09, Vector3(length * 0.32, depth * 0.1, -depth * 0.27), Color(0.08, 0.08, 0.07))
	root.set_meta("yaw", 0.0)
	scene.add_child(root)
	return root


# ------------------------------------------------------------ per frame

func _process(dt: float) -> void:
	if active and uw and uw.visible:
		_update(dt)


func _update(dt: float) -> void:
	_t += dt
	_intro = maxf(0.0, _intro - dt)
	# camera: drops from a high look across the lake down to the waterline
	var k := 1.0 - _intro / INTRO_TIME
	k = 1.0 - pow(1.0 - k, 3.0)
	var pitch := lerpf(deg_to_rad(42.0), PITCH, k)
	var target := px(Vector2(uw.cam_x + UnderwaterView.W * 0.5, UnderwaterView.H * 0.5))
	camera.size = UnderwaterView.H * S * cos(pitch) * lerpf(1.5, 1.0, k)
	var eye := target + Vector3(0, sin(pitch), cos(pitch)) * 7.0
	camera.look_at_from_position(global_position + eye, global_position + target, Vector3.UP)
	uw.modulate.a = clampf((k - 0.6) / 0.4, 0.0, 1.0)
	var lum := clampf(iso.env.ambient_light_color.get_luminance() * 1.6, 0.12, 1.0)
	for m in _glow_mats:
		m.albedo_color = Color(lum, lum, lum, m.albedo_color.a)
	# weeds sway
	for w in weeds:
		w.rotation.z = sin(_t * 1.5 + float(w.get_meta("phase"))) * 0.08
	# lure, bobber, bait
	var l := uw.lure
	var face := 0.0 if uw.dir < 0.0 else PI   # lures point back toward the angler
	bobber_model.visible = l.uses_bobber
	bait_model.visible = l.uses_bobber
	lure_model.visible = not l.uses_bobber and not (uw.fight and uw.hooked)
	if l.uses_bobber:
		bobber_model.position = px(uw.bobber_draw_pos() + Vector2(0, 1), 0.0)
		bait_model.position = px(uw.bait_pos, 0.0)
		bait_model.rotation.y = 0.0 if sin(uw._t * 1.6) > 0.0 else PI
	else:
		lure_model.position = px(uw.lure_pos, 0.0)
		lure_model.rotation.y = face
	# rod from the angler's hands to the tip the 2D line starts from
	var base2 := Vector2(uw.angler_x, UnderwaterView.SURF_Y - (8.0 if uw.in_boat else (6.0 if uw.on_dock else 8.0)))
	var hand := px(base2 + Vector2(uw.dir * 8.0, -22.0), 0.15)
	var tip2 := uw.rod_tip()
	if uw.fight:
		var bend := uw.fight.tension_frac() * 10.0
		tip2 += Vector2(uw.dir * -bend * 0.4, bend)
	_orient_stick(rod, hand, px(tip2, 0.0))
	# fish
	var seen := {}
	for f in uw.fish:
		if not is_instance_valid(f):
			continue
		seen[f] = true
		var m: Node3D = fish_models.get(f)
		if m == null:
			m = _make_fish(f)
			fish_models[f] = m
		m.visible = f.visible
		var right: bool = f.sprite.flip_h
		var yaw_goal := 0.0 if right else PI
		var yaw: float = lerp_angle(float(m.get_meta("yaw")), yaw_goal, clampf(dt * 8.0, 0.0, 1.0)) if dt > 0.0 else yaw_goal
		m.set_meta("yaw", yaw)
		var pitch_f := clampf(atan2(-f.vel.y, absf(f.vel.x) + 4.0), -0.5, 0.5) * 0.6
		var roll: float = (pitch_f if right else -pitch_f) - f.sprite.rotation
		m.basis = Basis(Vector3(0, 0, 1), roll) * Basis(Vector3.UP, yaw)
		m.position = px(f.position, -0.05)
		var tail_wag := sin(_t * (14.0 if f.vel.length() > 20.0 else 6.0) + m.get_instance_id()) * 0.12
		(m.get_node("Body") as Node3D).rotation.y = tail_wag
	for f in fish_models.keys():
		if not seen.has(f):
			fish_models[f].queue_free()
			fish_models.erase(f)


# ------------------------------------------------------------ mesh helpers

func _sphere(parent: Node3D, r: float, pos: Vector3, col: Color, squash := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 8
	m.rings = 4
	mi.mesh = m
	mi.material_override = iso._mat(col)
	mi.position = pos
	mi.scale = squash
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	mi.mesh = m
	mi.material_override = iso._mat(col)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cone(parent: Node3D, r: float, h: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := _cyl(parent, r, h, pos, col)
	(mi.mesh as CylinderMesh).top_radius = 0.0
	return mi


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	return iso._box(parent, size, pos, col)


func _stick(parent: Node3D, a: Vector3, b: Vector3, r: float, col: Color) -> MeshInstance3D:
	var mi := _cyl(parent, r, 1.0, Vector3.ZERO, col)
	_orient_stick(mi, a, b)
	return mi


## Stretches a unit-height cylinder between two points.
func _orient_stick(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := maxf(0.001, d.length())
	var up := d / len
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var fwd := side.cross(up)
	mi.basis = Basis(side, up * len, fwd)
	mi.position = (a + b) * 0.5
