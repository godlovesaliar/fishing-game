class_name TruckProps
extends Node3D
## The old truck in the 3D world (Story has the state): rusting in the Turner woods off
## the old dirt road until Joe tows it, the parts it's missing lying around the pond once
## you've seen it, then running again wherever you last parked it (the bait shop lot, the
## yard by the 'Gwam ramp), with the canoe in the bed when it's loaded. Rebuilt whenever
## the story moves. Models: tools/blender/build_truck.py.

const WRECK := "res://assets/models/props/truck_wreck.glb"
const TRUCK := "res://assets/models/props/truck.glb"
const WRECK_YAW := 0.4
## The canoe upside down in the bed: its bow up against the cab, the stern out past the
## tailgate (truck-local, map units).
const CANOE_IN_BED := Vector3(-0.84, 0.815, 0.0)

var w: IsoWorld
var _cart: Node3D          # the hand cart ahead of the angler, with a truck part or logs on it
var _cart_key := ""        # what's on it (rebuilt when that changes)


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
	_cart = null
	_cart_key = ""
	if Story.truck_here():
		var t := _model(TRUCK)
		_put(t, Story.truck_spot(), Story.truck_yaw())
		if Story.canoe_in_bed and t:
			t.add_child(canoe_model())


## The hand cart pushed ahead of the angler: a heavy truck part, or the logs that won't
## fit in the pack (StoryProps does the barrel's).
func _process(_dt: float) -> void:
	if w == null or w.player_model == null or w.ow == null:
		return
	var p = w.ow.player
	var key := ""
	if p.carrying == "cart_part" and Story.cart_part != "":
		key = "part:" + Story.cart_part
	elif p.carrying == "logs":
		key = "logs:%d" % mini(HomeBase.cart_logs(), 9)
	if key != _cart_key:
		_cart_key = key
		if _cart and is_instance_valid(_cart):
			_cart.queue_free()
		_cart = null
		if key != "":
			_cart = hand_cart()
			if key.begins_with("part:"):
				var pm := part_model(Story.cart_part)
				pm.position = Vector3(0, 0.14, 0)
				_cart.add_child(pm)
			else:
				_cart.add_child(log_load(HomeBase.cart_logs()))
			add_child(_cart)
	if _cart:
		var ahead := Vector3(p.facing.x, 0, p.facing.y) * 0.45
		var at: Vector3 = w.player_model.position + ahead
		_cart.position = Vector3(at.x, w.ground_h(at.x, at.z), at.z)
		_cart.rotation.y = -p.facing.angle()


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


## The same green two-wheeled hand cart StoryProps draws under the barrel.
static func hand_cart() -> Node3D:
	var c := Node3D.new()
	_box_mesh(c, Vector3(0.42, 0.04, 0.42), Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.3, 0.45, 0.3))
	for side in [-1.0, 1.0]:
		_cyl_mesh(c, 0.09, 0.04, Vector3(0, 0.09, side * 0.24), Vector3(PI / 2, 0, 0), Color(0.12, 0.12, 0.12), 10)
	_cyl_mesh(c, 0.015, 0.5, Vector3(-0.32, 0.3, 0), Vector3(0, 0, -0.9), Color(0.3, 0.3, 0.3), 5)
	return c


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
