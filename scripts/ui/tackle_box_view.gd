class_name TackleBoxView
extends TextureRect
## The tackle box in 3D (assets/models/tackle_box/tackle_box.glb, built by
## tools/blender/build_tackle_box.py): a two-sided cantilever box. Opening it swings the
## two lid halves out and down and raises the top trays out over the sides on their
## arms; opening it further lifts the lower trays out too, which uncovers the bait well
## in the bottom. Lures sit in the tray compartments, live bait in the well.
##
## Godot axes: X along the box, Y up, Z across it (+Z is the near side, toward the
## camera). A "spot" is one compartment: its tray, row and column.

const MODEL := "res://assets/models/tackle_box/tackle_box.glb"
const H := 0.13                      # height of the box's rim
const HINGE := Vector2(H + 0.002, 0.114)    # lid hinge (y, |z|)
const TRAY := Vector3(0.388, 0.028, 0.104)
## Tray resting and opened positions: (bottom y, centre |z|).
const UPPER_SHUT := Vector2(H - 0.031, 0.0525)
const UPPER_OPEN := Vector2(H + 0.05, 0.275)
const LOWER_SHUT := Vector2(H - 0.062, 0.0525)
const LOWER_OPEN := Vector2(H + 0.016, 0.155)
## A tray goes straight up until it is over the hinge, then out. The turn between the two:
## where it starts, its corner and where it ends. (The carry handle is just above, so the
## tray can't go much higher before it moves out.)
const TURN := [Vector2(H + 0.003, 0.0525), Vector2(H + 0.0075, 0.0525), Vector2(H + 0.0093, 0.074)]
const ARM_PIVOT := Vector2(H - 0.015, 0.04)    # (y, |z|) inside the box's end walls
const ARM_X := 0.1965
## The trays, top of the screen to the bottom: far upper, far lower, near lower, near upper.
enum { FAR_UPPER, FAR_LOWER, NEAR_LOWER, NEAR_UPPER }

## 0 shut, 1 lids open and the top trays out, 2 the lower trays out as well.
var level := 0.0
var target := 0.0
var selected := Vector3i(-1, -1, -1)   # (tray or -1 for the well, row, col)

var _vp: SubViewport
var _cam: Camera3D
var _box: Node3D
var _lids: Array = []                  # [far (R), near (L)]
var _trays: Array = []                 # Node3D per tray enum
var _arms: Array = []                  # per tray: [MeshInstance3D, MeshInstance3D]
var _paths: Array = []                 # per tray: Curve2D of its (bottom y, centre |z|)
var _items := {}                       # Vector3i spot -> Node3D holder
var _ring: MeshInstance3D
var _t := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


## Sets up the 3D scene at `px` canvas size.
func setup(px: Vector2) -> void:
	custom_minimum_size = px
	size = px
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.86, 0.84, 0.78)
	env.environment.ambient_light_energy = 0.55
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, -28, 0)
	sun.light_energy = 1.05
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 3.0
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 34.0
	_cam.near = 0.02
	_cam.far = 10.0
	_vp.add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 0.95, 0.78), Vector3(0.0, 0.07, 0.02))
	_box = Node3D.new()
	_box.position.x = -0.2
	_vp.add_child(_box)
	var scn := (load(MODEL) as PackedScene).instantiate()
	var parts := {}
	for n in scn.find_children("*", "MeshInstance3D", true, false):
		parts[String(n.name)] = n
	for n in parts.values():
		n.get_parent().remove_child(n)
	scn.free()
	for k in ["TB_Base", "TB_Handle"]:
		if parts.has(k):
			parts[k].transform = Transform3D.IDENTITY
			_box.add_child(parts[k])
	for k in ["TB_Lid_R", "TB_Lid_L"]:
		var holder := Node3D.new()
		holder.position = Vector3(0, HINGE.x, -HINGE.y if k == "TB_Lid_R" else HINGE.y)
		_box.add_child(holder)
		if parts.has(k):
			var m: MeshInstance3D = parts[k]
			m.transform = Transform3D.IDENTITY
			holder.add_child(m)
		_lids.append(holder)
	var tray_mesh: Mesh = parts["TB_Tray"].mesh if parts.has("TB_Tray") else null
	var arm_mat := StandardMaterial3D.new()
	arm_mat.albedo_color = Color("3e4236")
	arm_mat.roughness = 0.6
	for i in 4:
		var t := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = tray_mesh
		t.add_child(mi)
		_box.add_child(t)
		_trays.append(t)
		var shut := UPPER_SHUT if i in [FAR_UPPER, NEAR_UPPER] else LOWER_SHUT
		var open := UPPER_OPEN if i in [FAR_UPPER, NEAR_UPPER] else LOWER_OPEN
		_paths.append(_path_for(shut, open))
		var pair := []
		for sx in [-1.0, 1.0]:
			var arm := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.003, 0.007, 1.0)
			arm.mesh = bm
			arm.material_override = arm_mat
			arm.set_meta("x", sx * ARM_X)
			_box.add_child(arm)
			pair.append(arm)
		_arms.append(pair)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.9
	ring.outer_radius = 1.0
	ring.rings = 32
	_ring = MeshInstance3D.new()
	_ring.mesh = ring
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color("ece4d0")
	_ring.material_override = rm
	_box.add_child(_ring)
	_apply()


## A tray's way from `shut` to `open`: up past the hinge, round the turn, then out.
func _path_for(shut: Vector2, open: Vector2) -> Curve2D:
	var c := Curve2D.new()
	c.bake_interval = 0.001
	c.add_point(shut)
	c.add_point(TURN[0], Vector2.ZERO, (TURN[1] - TURN[0]) * 0.67)
	c.add_point(TURN[2], (TURN[1] - TURN[2]) * 0.67, (TURN[2] - TURN[1]) * 2.0)
	c.add_point(open, Vector2(0.0, -(open.y - TURN[2].y) * 0.4))
	return c


## A tray's place at opening fraction `f` (y of its bottom, |z| of its centre).
func _tray_at(i: int, f: float) -> Vector2:
	var c: Curve2D = _paths[i]
	return c.sample_baked(c.get_baked_length() * f)


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _process(dt: float) -> void:
	_t += dt
	if not is_equal_approx(level, target):
		level = move_toward(level, target, dt * 1.6)
	_apply()


func _apply() -> void:
	if _lids.is_empty():
		return
	var lid_f := _ease(level / 0.45)
	_lids[0].rotation.x = deg_to_rad(-190.0) * lid_f
	_lids[1].rotation.x = deg_to_rad(190.0) * lid_f
	var up_f := _ease((level - 0.3) / 0.7)
	var low_f := _ease(level - 1.0)
	for i in 4:
		var f := up_f if i in [FAR_UPPER, NEAR_UPPER] else low_f
		var sgn := -1.0 if i in [FAR_UPPER, FAR_LOWER] else 1.0
		var at := _tray_at(i, f)
		_trays[i].position = Vector3(0, at.x, sgn * at.y)
		var hold := Vector2(at.x + TRAY.y * 0.5, at.y)
		for arm in _arms[i]:
			var a := Vector3(arm.get_meta("x"), ARM_PIVOT.x, sgn * ARM_PIVOT.y)
			var b := Vector3(arm.get_meta("x"), hold.x, sgn * hold.y)
			arm.transform = Transform3D(Basis.looking_at(b - a, Vector3.RIGHT).scaled_local(Vector3(1, 1, a.distance_to(b))), (a + b) * 0.5)
	# the pencil ring round the chosen compartment, the lure in it lifted and turning
	_ring.visible = _items.has(selected)
	for spot in _items:
		var h: Node3D = _items[spot]
		var on: bool = spot == selected
		h.position.y = lerpf(h.position.y, (0.012 + float(h.get_meta("rest", 0.0)) + 0.004 * sin(_t * 3.0)) if on else float(h.get_meta("rest", 0.0)), 0.2)
		h.scale = h.scale.lerp(Vector3.ONE, 0.2)
		h.rotation.y = (sin(_t * 1.5) * 0.35) if on else lerp_angle(h.rotation.y, 0.0, 0.2)
	if _ring.visible:
		var g := _spot_global(selected)
		var sz := _spot_size(selected)
		_ring.position = g + Vector3(0, 0.003, 0)
		_ring.scale = Vector3(sz.x * 0.55, 0.002 / 0.1, sz.y * 0.55)


# ------------------------------------------------------------ compartments

## Centre of a compartment in box space, at the compartment's floor.
func _spot_global(spot: Vector3i) -> Vector3:
	if spot.x < 0:
		return Vector3(-0.135 + spot.z * 0.09, 0.012, -0.045)
	var t: Node3D = _trays[spot.x]
	return t.position + _spot_local(spot)


func _spot_local(spot: Vector3i) -> Vector3:
	var cw := TRAY.x / 4.0
	var x := -TRAY.x * 0.5 + cw * (spot.z + 0.5)
	# row 0 is the outer row (further from the box's middle line)
	var outward := -1.0 if spot.x in [FAR_UPPER, FAR_LOWER] else 1.0
	var z := outward * (TRAY.z * 0.25 if spot.y == 0 else -TRAY.z * 0.25)
	return Vector3(x, 0.003, z)


func _spot_size(spot: Vector3i) -> Vector2:
	if spot.x < 0:
		return Vector2(0.08, 0.1)
	return Vector2(TRAY.x / 4.0 - 0.006, TRAY.z * 0.5 - 0.006)


## Puts an item (its data resource) in a compartment, scaled to fit. With `drop` it comes
## down into the box from above (something you just bought).
func place(spot: Vector3i, res: Resource, drop := false) -> void:
	var holder := Node3D.new()
	var bagged := ShopPacks.kind_for(res) == "pouch"      # soft plastics stay in their bag
	var boxed := ShopPacks.kind_for(res) == "box"        # and mumpers in their box
	var model: Node3D
	if bagged:
		model = Node3D.new()
		var pack := ShopPacks.make(res)
		pack.rotation.x = -PI / 2.0      # on its back, across the compartment
		model.add_child(pack)
	elif boxed:
		model = ShopPacks.make(res)
		(model as BaitBox).open = 1.0
	else:
		model = ItemView.model_for(res)
	holder.add_child(model)
	var box := ItemView._bounds(holder)
	var room := _spot_size(spot)
	var tall := 0.05 if spot.x < 0 else 0.022
	if bagged:
		room.y *= 1.2
	if boxed:
		tall = 0.075                       # (the open lid stands up)
	var k := minf(room.x / maxf(box.size.x, 0.001), minf(room.y / maxf(box.size.z, 0.001), tall / maxf(box.size.y, 0.001))) * 0.85
	model.scale = Vector3.ONE * k
	model.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z) * k
	if bagged:
		holder.set_meta("rest", 0.026)     # (it's a bit wider than the compartment: it lies on the dividers)
	var parent: Node3D = _box if spot.x < 0 else _trays[spot.x]
	var base := Node3D.new()
	base.position = _spot_global(spot) if spot.x < 0 else _spot_local(spot)
	parent.add_child(base)
	base.add_child(holder)
	if drop:
		holder.position.y = 0.45
		holder.scale = Vector3.ONE * 1.5
	_items[spot] = holder


func clear_items() -> void:
	for spot in _items:
		(_items[spot] as Node3D).get_parent().queue_free()
	_items.clear()


## Where a compartment shows on the canvas (for placing marks beside it).
func spot_on_canvas(spot: Vector3i) -> Vector2:
	var g := _box.global_transform * _spot_global(spot)
	return _cam.unproject_position(g) / 3.0 + position
