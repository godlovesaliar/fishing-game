extends RefCounted
## The used bass boat, made in code: a sixteen-foot glitter-era fiberglass hull with carpeted
## casting decks bow and stern, a side console, a trolling motor on the bow and a big black
## outboard. Same frame as the jon boat's model: real metres, bow down +X, the waterline at
## y 0, starboard +Z. Used through a preload: const BassBoat := preload(...)

const TownKit := preload("res://scripts/iso/town_kit.gd")
const L := 5.0
const B := 2.2
const DECK := 0.8          # the sheer over the keel amidships
const WATER := 0.3         # the waterline over the keel
const FLOOR := 0.16        # the cockpit floor over the water
## Where the angler sits to drive and stands to fish (his feet, in boat metres).
const SEAT := Vector3(-0.42, FLOOR, 0.46)
const STAND := Vector3(1.05, 0.49, 0.0)
## The trailer it rides on: a longer, wider one than the jon boat's, shortened a touch so its
## tongue reaches the same ball. The hull's middle and waterline on it (from the axle).
const TRAILER_L := 4.6
const TRAILER_B := 2.2
const TRAILER_AXLE := -0.368
const TRAILER_FIT := 0.9
const ON_TRAILER := Vector3(0.0, 1.05, -0.2)

const RED := Color(0.5, 0.08, 0.12)
const SILVER := Color(0.78, 0.78, 0.76)
const CREAM := Color(0.88, 0.86, 0.79)
const CARPET := Color(0.36, 0.37, 0.41)
const VINYL := Color(0.83, 0.81, 0.75)

static var _mesh: ArrayMesh
static var _trailer: ArrayMesh


static func model() -> Node3D:
	if _mesh == null:
		_mesh = _build()
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = TownKit.material()
	mi.position.y = -WATER
	mi.rotation.y = PI / 2.0   # (TownKit points down +Z)
	root.add_child(mi)
	return root


## Its trailer, in TownKit's frame (nose +Z) with the axle at the origin, `boat` aboard or not.
static func on_trailer(boat: bool) -> Node3D:
	if _trailer == null:
		var m := TownKit.MB.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		TownKit.trailer(m, rng, TRAILER_L, TRAILER_B)
		_trailer = m.commit()
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _trailer
	mi.material_override = TownKit.material()
	mi.scale.z = TRAILER_FIT
	mi.position.z = -TRAILER_AXLE * TRAILER_FIT
	root.add_child(mi)
	if boat:
		var b := model()
		b.position = ON_TRAILER
		b.rotation.y = -PI / 2.0
		root.add_child(b)
	return root


static func _build() -> ArrayMesh:
	var m := TownKit.MB.new()
	var h := TownKit.hull_spec(L, B, DECK, 0.24, 0.12, 0.75, WATER)
	var floor_y := WATER + FLOOR
	var deck_y := DECK - 0.07
	TownKit.hull(m, h, RED, SILVER, CREAM, CARPET, DECK - floor_y, 0.09, 0.6)
	# the raised decks' faces: a bulkhead under the front one, a box for the back one
	var front: Dictionary = TownKit.hull_at(h, 0.6)
	m.box(Vector3(0, (floor_y + deck_y) * 0.5, float(front.z) + 0.05), Vector3(float(front.hb) * 1.84, deck_y - floor_y, 0.05), CARPET.darkened(0.15))
	m.box(Vector3(0, (floor_y + deck_y) * 0.5, -L * 0.5 + 0.62), Vector3(B * 0.83, deck_y - floor_y, 1.16), CARPET)
	for z: float in [-2.1, -1.6, 1.0, 1.45]:   # hatch lids: livewell and rod lockers
		m.box(Vector3(0.32 if z < 0.0 else 0.0, deck_y + (0.012 if z < 0.0 else 0.03), z), Vector3(0.62, 0.02, 0.36), CARPET.lightened(0.1))
	# the bench: two bucket seats
	for x: float in [-SEAT.z, 0.0, SEAT.z]:
		var c := VINYL if x != 0.0 else RED
		m.box(Vector3(x, floor_y + 0.16, SEAT.x - 0.2), Vector3(0.44, 0.32, 0.46), c.darkened(0.12))
		m.box(Vector3(x, floor_y + 0.35, SEAT.x - 0.2), Vector3(0.42, 0.08, 0.46), c)
		m.box(Vector3(x, floor_y + 0.6, SEAT.x - 0.46), Vector3(0.42, 0.46, 0.1), c, Basis(Vector3(1, 0, 0), -0.14))
	# the console, starboard, with a low smoked windscreen, wheel and gauges
	var cz := SEAT.x + 0.92
	m.frustum(Vector3(-0.5, floor_y, cz), Vector2(0.62, 0.5), Vector2(0.54, 0.3), 0.6, RED, Vector3(0, 0, 0.06))
	m.box(Vector3(-0.5, floor_y + 0.57, cz - 0.12), Vector3(0.5, 0.14, 0.05), TownKit.TRIM, Basis(Vector3(1, 0, 0), 0.4))
	m.frustum(Vector3(-0.5, floor_y + 0.6, cz + 0.08), Vector2(0.54, 0.24), Vector2(0.42, 0.06), 0.2, TownKit.GLASS, Vector3(0, 0, 0.02))
	m.cyl(Vector3(-0.5, floor_y + 0.52, cz - 0.16), Vector3(-0.5, floor_y + 0.56, cz - 0.3), 0.025, TownKit.TRIM, 6, true)
	m.cyl(Vector3(-0.5, floor_y + 0.555, cz - 0.29), Vector3(-0.5, floor_y + 0.565, cz - 0.32), 0.17, TownKit.TRIM, 12, true)
	m.box(Vector3(-0.2, deck_y + 0.09, cz + 0.62), Vector3(0.16, 0.13, 0.05), TownKit.TRIM)   # the flasher on the deck
	# a pedestal seat on the back deck, folded down
	m.cyl(Vector3(-0.35, deck_y, -1.75), Vector3(-0.35, deck_y + 0.26, -1.75), 0.035, TownKit.STEEL, 6, false)
	m.box(Vector3(-0.35, deck_y + 0.3, -1.75), Vector3(0.36, 0.08, 0.36), VINYL)
	m.box(Vector3(-0.35, deck_y + 0.38, -1.75), Vector3(0.34, 0.07, 0.34), VINYL.darkened(0.08))
	# the trolling motor, stowed along the bow's port side, and cleats
	var tip: Dictionary = TownKit.hull_at(h, 0.92)
	m.box(Vector3(0.12, float(tip.hs) + 0.04, float(tip.z)), Vector3(0.16, 0.05, 0.44), TownKit.TRIM)
	m.cyl(Vector3(0.14, float(tip.hs) + 0.12, float(tip.z) + 0.3), Vector3(0.52, deck_y + 0.16, float(tip.z) - 0.85), 0.022, TownKit.STEEL, 6, true)
	m.box(Vector3(0.12, float(tip.hs) + 0.16, float(tip.z) + 0.34), Vector3(0.13, 0.13, 0.24), TownKit.TRIM)
	m.cyl(Vector3(0.48, deck_y + 0.13, float(tip.z) - 0.6), Vector3(0.56, deck_y + 0.13, float(tip.z) - 0.98), 0.06, TownKit.TRIM, 8, true)
	for sd: float in [1.0, -1.0]:
		for t: float in [0.08, 0.7]:
			m.box(TownKit.sheer(h, t, sd, 0.05) + Vector3(0, 0.03, 0), Vector3(0.04, 0.03, 0.16), TownKit.STEEL)
	var stern: Dictionary = TownKit.hull_at(h, 0.0)
	TownKit.outboard(m, Vector3(0, float(stern.hs) - 0.05, float(stern.z)), 1.1, Color(0.1, 0.1, 0.11))
	return m.commit()
