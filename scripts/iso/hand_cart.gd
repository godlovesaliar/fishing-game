class_name HandCart
extends Node3D
## Story mode's hand cart: a big two-wheeled garden cart (weathered plank bed with
## green-painted side boards on a black steel frame, two pneumatic tires on steel rims,
## a pair of rear legs and a loop handle with a foam grip). Built from simple meshes,
## all in map units (a tile is about 2.5 m), front +X, the origin on the ground under the
## axle.
##
## `held` 0..1: parked it rests on its legs with the bed level; pushed, the handle comes
## up and the bed tips forward on the axle so the legs clear the ground. `roll(d)` turns
## the wheels for `d` units moved forward. `set_load(node)` puts something in the bed
## (the barrel, a truck part, logs): it rides on the bed's floor and tips with it.
##
## CartProps puts it in the world (parked, or pushed ahead of the angler) and works the
## angler's arms onto the grip (CartPose); TruckProps stands it in its slot in the bed.

const WHEEL_R := 0.105
const WHEEL_Z := 0.235          # wheel centre lines (either side of the bed)
const TILT := 0.13              # radians the bed tips forward when the handle's lifted
## The handle's grip, body-local (from the axle): where the hands go.
const GRIP := Vector3(-0.44, 0.255, 0.0)
const GRIP_HALF := 0.11         # hands this far either side of the middle
## How far ahead of the angler the cart's origin rides while pushed (tiles): the grip
## then sits just in front of the hips.
const REACH := 0.6

const STEEL := Color(0.10, 0.11, 0.10)
const PAINT := Color(0.29, 0.40, 0.27)     # faded green side boards
const WOOD := Color(0.56, 0.46, 0.33)      # weathered floor planks
const RUBBER := Color(0.07, 0.07, 0.07)
const RIM := Color(0.62, 0.62, 0.58)
const FOAM := Color(0.14, 0.14, 0.15)

var held := 0.0
var body: Node3D            # everything that tips on the axle
var load_root: Node3D       # the bed's floor (whatever's carried goes here)
var _wheels: Array = []
var _spin := 0.0
var _load: Node3D
var _bob := 0.0
var grip_l: Node3D          # markers on the grip (left/right as seen pushing it)
var grip_r: Node3D


func _init() -> void:
	name = "HandCart"
	body = Node3D.new()
	body.position = Vector3(0, WHEEL_R, 0)
	add_child(body)
	_build_bed()
	_build_handle()
	_build_legs()
	for s in [-1.0, 1.0]:
		_wheels.append(_build_wheel(s))
	# the axle between them
	_cyl(self, 0.009, WHEEL_Z * 2.0, Vector3(0, WHEEL_R, 0), Vector3(PI / 2, 0, 0), STEEL, 6)
	load_root = Node3D.new()
	load_root.position = Vector3(-0.01, 0.059, 0)
	body.add_child(load_root)
	grip_l = Node3D.new()
	grip_l.position = GRIP + Vector3(0, 0, -GRIP_HALF)
	body.add_child(grip_l)
	grip_r = Node3D.new()
	grip_r.position = GRIP + Vector3(0, 0, GRIP_HALF)
	body.add_child(grip_r)


func _process(_dt: float) -> void:
	var k := smoothstep(0.0, 1.0, held)
	body.rotation.z = -TILT * k
	body.position.y = WHEEL_R + _bob * k


## Something in the bed (replaces what was there; null empties it).
func set_load(n: Node3D) -> void:
	if _load and is_instance_valid(_load):
		_load.queue_free()
	_load = n
	if n:
		load_root.add_child(n)


## Turns the wheels for `d` units rolled forward (negative backs up), with a little
## jolt in the bed over the ground.
func roll(d: float) -> void:
	_spin = wrapf(_spin - d / WHEEL_R, -TAU, TAU)
	for wh in _wheels:
		wh.rotation.z = _spin
	if absf(d) > 0.0005:
		_bob = sin(_spin * 3.1) * 0.006 + sin(_spin * 7.3) * 0.003
	else:
		_bob = move_toward(_bob, 0.0, 0.002)


# ------------------------------------------------------------ the model

func _build_bed() -> void:
	# steel frame under the floor: two rails, three cross members, brackets down to the axle
	for z in [-0.165, 0.165]:
		_box(body, Vector3(0.50, 0.024, 0.022), Vector3(-0.01, 0.018, z), Vector3.ZERO, STEEL)
		_box(body, Vector3(0.05, 0.05, 0.008), Vector3(0.0, -0.005, z * 1.18), Vector3.ZERO, STEEL)   # axle bracket
	for x in [-0.22, -0.01, 0.2]:
		_box(body, Vector3(0.022, 0.02, 0.36), Vector3(x, 0.02, 0), Vector3.ZERO, STEEL)
	# floor: four planks with gaps between, each a slightly different weathered tone
	for i in 4:
		var z := -0.143 + i * 0.0953
		var c := WOOD.darkened(0.06 * ((i * 5) % 3)).lightened(0.03 * (i % 2))
		_box(body, Vector3(0.46, 0.018, 0.09), Vector3(-0.01, 0.042, z), Vector3.ZERO, c, 0.95)
	# sides: two boards each, painted, the paint worn at the top edge
	for z in [-0.195, 0.195]:
		for row in 2:
			var y := 0.083 + row * 0.058
			_box(body, Vector3(0.47, 0.05, 0.016), Vector3(-0.01, y, z), Vector3.ZERO, PAINT.darkened(0.08 * row), 0.9)
		_box(body, Vector3(0.47, 0.008, 0.02), Vector3(-0.01, 0.168, z), Vector3.ZERO, WOOD.darkened(0.12))
	# front and back boards (the front one a touch taller, as on the real carts)
	for row in 2:
		var y := 0.083 + row * 0.058
		_box(body, Vector3(0.016, 0.05, 0.374), Vector3(0.222, y, 0), Vector3.ZERO, PAINT.darkened(0.04 + 0.08 * row), 0.9)
		_box(body, Vector3(0.016, 0.05, 0.374), Vector3(-0.242, y, 0), Vector3.ZERO, PAINT.darkened(0.08 * row), 0.9)
	# steel corner posts and a strap along the top of each side
	for x in [-0.242, 0.222]:
		for z in [-0.195, 0.195]:
			_box(body, Vector3(0.024, 0.14, 0.024), Vector3(x, 0.1, z), Vector3.ZERO, STEEL, 0.6)
	for z in [-0.195, 0.195]:
		_box(body, Vector3(0.47, 0.012, 0.024), Vector3(-0.01, 0.112, z), Vector3.ZERO, STEEL, 0.6)


func _build_handle() -> void:
	# two tubes up and back from the rear corners, a cross bar with a foam grip, a brace
	var top := GRIP + Vector3(0, 0, 0)
	for z in [-0.16, 0.16]:
		var a := Vector3(-0.235, 0.1, z)
		var b := Vector3(top.x, top.y, z)
		_tube(body, a, b, 0.011, STEEL)
		_tube(body, Vector3(-0.235, 0.02, z), (a + b) * 0.5, 0.008, STEEL)   # brace down to the frame
	_cyl(body, 0.011, 0.34, top, Vector3(PI / 2, 0, 0), STEEL, 8)
	_cyl(body, 0.016, 0.26, top, Vector3(PI / 2, 0, 0), FOAM, 10)
	for z in [-0.13, 0.13]:   # (the foam's end caps)
		_cyl(body, 0.018, 0.008, top + Vector3(0, 0, z), Vector3(PI / 2, 0, 0), FOAM.darkened(0.3), 10)


func _build_legs() -> void:
	# two steel legs under the back of the bed, rubber feet on the ground when parked
	for z in [-0.15, 0.15]:
		_box(body, Vector3(0.02, 0.13, 0.02), Vector3(-0.2, -0.04, z), Vector3(0, 0, 0.08), STEEL, 0.6)
		_box(body, Vector3(0.045, 0.012, 0.03), Vector3(-0.205, -0.1, z), Vector3.ZERO, RUBBER)


## A pneumatic tire on a steel rim: tread blocks round it and holes in the rim so you
## can see it turn. Returns the spinning node.
func _build_wheel(side: float) -> Node3D:
	var hub := Node3D.new()
	hub.position = Vector3(0, WHEEL_R, side * WHEEL_Z)
	add_child(hub)
	var spin := Node3D.new()
	hub.add_child(spin)
	var t := TorusMesh.new()
	t.inner_radius = 0.062
	t.outer_radius = WHEEL_R - 0.004
	t.rings = 20
	t.ring_segments = 10
	var tire := _mesh(spin, t, Vector3.ZERO, Vector3(PI / 2, 0, 0), RUBBER, 0.95)
	tire.scale = Vector3(1.0, 1.6, 1.0)   # (a fat garden-cart tire: wider than a plain torus)
	# tread: a ring of chevron blocks round the outside
	for i in 14:
		var a := TAU * i / 14.0
		var at := Vector3(cos(a), sin(a), 0) * (WHEEL_R - 0.002)
		for s in [-1.0, 1.0]:
			_box(spin, Vector3(0.012, 0.016, 0.018), at + Vector3(0, 0, s * 0.011), Vector3(0, s * 0.35, a), RUBBER.lightened(0.04), 0.95)
	# rim, hub cap, and four holes in the rim face
	_cyl(spin, 0.064, 0.05, Vector3.ZERO, Vector3(PI / 2, 0, 0), RIM, 16)
	_cyl(spin, 0.022, 0.06, Vector3.ZERO, Vector3(PI / 2, 0, 0), STEEL, 10)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		_cyl(spin, 0.011, 0.052, Vector3(cos(a), sin(a), 0) * 0.042, Vector3(PI / 2, 0, 0), RIM.darkened(0.6), 8)
	# the valve stem
	_box(spin, Vector3(0.006, 0.014, 0.006), Vector3(0, 0.058, side * 0.02), Vector3.ZERO, STEEL)
	return spin


# ------------------------------------------------------------ mesh helpers

static func _mat(c: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


static func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, rot: Vector3, c: Color, rough := 0.85) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.rotation = rot
	mi.material_override = _mat(c, rough)
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, at: Vector3, rot: Vector3, c: Color, rough := 0.85) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent, b, at, rot, c, rough)


static func _cyl(parent: Node3D, r: float, h: float, at: Vector3, rot: Vector3, c: Color, segs := 8) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	return _mesh(parent, cm, at, rot, c, 0.6)


## A round tube from `a` to `b`.
static func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, c: Color) -> void:
	var mi := _cyl(parent, r, a.distance_to(b), (a + b) * 0.5, Vector3.ZERO, c, 6)
	var dir := (b - a).normalized()
	var axis := Vector3.UP.cross(dir)
	if axis.length() > 0.0001:
		mi.basis = Basis(axis.normalized(), Vector3.UP.angle_to(dir))
