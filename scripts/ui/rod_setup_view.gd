class_name RodSetupView
extends TextureRect
## The rod you're holding, beside the open tackle box: the same rod and reel as in your
## hand (FishingRod), held up close with the tip reaching away, and the end of its line
## hanging in front of you with what's tied on: bobber, wire leader, hook and bait or lure.
## The spool shows how much line is on it, the bobber slides up as you set it deeper, the
## drag turns, and a roll of line you're thinking of spooling on takes the lure's place.

const SideTackle := preload("res://scripts/iso/side_tackle.gd")
const STEEL := Color(0.72, 0.72, 0.70)
const REST := Vector3(-0.092, -0.115, -0.62)      # the grip, in front of the camera
const RIG_X := 0.062                              # the hanging line
const RIG_Z := -0.60
const LURE_Y := -0.13                             # where the lure hangs
const ROLL_AT := Vector3(0.060, 0.035, -0.60)      # (up beside the blank, clear of the reel)

var _vp: SubViewport
var _cam: Camera3D
var _hold: Node3D                # holds the rod; slides when you flip to another
var _rod: FishingRod
var _reel_line: Node3D           # the line wound on the reel
var _rig: Node3D
var _bobber: Node3D
var _tied: Node3D                # hook and bait, or lure
var _roll: Node3D
var _thread: ImmediateMesh
var _wire: ImmediateMesh
var _rig_key := ""
var _rod_key := ""
var _bob_y := 0.0
var _t := 0.0
var _slide := 0.0                # -1..1: the rod on its way in from a side
var _winding := 0.0              # 1 -> 0 while fresh line winds on
var _fill := 1.0                 # 0..1, eased
var _want_fill := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func setup(px: Vector2) -> void:
	custom_minimum_size = px
	size = px
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.86, 0.84, 0.78)
	env.environment.ambient_light_energy = 0.65
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -28, 0)
	sun.light_energy = 1.15
	sun.light_color = Color(1.0, 0.95, 0.86)
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.near = 0.02
	_cam.far = 10.0
	_vp.add_child(_cam)
	_hold = Node3D.new()
	_vp.add_child(_hold)
	_rig = Node3D.new()
	_vp.add_child(_rig)
	_thread = _line_mesh(Color("e6e8dc"))
	_wire = _line_mesh(STEEL)
	refresh()
	_bob_y = _bobber_y()
	_fill = _want_fill


func _line_mesh(col: Color) -> ImmediateMesh:
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	mi.material_override = m
	_vp.add_child(mi)
	return im


## Shows what GameState says you're holding now. `from` is the side a new rod comes in
## from (-1 left, 1 right).
func refresh(from := 0) -> void:
	var rod := GameState.rod()
	var key := "%s %s %s" % [GameState.equipped_rod, GameState.reel().id, GameState.line().id]
	if rod == null:
		key = ""
	if key != _rod_key:
		_rod_key = key
		if _rod:
			_hold.remove_child(_rod)
			_rod.queue_free()
			_rod = null
		_reel_line = null
		if rod:
			_rod = FishingRod.make(rod, GameState.reel(), GameState.line())
			_hold.add_child(_rod)
			_shorten()
			_rod.bend(Vector3(0, 0, -1 if _rod.spinning else 1), 0.22)
			_reel_line = _rod.reel.find_child("Line", true, false) as Node3D
		_slide = float(from)
	_want_fill = clampf(GameState.spooled_m() / maxf(GameState.line_capacity(), 1.0), 0.0, 1.0)
	if _rod:
		_set_drag()
	var l := GameState.lure()
	var rig := "%s %s" % [GameState.equipped_lure if l and GameState.lure_count(l.id) > 0 else &"", GameState.leader_on()]
	if rig != _rig_key:
		_rig_key = rig
		_build_rig(l if l and GameState.lure_count(l.id) > 0 else null)


## Draws the blank in, so a two-metre rod fits beside the box from the grip to the tip.
func _shorten() -> void:
	var k := (0.42 + 0.12 * _rod.length) / (_rod.length + _rod.butt - _rod.blank_start)
	for i in _rod.joints.size():
		var j := _rod.joints[i]
		if i > 0:
			j.position.y *= k
		for n in j.get_children():
			if n is MeshInstance3D:
				n.scale.y = k
			elif n is Marker3D:
				n.position.y *= k


## Winds fresh line onto the reel, from empty.
func wind() -> void:
	_winding = 1.0
	_fill = 0.0


## A roll of line you could put on, held up instead of the lure (null: none).
func show_roll(line: LineData) -> void:
	if _roll:
		_roll.queue_free()
		_roll = null
	if line == null:
		return
	_roll = Node3D.new()
	var m := ShopPacks.make(line)
	_roll.add_child(m)
	_fit(m, 0.07)
	_roll.position = ROLL_AT
	_vp.add_child(_roll)
	ShopPacks.bake(self)      # (prints its label)


func _set_drag() -> void:
	var d := _rod.reel.find_child("Drag", true, false) as Node3D
	if d == null:
		return
	# (as ReelView turns it)
	d.rotation = Vector3(-GameState.drag * 4.0, 0, 0) if _rod.spinning else Vector3(0, 0, -GameState.drag * 3.0)


# ------------------------------------------------------------ the end of the line

## Scales a model so its longest side is `length`, centred on its parent.
func _fit(m: Node3D, length: float) -> void:
	var box := ItemView._bounds(m.get_parent())
	var k := length / maxf(maxf(box.size.x, box.size.y), maxf(box.size.z, 0.001))
	m.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), -box.get_center() * k) * m.transform


func _build_rig(l: LureData) -> void:
	for n in _rig.get_children():
		n.queue_free()
	_bobber = null
	_tied = null
	if l == null:
		return
	if l.uses_bobber:
		_bobber = SideTackle.bobber()
		_bobber.scale = Vector3.ONE * 0.27
		_rig.add_child(_bobber)
	_tied = Node3D.new()
	_rig.add_child(_tied)
	if l.uses_bobber:
		_tied.add_child(_hook())
	if l.uses_bobber and l.prey == "worm":
		var w := SideTackle.worm(true, 0.3, 0.019, l.color_a, l.color_b, 0.0, 1.0)
		w.scale = Vector3.ONE * 0.27
		w.position.y = -0.026
		_tied.add_child(w)
		return
	if l.id == &"bread":      # a pinch of it squeezed round the hook, not the loaf
		for ball in [[0.009, Vector3(0.007, -0.027, 0), l.color_a], [0.005, Vector3(0.012, -0.022, 0.003), l.color_b]]:
			var m := MeshInstance3D.new()
			m.mesh = ItemView._sph(ball[0])
			m.material_override = ItemView._mat(ball[2], 0.95)
			m.position = ball[1]
			_tied.add_child(m)
		return
	var turn := Node3D.new()
	_tied.add_child(turn)
	var m := ItemView.model_for(l)
	turn.add_child(m)
	_fit(m, 0.075)
	if l.uses_bobber:
		turn.position.y = -0.03       # (bait hangs level, hooked through the back)
	else:
		turn.rotation.z = PI / 2.0    # a lure hangs by its nose
		turn.position.y = -0.0375


## A plain bait hook, its eye at the origin.
func _hook() -> MeshInstance3D:
	var pts := PackedVector3Array([Vector3.ZERO, Vector3(0, -0.022, 0)])
	for i in 9:
		var a := PI + PI * i / 8.0
		pts.append(Vector3(0.007 + cos(a) * 0.007, -0.022 + sin(a) * 0.007, 0))
	pts.append(Vector3(0.014, -0.015, 0))
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size() - 1:
		var d := (pts[i + 1] - pts[i]).normalized()
		var u := d.cross(Vector3.BACK)
		for k in 6:
			var c0 := (u * cos(TAU * k / 6.0) + Vector3.BACK * sin(TAU * k / 6.0))
			var c1 := (u * cos(TAU * (k + 1) / 6.0) + Vector3.BACK * sin(TAU * (k + 1) / 6.0))
			for p in [[pts[i], c0], [pts[i + 1], c0], [pts[i + 1], c1], [pts[i], c0], [pts[i + 1], c1], [pts[i], c1]]:
				st.set_normal(p[1])
				st.add_vertex(p[0] + p[1] * 0.0007)
	st.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = STEEL
	m.metallic = 0.6
	m.roughness = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi


## Deeper means more line under the bobber (0.5 .. 6 m, squeezed to fit; deeper looks the same).
func _bobber_y() -> float:
	return LURE_Y + lerpf(0.055, 0.25, clampf((GameState.bobber_depth_m - 0.5) / 5.5, 0.0, 1.0))


# ------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	_fit_resolution()
	_t += dt
	_slide = lerpf(_slide, 0.0, 1.0 - exp(-10.0 * dt))
	# the rod reaches up and away, turned side on so the reel sits on the right of it
	var up := Vector3(0.10, 0.62, -0.78).normalized()
	var near := (Vector3(0.12, 0, 1) - up * up.dot(Vector3(0.12, 0, 1))).normalized()
	var x := near if _rod and _rod.spinning else -near
	_hold.transform = Transform3D(Basis(x, up, x.cross(up)), REST - Vector3(0, absf(_slide) * 0.35, 0))
	_hold.rotate_object_local(Vector3.UP, sin(_t * 0.6) * 0.06 + _slide * 0.8)
	if _winding > 0.0:
		_winding = maxf(0.0, _winding - dt / 1.1)
		_fill = _want_fill * (1.0 - _winding)
	else:
		_fill = lerpf(_fill, _want_fill, 1.0 - exp(-8.0 * dt))
	if _rod:
		_rod.set_crank(_rod.crank + (dt * 16.0 if _winding > 0.0 else 0.0))
		_set_spool()
	if _roll:
		_roll.rotation.y = sin(_t * 0.8) * 0.4
	_hang(dt)


## How full the spool looks (the same rule as the reel in the fishing view).
func _set_spool() -> void:
	if _reel_line == null:
		return
	var lo := SpincastReel.ARBOR if _rod.spincast else (ReelView.SPIN_ARBOR if _rod.spinning else ReelView.CAST_ARBOR)
	var hi := SpincastReel.LIP if _rod.spincast else (ReelView.SPIN_LIP if _rod.spinning else ReelView.CAST_LIP)
	var r := lerpf(lo, hi, _fill * _fill * _fill)
	_reel_line.scale = Vector3(1, r, r) if (_rod.spinning or _rod.spincast) else Vector3(r, r, 1)


func _hang(dt: float) -> void:
	_thread.clear_surfaces()
	_wire.clear_surfaces()
	if _rod == null or _roll:
		_rig.visible = false
		return
	_rig.visible = true
	var sway := sin(_t * 1.3) * 0.0025
	var at := Vector3(RIG_X + sway, LURE_Y, RIG_Z)
	var pts := PackedVector3Array([_rod.tip_position()])
	if _bobber:
		_bob_y = lerpf(_bob_y, _bobber_y(), 1.0 - exp(-10.0 * dt))
		_bobber.position = Vector3(RIG_X + sway * 0.5, _bob_y, RIG_Z)
		pts.append(_bobber.position)
	if _tied:
		_tied.position = at
		_tied.rotation.y = sin(_t * 0.7) * 0.35
		if GameState.leader_on():
			var top := at + Vector3(0, 0.035, 0)
			pts.append(top)
			_wire.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			_ribbon(_wire, top, at, 0.0009)
			_ribbon(_wire, top + Vector3(0, 0.003, 0), top - Vector3(0, 0.003, 0), 0.0022)
			_wire.surface_end()
		else:
			pts.append(at)
	if pts.size() < 2:
		return
	_thread.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size() - 1:
		_ribbon(_thread, pts[i], pts[i + 1], 0.0004)
	_thread.surface_end()


## A strip of line from a to b that always faces the camera, `r` half as wide up close
## and no thinner in the distance.
func _ribbon(im: ImmediateMesh, a: Vector3, b: Vector3, r: float) -> void:
	var across := (b - a).cross(Vector3.BACK).normalized()
	var ra := across * r * maxf(1.0, -a.z / 0.6)
	var rb := across * r * maxf(1.0, -b.z / 0.6)
	for p in [a - ra, b - rb, b + rb, a - ra, b + rb, a + ra, a - ra, b + rb, b - rb, a - ra, a + ra, b + rb]:
		im.surface_add_vertex(p)


## Renders 1:1 with the screen pixels it covers (see ReelView._fit_resolution).
func _fit_resolution() -> void:
	var k := get_global_transform_with_canvas().get_scale().x * get_viewport().get_final_transform().get_scale().x
	var want := Vector2i((size * maxf(k, 1.0)).round()).clamp(Vector2i(64, 64), Vector2i(1600, 1600))
	if want != _vp.size:
		_vp.size = want
