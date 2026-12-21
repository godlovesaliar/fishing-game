class_name TruckProps
extends Node3D
## The old truck in the 3D world (Story has the state): rusting in the Turner woods off
## the old dirt road until Joe tows it, the parts it's missing lying around the pond once
## you've seen it, then running again wherever you last parked it (the bait shop lot, the
## yard by the 'Gwam ramp), with the canoe or the SynergyCo barrel in the bed when it's
## loaded, and the hand cart in its own slot at the front of the bed. Rebuilt whenever
## the story moves. Models: tools/blender/build_truck.py.

const WRECK := "res://assets/models/props/truck_wreck.glb"
const TRUCK := "res://assets/models/props/truck.glb"
const WHEEL := "res://assets/models/props/truck_wheel.glb"
## Where the wheels go (truck-local: front is +X, left is -Z) and how big they are.
const LIFT := 0.01   # (on the drawn road's surface, a hair up so the tires don't sink in)
const WHEELS := [Vector3(0.60, 0.165 + LIFT, -0.335), Vector3(0.60, 0.165 + LIFT, 0.335), Vector3(-0.56, 0.165 + LIFT, -0.335), Vector3(-0.56, 0.165 + LIFT, 0.335)]
const WHEEL_R := 0.165
const STEER_ANGLE := 0.5      # front wheels at full lock (rad)
## Headlights: two beams down the road ahead, after dark while you're driving (like the
## headlamp, a bit stronger and longer).
const LIGHT_COLOR := Color(1.0, 0.93, 0.78)
const LIGHT_ENERGY := 16.0
const LIGHT_RANGE := 16.0
const LIGHT_ANGLE := 34.0
const WRECK_YAW := 0.4
## The canoe upside down in the bed: its bow up against the cab, the stern out past the
## tailgate (truck-local, map units).
const CANOE_IN_BED := Vector3(-0.98, 0.83, 0.0)   # (its upswept bow clears the back of the cab)
## The bed (truck-local): floor height, and the two slots. The hand cart's slot is up
## against the cab, the cart standing on its wheels crosswise (handle to the right
## side); the barrel stands at the back by the tailgate (it can't share with the canoe).
const BED_FLOOR := 0.41
const CART_IN_BED := Vector3(-0.37, 0.41, -0.09)
const BARREL_IN_BED := Vector3(-0.80, 0.41, 0.0)

var w: IsoWorld
var _truck: Node3D         # the running truck (follows the one you drive on the map)
var _body: Node3D          # its model, leaning on the springs
var _lean := Vector2.ZERO  # (pitch, roll), eased
var _wheels: Array = []    # [steer pivot, spinning wheel] per wheel (front two first)
var _spin := 0.0           # wheel turn so far (rad)
var _lights: Array = []    # the headlight beams and their glow
var _lens_mat: StandardMaterial3D
var _light := 0.0          # headlights now, 0 to 1


func build(world: IsoWorld) -> void:
	w = world
	Story.changed.connect(refresh)
	refresh()


func refresh() -> void:
	for ch in get_children():
		ch.queue_free()
	if not Story.active():
		return
	if GameState.at_home() and Story.truck == "wreck":
		_put(_model(WRECK), Story.TRUCK_WRECK_AT, WRECK_YAW)
		if Story.flag("saw_truck"):
			for id in Story.TRUCK_PARTS:
				if not id in Story.truck_parts and id != Story.cart_part:
					_put(part_model(id), Story.part_pos(id), float(hash(id) % 628) / 100.0)
	_truck = null
	_body = null
	_wheels = []
	_lights = []
	if Story.truck_here():
		var t := _model(TRUCK)
		if t:
			_truck = Node3D.new()
			_body = t
			t.position.y = LIFT
			_truck.add_child(t)
			_put(_truck, Story.truck_spot(), Story.truck_yaw())
			_truck.position.y = w.surface_h(_truck.position.x, _truck.position.z)
			if Story.canoe_in_bed:
				t.add_child(canoe_model())
			if Story.cart_in_truck:
				var c := HandCart.new()
				c.position = CART_IN_BED
				c.rotation.y = PI / 2.0
				t.add_child(c)
			if Story.barrel == "bed":
				var b := StoryProps.make_barrel(true)
				b.position = BARREL_IN_BED
				b.rotation.y = 0.6
				t.add_child(b)
			_add_wheels()
			_add_lights()


## (The hand cart, parked or pushed, is CartProps'.)
func _process(dt: float) -> void:
	if w == null or w.player_model == null or w.ow == null:
		return
	_follow_truck(w.ow.player.truck, dt)


## Four wheels under the body (they stay on the ground while the body leans on its
## springs); the front pair steer.
func _add_wheels() -> void:
	if not ResourceLoader.exists(WHEEL):
		return
	var scene := load(WHEEL) as PackedScene
	for at in WHEELS:
		var pivot := Node3D.new()
		pivot.position = at
		var wheel := scene.instantiate() as Node3D
		pivot.add_child(wheel)
		_truck.add_child(pivot)
		_wheels.append([pivot, wheel])


func _add_lights() -> void:
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.albedo_color = Color(0.95, 0.93, 0.85)
	_lens_mat.emission_enabled = true
	_lens_mat.emission = LIGHT_COLOR
	_lens_mat.emission_energy_multiplier = 0.0
	for z in [-0.265, 0.265]:
		var lens := MeshInstance3D.new()   # a glow over each square headlight
		var bm := BoxMesh.new()
		bm.size = Vector3(0.006, 0.06, 0.097)
		lens.mesh = bm
		lens.material_override = _lens_mat
		lens.position = Vector3(1.02, 0.465, z)
		_body.add_child(lens)
		var beam := SpotLight3D.new()
		beam.light_color = LIGHT_COLOR
		beam.spot_range = LIGHT_RANGE
		beam.spot_angle = LIGHT_ANGLE
		beam.spot_attenuation = 0.6
		beam.spot_angle_attenuation = 0.7
		beam.shadow_enabled = false
		beam.position = Vector3(1.03, 0.465, z)
		_body.add_child(beam)
		beam.look_at_from_position(beam.position, Vector3(7.0, -0.15, z * 4.0), Vector3.UP)
		beam.visible = false
		_lights.append(beam)
	var fill := OmniLight3D.new()   # (a soft pool just ahead, so the bumper isn't in the dark)
	fill.light_color = LIGHT_COLOR
	fill.omni_range = 3.0
	fill.position = Vector3(1.6, 0.6, 0.0)
	fill.visible = false
	_body.add_child(fill)
	_lights.append(fill)


## The truck on the map moves; the model goes with it, nosing down under the brakes,
## squatting when it pulls away, leaning out of turns, and jolting when it hits something.
func _follow_truck(t: Truck, dt: float) -> void:
	if t == null or _truck == null or not is_instance_valid(_truck):
		return
	var at := t.position / LakeMap.TILE
	var gy := w.surface_h(at.x, at.y)   # (the road's drawn on top of the ground)
	_truck.position = Vector3(at.x, lerpf(_truck.position.y, gy, clampf(dt * 12.0, 0.0, 1.0)), at.y)
	_truck.rotation.y = -t.heading
	var k := clampf(absf(t.speed) / Truck.MAX_SPEED, 0.0, 1.0)
	var want := Vector2(clampf(t.accel_now / 900.0, -0.05, 0.05), clampf(-t.steer * k * 0.07, -0.07, 0.07))
	if t.flat:
		want.y += 0.045   # (down on the blown corner)
	_lean = _lean.lerp(want, clampf(dt * 5.0, 0.0, 1.0))
	var shake := 0.0
	if t.ground != "road" and k > 0.05:
		shake = sin(Time.get_ticks_msec() * 0.031) * 0.012 * k   # (rough going off the road)
	_body.rotation = Vector3(_lean.y + shake + t.bump * 0.05 * sin(Time.get_ticks_msec() * 0.05), 0.0, _lean.x + t.bump * 0.06)
	# wheels roll with the ground covered, the front pair turn with the wheel
	_spin = wrapf(_spin - t.speed / LakeMap.TILE * dt / WHEEL_R, -TAU, TAU)
	for i in _wheels.size():
		var pv: Node3D = _wheels[i][0]
		var wh: Node3D = _wheels[i][1]
		wh.rotation.z = _spin
		if i < 2:
			pv.rotation.y = -t.steer * STEER_ANGLE
	# headlights after dark while someone's at the wheel
	var lit := 0.0
	if w.ow.player.driving:
		lit = clampf((0.4 - WorldClock.daylight()) / 0.25, 0.0, 1.0)
	_light = move_toward(_light, lit, dt * 3.0)
	for l in _lights:
		l.visible = _light > 0.01
		l.light_energy = (LIGHT_ENERGY if l is SpotLight3D else 1.4) * _light
	if _lens_mat:
		_lens_mat.emission_energy_multiplier = 2.5 * _light


static func _box_mesh(parent: Node3D, size: Vector3, at: Vector3, rot: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.rotation = rot
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	mi.material_override = m
	parent.add_child(mi)


static func _cyl_mesh(parent: Node3D, r: float, h: float, at: Vector3, rot: Vector3, col: Color, segs := 8) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = at
	mi.rotation = rot
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	mi.material_override = m
	parent.add_child(mi)


## The hand cart (scripts/iso/hand_cart.gd).
static func hand_cart() -> Node3D:
	return HandCart.new()


## Logs stacked crosswise on the cart (up to nine).
static func log_load(n: int) -> Node3D:
	var root := Node3D.new()
	var k := 0
	for row in 3:
		for i in 3 - row:
			if k >= n:
				return root
			var z := (i - (2 - row) * 0.5) * 0.11
			_cyl_mesh(root, 0.05, 0.46, Vector3(0, 0.19 + row * 0.09, z), Vector3(PI / 2, 0, 0), Color(0.42, 0.3, 0.2).darkened(0.08 * ((k * 7) % 3)), 7)
			k += 1
	return root


func _model(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	return (load(path) as PackedScene).instantiate() as Node3D


func _put(n: Node3D, p: Vector2, yaw: float) -> void:
	if n == null:
		return
	n.position = Vector3(p.x, w.ground_h(p.x, p.y), p.y)
	n.rotation.y = yaw
	add_child(n)
	if Angler.CRISP:
		w._occlude(n)


## The canoe keel up in the truck bed, a red rag on the stern.
static func canoe_model() -> Node3D:
	var root := Node3D.new()
	root.position = CANOE_IN_BED
	if ResourceLoader.exists(IsoWorld.CANOE_MODEL):
		var m := (load(IsoWorld.CANOE_MODEL) as PackedScene).instantiate() as Node3D
		m.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
		m.rotation = Vector3(PI, 0.0, 0.0)
		root.add_child(m)
	var rag := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.02, 0.1, 0.08)
	rag.mesh = bm
	rag.position = Vector3(-0.9, -0.02, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.12, 0.08)
	rag.material_override = mat
	root.add_child(rag)
	return root


## The truck's missing parts, lying where they turn up (map units, on the ground).
static func part_model(id: String) -> Node3D:
	var root := Node3D.new()
	var add := func(mesh: Mesh, at: Vector3, rot: Vector3, col: Color, rough := 0.85) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = at
		mi.rotation = rot
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		mi.material_override = m
		root.add_child(mi)
	var box := func(size: Vector3) -> BoxMesh:
		var b := BoxMesh.new()
		b.size = size
		return b
	var cyl := func(r: float, h: float) -> CylinderMesh:
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = h
		c.radial_segments = 10
		return c
	match id:
		"battery":   # a black box, red and black posts
			add.call(box.call(Vector3(0.2, 0.15, 0.13)), Vector3(0, 0.075, 0), Vector3.ZERO, Color(0.08, 0.08, 0.09))
			add.call(box.call(Vector3(0.2, 0.012, 0.13)), Vector3(0, 0.155, 0), Vector3.ZERO, Color(0.85, 0.72, 0.15))
			add.call(cyl.call(0.015, 0.03), Vector3(0.06, 0.17, 0.03), Vector3.ZERO, Color(0.75, 0.1, 0.08))
			add.call(cyl.call(0.015, 0.03), Vector3(-0.06, 0.17, 0.03), Vector3.ZERO, Color(0.1, 0.1, 0.1))
		"tire":   # a wheel lying flat, rim and all
			var t := TorusMesh.new()
			t.inner_radius = 0.07
			t.outer_radius = 0.16
			t.rings = 16
			add.call(t, Vector3(0, 0.045, 0), Vector3.ZERO, Color(0.07, 0.07, 0.07), 0.95)
			add.call(cyl.call(0.075, 0.07), Vector3(0, 0.045, 0), Vector3.ZERO, Color(0.62, 0.6, 0.56), 0.5)
		"gas_can":   # a red jerry can on its side
			add.call(box.call(Vector3(0.22, 0.17, 0.09)), Vector3(0, 0.085, 0), Vector3.ZERO, Color(0.72, 0.12, 0.08), 0.6)
			add.call(cyl.call(0.02, 0.06), Vector3(0.08, 0.19, 0), Vector3(0, 0, -0.5), Color(0.15, 0.15, 0.15))
			add.call(box.call(Vector3(0.1, 0.02, 0.03)), Vector3(-0.02, 0.18, 0), Vector3.ZERO, Color(0.6, 0.1, 0.07))
		"plugs":   # a small orange-and-blue box of spark plugs
			add.call(box.call(Vector3(0.14, 0.05, 0.09)), Vector3(0, 0.025, 0), Vector3(0, 0, 0), Color(0.88, 0.5, 0.12), 0.7)
			add.call(box.call(Vector3(0.141, 0.02, 0.091)), Vector3(0, 0.035, 0), Vector3.ZERO, Color(0.15, 0.3, 0.65), 0.7)
	return root
