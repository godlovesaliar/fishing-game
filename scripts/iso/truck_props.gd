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
## The canoe keel up on top: its gunwales on the cab roof and on a rack at the back of the
## bed, level, bow out over the windshield and the stern ending at the tailgate (clear of a
## trailer's boat). Booker 12-22, from his photos of canoes carried that way.
const CANOE_IN_BED := Vector3(-0.12, 0.955, 0.0)
const RACK_X := -0.86        # the bed rack's crossbar (truck-local)
const RACK_TOP := 0.745
## The bed (truck-local): floor height, and the two slots. The hand cart's slot is up
## against the cab, the cart standing on its wheels crosswise (handle to the right
## side); the barrel stands at the back by the tailgate (it can't share with the canoe).
const BED_FLOOR := 0.41
const CART_IN_BED := Vector3(-0.37, 0.41, -0.09)
const BARREL_IN_BED := Vector3(-0.80, 0.41, 0.0)

var w: IsoWorld
## The boat trailer (Truck has its sizes): where its axle and hull bunks are in the model,
## metres, as TownKit.trailer builds one for a hull TRAILER_L long.
const TownKit := preload("res://scripts/iso/town_kit.gd")
const TRAILER_L := 3.6
const TRAILER_AXLE := -0.29
const JON_ON_TRAILER := Vector3(0.0, 1.1, 0.1)
const TICKET_AT := Vector3(0.42, 0.64, 0.14)   # tucked on the windshield (truck-local)
static var _trailer_mesh: ArrayMesh
var _trailer: Node3D
var _ramps: Array = []
var _truck: Node3D         # the running truck (follows the one you drive on the map)
var _body: Node3D          # its model, leaning on the springs
var _lean := Vector2.ZERO  # (pitch, roll), eased
var _wheels: Array = []    # [steer pivot, spinning wheel] per wheel (front two first)
var _spin := 0.0           # wheel turn so far (rad)
var _lights: Array = []    # the headlight beams and their glow
var _lens_mat: StandardMaterial3D
var _light := 0.0          # headlights now, 0 to 1
var _foam: BoatWake


func build(world: IsoWorld) -> void:
	w = world
	_ramps = RampLot.ramps(w.map)
	Story.changed.connect(refresh)
	refresh()


func refresh() -> void:
	for ch in get_children():
		ch.queue_free()
	if not Story.active():
		return
	if GameState.map_id == Story.GWAM and Story.bass_for_sale():
		var sale := trailer_model(true, &"bass")
		_put(sale, Story.BASS_AT, Story.BASS_YAW)
		_sale_sign(sale)
	if GameState.at_home() and Story.truck == "wreck":
		_put(_model(WRECK), Story.TRUCK_WRECK_AT, WRECK_YAW)
		if Story.flag("saw_truck"):
			for id in Story.TRUCK_PARTS:
				if not id in Story.truck_parts and id != Story.cart_part:
					_put(part_model(id), Story.part_pos(id), float(hash(id) % 628) / 100.0)
	if GameState.at_home() and Story.flag("trailer_asked") and Story.trailer == "":
		for id in Story.TRAILER_PARTS:
			if not id in Story.trailer_parts:
				_put(part_model("hitch" if id == "hitch" else "tire"), Story.TRAILER_PARTS[id][1], float(hash(id) % 628) / 100.0)
	_trailer = null
	if Story.trailer_here():
		_trailer = trailer_model(Story.jon == "trailer", Story.hull)
		_put(_trailer, Story.axle_spot(), 0.0)
		_place_trailer()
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
			if Story.ticket:
				_box_mesh(t, Vector3(0.012, 0.11, 0.075), TICKET_AT, Vector3(0, 0, 0.75), Color(0.98, 0.86, 0.3))
			_add_wheels()
			_add_lights()


## (The hand cart, parked or pushed, is CartProps'.)
func _process(dt: float) -> void:
	if w == null or w.player_model == null or w.ow == null:
		return
	_follow_truck(w.ow.player.truck, dt)
	_place_trailer()


## Height of the ground, or of the launch ramp's slab where it runs under the water.
func _wheel_h(p: Vector2) -> float:
	var y := RampLot.slab_y(_ramps, p) if RampLot.past_shore(_ramps, p) > 0.0 else INF
	return y if y < INF else w.surface_h(p.x, p.y)


## The trailer stands on its axle with its tongue on the truck's ball (or its jack), so
## it tips as it goes down a ramp.
func _place_trailer() -> void:
	if _trailer == null or not is_instance_valid(_trailer):
		return
	var tongue := Story.tongue_spot()
	var heading := Story.trailer_heading
	var t: Truck = w.ow.player.truck
	if Story.trailer_hitched and t and t.towing:
		tongue = Truck.ball(t.position, t.heading) / LakeMap.TILE
		heading = t.trailer_heading
	var length := Truck.TRAILER_LEN / LakeMap.TILE
	var axle := tongue - Vector2.from_angle(heading) * length
	var y := _wheel_h(axle)
	var wet := RampLot.past_shore(_ramps, axle)   # (backed in deep enough, the frame goes under and the boat floats)
	if wet == -INF:
		wet = 0.3 + maxf(-y - 0.08, 0.0) * 4.0   # (off any old bank)
	if wet > 0.3:
		y -= clampf(wet - 0.3, 0.0, 1.0) * 0.35
	_trailer.position = Vector3(axle.x, y + LIFT, axle.y)
	_trailer.rotation = Vector3(0.0, -heading, atan2(_wheel_h(tongue) - y, length))


## The cardboard sign in the windshield of the bass boat out front of Harry's.
func _sale_sign(at: Node3D) -> void:
	for s in [-1.0, 1.0]:
		var t := Label3D.new()
		t.text = "FOR SALE\n$%d" % Story.BASS_PRICE
		t.font_size = 40
		t.pixel_size = 0.0032
		t.modulate = Color(0.75, 0.1, 0.08)
		t.outline_modulate = Color(0.95, 0.93, 0.85)
		t.outline_size = 14
		t.position = Vector3(0.25, 0.5, s * 0.66)
		t.rotation.y = 0.0 if s > 0.0 else PI
		at.add_child(t)


## The trailer, its axle at the origin and its tongue toward +X, with the jon boat on it.
static func trailer_model(boat: bool, hull := &"jon") -> Node3D:
	if _trailer_mesh == null:
		var m := TownKit.MB.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		TownKit.trailer(m, rng, TRAILER_L, 1.5)
		_trailer_mesh = m.commit()
	var root := Node3D.new()
	var turn := Node3D.new()
	turn.rotation.y = PI / 2.0   # (TownKit models point down +Z)
	turn.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
	root.add_child(turn)
	if hull == &"bass":
		turn.add_child(IsoWorld.BassBoat.on_trailer(boat))
		return root
	var mi := MeshInstance3D.new()
	mi.mesh = _trailer_mesh
	mi.material_override = TownKit.material()
	mi.position.z = -TRAILER_AXLE
	turn.add_child(mi)
	if boat and ResourceLoader.exists(IsoWorld.BOAT_MODEL):
		var b := (load(IsoWorld.BOAT_MODEL) as PackedScene).instantiate() as Node3D
		b.position = JON_ON_TRAILER + Vector3(0, 0, -TRAILER_AXLE)
		b.rotation.y = -PI / 2.0   # (the boat's model points down +X)
		turn.add_child(b)
	return root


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
	# it stands on its four wheels, so it noses down a bank and leans along a slope
	var f := Vector2.from_angle(t.heading) * 0.58
	var s := f.normalized().orthogonal() * 0.335   # (its left)
	var fl := _wheel_h(at + f + s)
	var fr := _wheel_h(at + f - s)
	var bl := _wheel_h(at - f + s)
	var br := _wheel_h(at - f - s)
	_truck.position = Vector3(at.x, lerpf(_truck.position.y, (fl + fr + bl + br) * 0.25, clampf(dt * 12.0, 0.0, 1.0)), at.y)
	var tip := atan2(fl + fr - bl - br, 2.0 * 1.16)
	var roll := atan2(fl + bl - fr - br, 2.0 * 0.67)
	_truck.rotation = Vector3(lerpf(_truck.rotation.x, roll, clampf(dt * 8.0, 0.0, 1.0)), -t.heading,
			lerpf(_truck.rotation.z, tip, clampf(dt * 8.0, 0.0, 1.0)))
	_splash(t, dt)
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


## Foam peeling off the truck while it rolls through the shallows.
func _splash(t: Truck, dt: float) -> void:
	var wet := t.water_depth(t.position, t.heading) > 0.04
	if not is_instance_valid(_foam):
		if not wet:
			return
		_foam = BoatWake.new()
		add_child(_foam)
		_foam.set_hull(0.75, 0.36, false)
	_foam.position = Vector3(_truck.position.x, 0.04, _truck.position.z)
	_foam.rotation.y = -t.heading if t.speed >= 0.0 else PI - t.heading
	_foam.drive(clampf(absf(t.speed) / 30.0, 0.0, 1.0) if wet else 0.0, dt)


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
	var c := CANOE_IN_BED
	var steel := Color(0.24, 0.25, 0.27)
	var strap := Color(0.85, 0.55, 0.12)
	# the rack at the back of the bed: two posts on the bed rails and a crossbar
	for z in [-0.335, 0.335]:
		_box_mesh(root, Vector3(0.035, RACK_TOP - 0.53, 0.035), Vector3(RACK_X, (RACK_TOP + 0.53) * 0.5, z) - c, Vector3.ZERO, steel)
	_box_mesh(root, Vector3(0.04, 0.03, 0.72), Vector3(RACK_X, RACK_TOP - 0.015, 0.0) - c, Vector3.ZERO, steel)
	# straps over the hull, down to the roof's edge and to the rack
	for x in [0.2, RACK_X]:
		_box_mesh(root, Vector3(0.03, 0.006, 0.36), Vector3(x, 1.0, 0.0) - c, Vector3.ZERO, strap)
		for side in [-1.0, 1.0]:
			var top := Vector3(x, 0.995, 0.18 * side)
			var low := Vector3(x, (0.77 if x > 0.0 else RACK_TOP - 0.03), 0.35 * side)
			var mid := (top + low) * 0.5 - c
			_box_mesh(root, Vector3(0.03, top.distance_to(low), 0.006), mid, Vector3(atan2(low.z - top.z, top.y - low.y) * -1.0, 0.0, 0.0), strap)
	# bow and stern lines down to the bumpers
	for ends in [[Vector3(0.74, 0.74, 0.0), Vector3(1.0, 0.34, 0.0)], [Vector3(-0.98, 0.74, 0.0), Vector3(-1.0, 0.33, 0.0)]]:
		var a: Vector3 = ends[0]
		var b: Vector3 = ends[1]
		_box_mesh(root, Vector3(0.008, a.distance_to(b), 0.008), (a + b) * 0.5 - c, Vector3(0.0, 0.0, atan2(b.x - a.x, a.y - b.y)), Color(0.9, 0.85, 0.3))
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
		"hitch":   # a rusty ball mount: the bar, the drop and the ball
			add.call(box.call(Vector3(0.24, 0.05, 0.05)), Vector3(0, 0.03, 0), Vector3.ZERO, Color(0.42, 0.26, 0.17))
			add.call(box.call(Vector3(0.09, 0.03, 0.09)), Vector3(0.13, 0.06, 0), Vector3.ZERO, Color(0.36, 0.23, 0.16))
			add.call(cyl.call(0.035, 0.07), Vector3(0.14, 0.1, 0), Vector3.ZERO, Color(0.6, 0.6, 0.58), 0.4)
		"gas_can":   # a red jerry can on its side
			add.call(box.call(Vector3(0.22, 0.17, 0.09)), Vector3(0, 0.085, 0), Vector3.ZERO, Color(0.72, 0.12, 0.08), 0.6)
			add.call(cyl.call(0.02, 0.06), Vector3(0.08, 0.19, 0), Vector3(0, 0, -0.5), Color(0.15, 0.15, 0.15))
			add.call(box.call(Vector3(0.1, 0.02, 0.03)), Vector3(-0.02, 0.18, 0), Vector3.ZERO, Color(0.6, 0.1, 0.07))
		"plugs":   # a small orange-and-blue box of spark plugs
			add.call(box.call(Vector3(0.14, 0.05, 0.09)), Vector3(0, 0.025, 0), Vector3(0, 0, 0), Color(0.88, 0.5, 0.12), 0.7)
			add.call(box.call(Vector3(0.141, 0.02, 0.091)), Vector3(0, 0.035, 0), Vector3.ZERO, Color(0.15, 0.3, 0.65), 0.7)
	return root
