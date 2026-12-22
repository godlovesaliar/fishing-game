class_name Landmarks
extends Node3D
## The traces of the neighborhood and the deal, from the map's "# spot" lines: house
## foundations (cellar holes, steps to nowhere, a chimney stub) with mailbox posts and
## faded eviction notices; the SynergyCo field office trailer; survey stakes and the
## research sign in the cedar swamp; the hoax hideout; the twin islands' landing and heron
## rookery; the old boardwalk out into the NE bog bay; and a small plane now and then.
## They're part of the place, so they're there in Free Fish too (story mode adds the
## things to pick up: StoryProps).

const CONCRETE := Color(0.58, 0.57, 0.53)
const OLD_WOOD := Color(0.42, 0.36, 0.28)
const PAPER := Color(0.86, 0.84, 0.74)
const RUST := Color(0.48, 0.28, 0.16)
const SYNERGY_BLUE := Color(0.22, 0.36, 0.55)

var w: IsoWorld
var _rng := RandomNumberGenerator.new()
var _plane: Node3D
var _plane_t := -1.0        # seconds into a flyover (-1: none)
var _plane_wait := 40.0     # seconds until the next one
var _plane_dir := Vector2.RIGHT
const PLANE_SECS := 26.0     # the length of plane_flyover.ogg (tools/audio/build_plane_sound.py)
const PLANE_HEIGHT := 22.0   # high enough that the camera never sees it, low enough for a crisp shadow
const PLANE_SCALE := 6.0     # ~8 tiles wingtip to wingtip
const PLANE_SPEED := 6.0     # tiles a second along the ground: across the screen in a few seconds
const PLANE_VOLUME := 0.55
signal plane_passed


func build(world: IsoWorld) -> void:
	w = world
	_rng.seed = 1313
	for sp in w.map.spots:
		var p: Vector2 = sp.pos
		var a: PackedFloat32Array = sp.args
		match String(sp.kind):
			"foundation": _foundation(p, a[0] if a.size() > 0 else 0.0, a.size() > 1 and a[1] > 0.5)
			"mailbox": _mailbox(p, a[0] if a.size() > 0 else 0.0)
			"eviction": _eviction(p, a[0] if a.size() > 0 else 0.0)
			"trailer": _trailer(p, a[0] if a.size() > 0 else 0.0)
			"survey": _survey(p)
			"hideout": _hideout(p, a[0] if a.size() > 0 else 0.0)
			"rookery": _rookery(p)
			"landing": _landing(p, a[0] if a.size() > 0 else 0.0)
			"boardwalk": _boardwalk(p, Vector2(a[0], a[1]) if a.size() > 1 else p + Vector2(-4, -4))
			"wetland": _wetland(p, a[0] if a.size() > 0 else 2.0, a[1] if a.size() > 1 else 1.5)
			"bus_stop": _bus_stop(p, a[0] if a.size() > 0 else 0.0)
			"jonboat": _wrecked_jon(p, a[0] if a.size() > 0 else 0.0)
			"fish_ladder": _fish_ladder(p)
			"mw_sign": _mw_sign(p, a[0] if a.size() > 0 else 0.0)
			"kiosk": _kiosk(p, a[0] if a.size() > 0 else 0.0)
			"launch": _launch_sign(p, a[0] if a.size() > 0 else 0.0)
			"boatyard": _boatyard(p, Vector2(a[0], a[1]) if a.size() > 1 else Vector2(8, 5))
			"yard_office": _yard_office(p, a[0] if a.size() > 0 else 0.0)
			"ramp": _ramp(p, a[0] if a.size() > 0 else 0.0, a[1] if a.size() > 1 else 5.0, a[2] if a.size() > 2 else 2.5)
			"lake_rock": _lake_rock(p, a[0], a[1])
			"lot_gate": _lot_gate(p)
			"clam_bed": _clam_bed(p)
			"lot": _lot_lines(p, Vector2(a[0], a[1]) if a.size() > 1 else Vector2(6, 5))
	_plane = _plane_model()
	_plane.visible = false
	add_child(_plane)
	if not GameState.at_home():
		_setup_traffic()
	_plane_wait = _rng.randf_range(30.0, 90.0)


## Where IsoTrees leaves the woods open for a landmark: [center, radius] (tiles).
const CLEAR := {"foundation": 2.9, "trailer": 3.8, "hideout": 1.9, "survey": 2.2,
		"mailbox": 0.7, "eviction": 0.6, "landing": 1.4, "rookery": 0.9,
		"bus_stop": 1.3, "jonboat": 2.6, "truck_wreck": 1.9, "kiosk": 1.6, "mw_sign": 0.8, "launch": 0.8, "ramp": 2.0, "yard_office": 2.6, "angler_local": 1.5, "angler_shore": 1.5}

static func clearings(map) -> Array:
	var out: Array = []
	for sp in map.spots:
		var k := String(sp.kind)
		if CLEAR.has(k):
			out.append([sp.pos, CLEAR[k]])
		elif k == "wetland":
			out.append([sp.pos, maxf(sp.args[0], sp.args[1]) + 0.8])
		elif k == "boatyard" and sp.args.size() > 1:
			for y in int(sp.args[1]):
				for x in int(sp.args[0]):
					out.append([sp.pos + Vector2(x - sp.args[0] * 0.5, y - sp.args[1] * 0.5), 0.9])
		elif k == "boardwalk" and sp.args.size() > 1:
			var to := Vector2(sp.args[0], sp.args[1])
			var n := int(ceil(sp.pos.distance_to(to) / 0.8)) + 1
			for i in n:
				out.append([sp.pos.lerp(to, float(i) / float(n - 1)), 1.1])
			out.append([sp.pos + (sp.pos - to).normalized() * 1.2, 1.4])   # (where it starts in the woods)
	for pr in map.props:
		if pr.kind == "house":
			out.append([pr.pos, 2.9])   # (the kit's houses are bigger than their X tiles)
	return out


# ------------------------------------------------------------ helpers

func _mat(c: Color, rough := 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, rot := Vector3.ZERO, segs := 6) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## A node standing on the ground at a map point, turned by `yaw`.
func _root(p: Vector2, yaw: float, occlude := false) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(p.x, w.ground_h(p.x, p.y), p.y)
	n.rotation.y = yaw
	add_child(n)
	if occlude and Angler.CRISP:
		w._occlude(n)
	return n


# ------------------------------------------------------------ the neighborhood

## A cellar hole: low concrete walls round a sunken floor, steps up to a door that isn't
## there, a chimney stub, weeds. The shop owners' old homes (Booker 2026-12-21), in map order:
## Kyle's (top of the yellow path, `swings`), Glenn's, Bruce's (by the crayfish pond), and the
## Johnsons' (Harry and Ralph) up on the road east of the church.
func _foundation(p: Vector2, yaw: float, swings: bool) -> void:
	var n := _root(p, yaw)
	var size := Vector2(2.6, 1.9) if swings else Vector2(2.2, 1.7)
	var wall := 0.12
	var h := 0.22
	var con := CONCRETE.darkened(_rng.randf() * 0.12)
	# the four walls (one broken through)
	_box(n, Vector3(size.x, h, wall), Vector3(0, h / 2, -size.y / 2), con)
	_box(n, Vector3(size.x * 0.55, h, wall), Vector3(-size.x * 0.225, h / 2, size.y / 2), con)
	_box(n, Vector3(size.x * 0.25, h * 0.6, wall), Vector3(size.x * 0.375, h * 0.3, size.y / 2), con.darkened(0.1))
	for s in [-1.0, 1.0]:
		_box(n, Vector3(wall, h, size.y), Vector3(s * size.x / 2, h / 2, 0), con)
	# the cellar floor, dark and leafy
	_box(n, Vector3(size.x - wall, 0.02, size.y - wall), Vector3(0, -0.08, 0), Color(0.22, 0.2, 0.14))
	# steps to nowhere at the front
	for k in 3:
		_box(n, Vector3(0.42, 0.06, 0.12), Vector3(size.x * 0.2, 0.03 + k * 0.06, size.y / 2 + 0.36 - k * 0.11), con.lightened(0.05))
	# the chimney stub, brick
	_box(n, Vector3(0.24, 0.5, 0.24), Vector3(-size.x / 2 + 0.25, 0.25, -size.y / 2 + 0.25), Color(0.5, 0.26, 0.2))
	# weeds growing up out of it
	for k in 10:
		var at := Vector3(_rng.randf_range(-size.x / 2, size.x / 2), 0.0, _rng.randf_range(-size.y / 2, size.y / 2))
		_box(n, Vector3(0.04, 0.18 + _rng.randf() * 0.18, 0.04), at + Vector3(0, 0.05, 0), Color(0.34, 0.42, 0.2), Vector3(0, 0, _rng.randf_range(-0.3, 0.3)))
	if swings:
		# a rusted swing-set frame still standing in what was the yard
		var y := Node3D.new()
		y.position = Vector3(size.x / 2 + 0.7, 0, -0.2)
		n.add_child(y)
		for s in [-1.0, 1.0]:
			for f in [-1.0, 1.0]:
				_cyl(y, 0.015, 0.6, Vector3(s * 0.35, 0.28, f * 0.12), RUST, Vector3(f * 0.35, 0, 0))
		_cyl(y, 0.015, 0.74, Vector3(0, 0.56, 0), RUST, Vector3(0, 0, PI / 2))
		_cyl(y, 0.004, 0.34, Vector3(-0.12, 0.38, 0), Color(0.3, 0.28, 0.25))


func _mailbox(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw)
	_box(n, Vector3(0.05, 0.42, 0.05), Vector3(0, 0.21, 0), OLD_WOOD, Vector3(0, 0, 0.08))
	var box := _box(n, Vector3(0.1, 0.09, 0.18), Vector3(0.02, 0.44, 0), Color(0.3, 0.3, 0.32), Vector3(0, 0, 0.1))
	box.material_override = _mat(Color(0.34, 0.33, 0.33), 0.5)
	_box(n, Vector3(0.02, 0.06, 0.02), Vector3(0.08, 0.48, 0.05), Color(0.6, 0.2, 0.15))   # the flag, down


## A faded notice stapled to a pole by the road.
func _eviction(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw)
	_cyl(n, 0.05, 1.6, Vector3(0, 0.8, 0), Color(0.34, 0.27, 0.2))
	var sheet := _box(n, Vector3(0.18, 0.24, 0.01), Vector3(0, 0.6, 0.055), PAPER.lerp(Color(0.8, 0.78, 0.6), 0.5))
	sheet.rotation.z = 0.05
	var head := Label3D.new()
	head.text = "NOTICE"
	head.font_size = 24
	head.pixel_size = 0.0022
	head.modulate = Color(0.35, 0.2, 0.18, 0.8)
	head.outline_size = 0
	head.position = Vector3(0, 0.69, 0.062)
	n.add_child(head)


# ------------------------------------------------------------ the deal

## The survey trailer SynergyCo left to rot: on blocks, skirting gone, a door hanging.
func _trailer(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw, true)
	var body := _box(n, Vector3(2.8, 0.62, 0.95), Vector3(0, 0.5, 0), Color(0.82, 0.8, 0.74))
	body.material_override = _mat(Color(0.8, 0.78, 0.72), 0.8)
	_box(n, Vector3(2.85, 0.05, 1.0), Vector3(0, 0.83, 0), Color(0.6, 0.6, 0.58))   # roof
	_box(n, Vector3(2.82, 0.07, 0.96), Vector3(0, 0.38, 0.0), SYNERGY_BLUE)          # the stripe
	for x in [-1.1, -0.2, 0.9]:
		_box(n, Vector3(0.36, 0.2, 0.02), Vector3(x, 0.6, 0.48), Color(0.25, 0.3, 0.33))
	_box(n, Vector3(0.3, 0.48, 0.03), Vector3(0.45, 0.43, 0.5), Color(0.7, 0.68, 0.62), Vector3(0, -0.5, 0))   # door, ajar
	for x in [-1.1, 0.0, 1.1]:
		for z in [-0.3, 0.3]:
			_box(n, Vector3(0.18, 0.18, 0.18), Vector3(x, 0.09, z), CONCRETE)    # cinder blocks
	# rust streaks under the windows
	for x in [-1.1, 0.9]:
		_box(n, Vector3(0.05, 0.25, 0.005), Vector3(x + 0.1, 0.38, 0.481), RUST.lightened(0.1))
	var logo := Label3D.new()
	logo.text = "SYNERGYCO"
	logo.font = UiTheme.stamp_font()
	logo.font_size = 40
	logo.pixel_size = 0.0035
	logo.modulate = Color(0.22, 0.36, 0.55, 0.85)
	logo.outline_size = 0
	logo.position = Vector3(-0.6, 0.74, 0.485)
	n.add_child(logo)
	# wooden steps up to the door
	_box(n, Vector3(0.36, 0.12, 0.3), Vector3(0.45, 0.06, 0.66), OLD_WOOD)
	_box(n, Vector3(0.36, 0.12, 0.18), Vector3(0.45, 0.18, 0.6), OLD_WOOD)


## Orange-flagged survey stakes in a rough grid, and the research sign: where the rare
## turtle was "found".
func _survey(p: Vector2) -> void:
	var n := _root(p, 0.0)
	for k in 7:
		var at := Vector3(-1.4 + (k % 4) * 0.9 + _rng.randf_range(-0.2, 0.2), 0, -0.8 + (k / 4) * 1.5 + _rng.randf_range(-0.2, 0.2))
		var st := _box(n, Vector3(0.03, 0.3, 0.03), at + Vector3(0, 0.15, 0), Color(0.75, 0.62, 0.42), Vector3(0, 0, _rng.randf_range(-0.2, 0.2)))
		st.add_child(MeshInstance3D.new())
		_box(n, Vector3(0.07, 0.04, 0.005), at + Vector3(0.035, 0.27, 0), Color(1.0, 0.45, 0.1))   # the flagging tape
	# the sign, on two posts
	var s := Node3D.new()
	s.position = Vector3(-1.6, 0, -0.8)
	s.rotation.y = 0.4
	n.add_child(s)
	for x in [-0.25, 0.25]:
		_box(s, Vector3(0.04, 0.5, 0.04), Vector3(x, 0.25, 0), OLD_WOOD)
	_box(s, Vector3(0.62, 0.32, 0.03), Vector3(0, 0.46, 0.03), Color(0.85, 0.83, 0.76))
	_box(s, Vector3(0.62, 0.06, 0.032), Vector3(0, 0.59, 0.031), Color(0.22, 0.42, 0.28))
	var t := Label3D.new()
	t.text = "RESEARCH AREA"
	t.font_size = 26
	t.pixel_size = 0.0022
	t.modulate = Color(0.15, 0.18, 0.15)
	t.outline_size = 0
	t.position = Vector3(0, 0.5, 0.05)
	s.add_child(t)


## Where the hoax was staged: a tarp lean-to, a cooler, plastic tubs, a camp chair.
func _hideout(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw, true)
	var tarp := _box(n, Vector3(1.1, 0.02, 0.8), Vector3(0, 0.42, 0), Color(0.3, 0.4, 0.28), Vector3(0.55, 0, 0))
	tarp.material_override = _mat(Color(0.3, 0.38, 0.26), 0.6)
	for x in [-0.5, 0.5]:
		_cyl(n, 0.02, 0.62, Vector3(x, 0.31, -0.3), OLD_WOOD)
	_box(n, Vector3(0.32, 0.2, 0.2), Vector3(-0.25, 0.1, 0.0), Color(0.82, 0.82, 0.8))   # cooler
	_box(n, Vector3(0.32, 0.03, 0.2), Vector3(-0.25, 0.215, 0.0), Color(0.2, 0.45, 0.7))
	for k in 2:
		_box(n, Vector3(0.26, 0.14, 0.18), Vector3(0.2 + k * 0.05, 0.07 + k * 0.14, -0.05), Color(0.75, 0.75, 0.72, 1))   # tubs
	_box(n, Vector3(0.2, 0.02, 0.2), Vector3(0.45, 0.2, 0.35), Color(0.15, 0.3, 0.5))   # the camp chair
	for s in [-1.0, 1.0]:
		_cyl(n, 0.008, 0.26, Vector3(0.45 + s * 0.08, 0.1, 0.35), Color(0.6, 0.6, 0.6), Vector3(0, 0, s * 0.4))


# ------------------------------------------------------------ the water

## Dead snags on the east twin island with stick nests up top, herons standing in them.
func _rookery(p: Vector2) -> void:
	var n := _root(p, 0.0)
	for k in 3:
		var at := Vector3(-0.6 + k * 0.7, 0, -0.3 + (k % 2) * 0.6)
		var hgt := 1.3 + k * 0.25
		_cyl(n, 0.05, hgt, at + Vector3(0, hgt / 2, 0), Color(0.55, 0.52, 0.48), Vector3.ZERO, 5)
		for b in 3:
			_cyl(n, 0.02, 0.4, at + Vector3(0, hgt * (0.5 + b * 0.15), 0), Color(0.5, 0.48, 0.44), Vector3(0.9, b * 2.1, 0.0), 4)
		var nest := _cyl(n, 0.16, 0.07, at + Vector3(0, hgt + 0.02, 0), Color(0.38, 0.3, 0.2), Vector3.ZERO, 8)
		nest.scale = Vector3(1, 1, 0.85)
		if k != 1:
			var h := _heron()
			h.position = at + Vector3(0, hgt + 0.05, 0)
			h.rotation.y = _rng.randf() * TAU
			n.add_child(h)


func _heron() -> Node3D:
	var h := Node3D.new()
	var grey := Color(0.48, 0.52, 0.58)
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	body.mesh = sm
	body.scale = Vector3(0.75, 0.75, 1.4)
	body.material_override = _mat(grey)
	body.position = Vector3(0, 0.2, 0.02)
	h.add_child(body)
	_cyl(h, 0.014, 0.2, Vector3(0, 0.33, -0.07), Color(0.62, 0.64, 0.68), Vector3(-0.35, 0, 0))
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.026
	hm.height = 0.052
	head.mesh = hm
	head.material_override = _mat(Color(0.85, 0.86, 0.85))
	head.position = Vector3(0, 0.44, -0.11)
	h.add_child(head)
	_cyl(h, 0.007, 0.11, Vector3(0, 0.435, -0.18), Color(0.8, 0.65, 0.25), Vector3(PI / 2 - 0.1, 0, 0))
	return h


## A little plank landing on the west twin island, a canoe's length long.
func _landing(p: Vector2, yaw: float) -> void:
	var n := Node3D.new()
	n.position = Vector3(p.x, 0.06, p.y)
	n.rotation.y = yaw
	add_child(n)
	for k in 5:
		_box(n, Vector3(0.7, 0.03, 0.13), Vector3(0, 0, -0.32 + k * 0.16), OLD_WOOD.lightened(_rng.randf() * 0.1))
	for x in [-0.32, 0.32]:
		for z in [-0.35, 0.35]:
			_cyl(n, 0.03, 0.4, Vector3(x, -0.12, z), OLD_WOOD.darkened(0.2))


## Broken planks on posts, out across the marsh into the bog bay mats.
func _boardwalk(from: Vector2, to: Vector2) -> void:
	var d := to - from
	var len := d.length()
	var yaw := -d.angle() + PI / 2
	var n := Node3D.new()
	n.position = Vector3(from.x, 0.0, from.y)
	n.rotation.y = -d.angle()
	add_child(n)
	var count := int(len / 0.16)
	for k in count:
		if _rng.randf() < 0.12:
			continue   # (a plank gone)
		var x := k * 0.16
		var at := from + d.normalized() * x
		var y := maxf(w.ground_h(at.x, at.y), 0.0) + 0.1
		var tilt := _rng.randf_range(-0.12, 0.12) if _rng.randf() < 0.25 else 0.0
		_box(n, Vector3(0.13, 0.025, 0.5), Vector3(x, y, 0), OLD_WOOD.lightened(_rng.randf() * 0.12), Vector3(tilt, 0, 0))
		if k % 6 == 0:
			for s in [-0.22, 0.22]:
				_cyl(n, 0.025, 0.35, Vector3(x, y - 0.15, s), OLD_WOOD.darkened(0.25))
	n.set_meta("yaw", yaw)


## The little wetland pond: cattails and tussocks round its edge.
func _wetland(c: Vector2, rx: float, ry: float) -> void:
	var n := Node3D.new()
	n.position = Vector3(c.x, 0, c.y)
	add_child(n)
	for k in 26:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(0.85, 1.15)
		var at := Vector2(cos(a) * rx * r, sin(a) * ry * r)
		var y := maxf(w.ground_h(c.x + at.x, c.y + at.y), 0.0)
		var hgt := _rng.randf_range(0.25, 0.45)
		_cyl(n, 0.008, hgt, Vector3(at.x, y + hgt / 2, at.y), Color(0.4, 0.48, 0.22), Vector3(_rng.randf_range(-0.15, 0.15), 0, _rng.randf_range(-0.15, 0.15)), 4)
		if k % 2 == 0:
			_cyl(n, 0.018, 0.08, Vector3(at.x, y + hgt, at.y), Color(0.4, 0.26, 0.15), Vector3.ZERO, 5)   # the cattail head


# ------------------------------------------------------------ the plane

## Overhead, a small plane is only ever a shadow and a sound: a model in the iso view read
## as a drone or an RC toy, so this one casts its shadow and is never drawn itself. It
## flies high (PLANE_HEIGHT) and is placed so its shadow, wherever the sun is, sweeps across
## the ground right over the angler, over trees and roofs too.
func _plane_model() -> Node3D:
	var pl := Node3D.new()
	pl.scale = Vector3.ONE * PLANE_SCALE
	var c := Color(0.92, 0.92, 0.9)
	_cyl(pl, 0.09, 0.95, Vector3.ZERO, c, Vector3(0, 0, PI / 2), 8)                    # fuselage along +x
	_cyl(pl, 0.05, 0.3, Vector3(0.5, 0, 0), c, Vector3(0, 0, PI / 2), 6)              # nose
	_box(pl, Vector3(0.2, 0.02, 1.3), Vector3(0.12, 0.08, 0), c)                      # wing (high-wing)
	_box(pl, Vector3(0.13, 0.015, 0.46), Vector3(-0.44, 0.02, 0), c)                  # tailplane
	_box(pl, Vector3(0.14, 0.18, 0.015), Vector3(-0.44, 0.1, 0), c)                   # fin
	_box(pl, Vector3(0.02, 0.3, 0.025), Vector3(0.66, 0, 0), c)                       # prop
	for m in pl.get_children():
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return pl


## Now and then in daylight a small plane crosses the sky (the airport deal never quite
## went away): you hear it come and go, and its shadow flicks across the ground at the
## loudest part.
func _process(dt: float) -> void:
	if not w or not w.player_model:
		return
	if not _cars.is_empty():
		_drive_cars(dt)
	if not _gate_arms.is_empty():
		_swing_gates(dt)
	if _plane_t < 0.0:
		_plane_wait -= dt
		if _plane_wait > 0.0 or WorldClock.daylight() < 0.5 or not GameState.at_home():   # (Turner only, Booker)
			return
		_plane_t = 0.0
		_plane_dir = Vector2.from_angle(_rng.randf() * TAU)
		_plane.rotation = Vector3(0, -_plane_dir.angle(), 0)
		_plane.visible = true
		Sfx.play("plane_flyover", PLANE_VOLUME, 0.04)
		Story.think_once("plane")
		plane_passed.emit()
	else:
		_plane_t += dt
	# the shadow crosses the angler at k = 0.5 (the sound's peak); it moves at PLANE_SPEED
	var k := _plane_t / PLANE_SECS
	var along := (k - 0.5) * PLANE_SECS * PLANE_SPEED
	var ground := w.player_model.position + Vector3(_plane_dir.x, 0, _plane_dir.y) * along
	_plane.position = ground + _sun_back() * PLANE_HEIGHT
	if k >= 1.0:
		_plane.visible = false
		_plane_t = -1.0
		_plane_wait = _rng.randf_range(240.0, 600.0)   # a few game hours apart


## From a point on the ground back up toward the sun, per unit of height: where a thing
## PLANE_HEIGHT up has to be for its shadow to land on that point. A low sun would put the
## plane miles off (and its shadow at full stretch), so the slant is capped.
func _sun_back() -> Vector3:
	var to_sun := Vector3.UP
	if w.sun:
		to_sun = w.sun.global_transform.basis.z.normalized()   # a light shines along -Z
	if to_sun.y < 0.35:
		to_sun = Vector3(to_sun.x, 0.0, to_sun.z).normalized() * 0.94 + Vector3.UP * 0.35
	return to_sun / to_sun.y


# ------------------------------------------------------------ travel and map two

const SHELTER_GREEN := Color(0.2, 0.36, 0.3)
const ALUMINUM := Color(0.66, 0.68, 0.68)
const MW_GREEN := Color(0.16, 0.33, 0.22)

## The bus stop: a three-sided shelter (green frame, scuffed plexi), a bench, and the
## stop sign on its pole with the timetable box. Square by it opens the timetable.
func _bus_stop(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw, true)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.78, 0.86, 0.88, 0.28)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.2
	for x in [-0.6, 0.6]:
		for z in [-0.28, 0.28]:
			_box(n, Vector3(0.04, 1.0, 0.04), Vector3(x, 0.5, z), SHELTER_GREEN)
	_box(n, Vector3(1.32, 0.05, 0.66), Vector3(0, 1.02, 0), SHELTER_GREEN)          # roof
	var back := _box(n, Vector3(1.18, 0.8, 0.015), Vector3(0, 0.5, -0.28), Color.WHITE)
	back.material_override = glass
	for x in [-0.6, 0.6]:
		var side := _box(n, Vector3(0.015, 0.8, 0.5), Vector3(x, 0.5, 0), Color.WHITE)
		side.material_override = glass
	_box(n, Vector3(1.0, 0.04, 0.18), Vector3(0, 0.2, -0.16), OLD_WOOD)             # bench
	for x in [-0.4, 0.4]:
		_box(n, Vector3(0.04, 0.2, 0.12), Vector3(x, 0.1, -0.16), Color(0.3, 0.3, 0.3))
	# the sign on its pole, just past the shelter
	_cyl(n, 0.025, 1.25, Vector3(0.9, 0.62, 0.2), ALUMINUM)
	_box(n, Vector3(0.32, 0.22, 0.02), Vector3(0.9, 1.15, 0.22), Color(0.12, 0.32, 0.55))
	_box(n, Vector3(0.18, 0.26, 0.06), Vector3(0.9, 0.62, 0.25), Color(0.85, 0.85, 0.8))   # timetable box
	var t := Label3D.new()
	t.text = "BUS"
	t.font_size = 34
	t.pixel_size = 0.0035
	t.modulate = Color(0.95, 0.95, 0.9)
	t.outline_size = 0
	t.position = Vector3(0.9, 1.15, 0.235)
	n.add_child(t)
	# a trash barrel, because there always is one
	_cyl(n, 0.11, 0.34, Vector3(-0.85, 0.17, 0.1), Color(0.25, 0.3, 0.27), Vector3.ZERO, 8)


## The trashed jon boat in the Turner woods ("the U.S.S. Boat"): the real hull, dented,
## tipped on its side against a stump, half sunk in leaves, a hole punched through it.
func _wrecked_jon(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw)
	var path := IsoWorld.BOAT_MODEL
	if ResourceLoader.exists(path):
		var m := (load(path) as PackedScene).instantiate() as Node3D
		m.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
		m.rotation = Vector3(0.12, 0.0, 1.05)   # on its side, bow down in the leaves
		m.position = Vector3(0, 0.12, 0)
		n.add_child(m)
		_tint_all(m, Color(0.78, 0.74, 0.66))   # dull, dirty aluminum
	else:
		_box(n, Vector3(1.4, 0.3, 0.55), Vector3(0, 0.25, 0), ALUMINUM.darkened(0.3), Vector3(0, 0, 1.0))
	_cyl(n, 0.16, 0.18, Vector3(0.1, 0.09, 0.42), OLD_WOOD.darkened(0.15), Vector3.ZERO, 7)   # the stump
	# the hole, rust round it, and leaves drifted against the hull
	_box(n, Vector3(0.2, 0.14, 0.02), Vector3(-0.2, 0.36, -0.2), Color(0.08, 0.07, 0.06), Vector3(0, 0, 1.05))
	for k in 9:
		var at := Vector3(_rng.randf_range(-0.8, 0.8), 0.015, _rng.randf_range(-0.5, 0.5))
		_box(n, Vector3(0.16, 0.03, 0.12), at, Color(0.45, 0.32, 0.18).lerp(Color(0.6, 0.45, 0.2), _rng.randf()), Vector3(0, _rng.randf() * TAU, 0))
	var t := Label3D.new()   # what the nephews painted on the side
	t.text = "U.S.S. BOAT"
	t.font = UiTheme.stamp_font()
	t.font_size = 30
	t.pixel_size = 0.003
	t.modulate = Color(0.85, 0.85, 0.82, 0.8)
	t.outline_size = 0
	t.position = Vector3(0.15, 0.32, 0.12)
	t.rotation = Vector3(-0.5, 0, 0)
	n.add_child(t)


func _tint_all(root: Node, c: Color) -> void:
	for ch in root.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			for i in mi.get_surface_override_material_count():
				var src := mi.mesh.surface_get_material(i) if mi.mesh else null
				var m: StandardMaterial3D = (src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new())
				m.albedo_color = m.albedo_color * c
				m.roughness = 1.0
				mi.set_surface_override_material(i, m)
		_tint_all(ch, c)


## The herring ladder at the dam: a concrete flume stepping down beside the spillway,
## pools between baffles, a railing along the walkway.
func _fish_ladder(p: Vector2) -> void:
	var n := _root(p, 0.0)
	n.position.y = 0.0
	var steps := 6
	for k in steps:
		var z := -1.2 + k * 0.48
		var h := 0.34 - k * 0.06
		_box(n, Vector3(0.08, h + 0.12, 0.5), Vector3(-0.28, h * 0.5, z), CONCRETE)   # walls
		_box(n, Vector3(0.08, h + 0.12, 0.5), Vector3(0.28, h * 0.5, z), CONCRETE)
		_box(n, Vector3(0.5, 0.06, 0.04), Vector3(0, h + 0.02, z + 0.24), CONCRETE.darkened(0.1))   # baffle
		var water := _box(n, Vector3(0.48, 0.02, 0.46), Vector3(0, h - 0.02, z), Color(0.3, 0.4, 0.38))
		water.material_override = _mat(Color(0.32, 0.42, 0.4), 0.15)
	for k in 7:
		_cyl(n, 0.015, 0.3, Vector3(0.36, 0.5, -1.4 + k * 0.48), ALUMINUM)
	_box(n, Vector3(0.025, 0.025, 2.9), Vector3(0.36, 0.64, 0.0), ALUMINUM)


## MassWildlife's brown-and-green access sign at the ramp lot, on two posts.
func _mw_sign(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw)
	for x in [-0.32, 0.32]:
		_box(n, Vector3(0.06, 0.62, 0.06), Vector3(x, 0.31, 0), OLD_WOOD)
	_box(n, Vector3(0.84, 0.36, 0.04), Vector3(0, 0.6, 0.03), MW_GREEN)
	var t := Label3D.new()
	t.text = "PUBLIC ACCESS\n" + _lake_name()
	t.font_size = 22
	t.pixel_size = 0.0024
	t.modulate = Color(0.95, 0.93, 0.85)
	t.outline_size = 0
	t.position = Vector3(0, 0.6, 0.056)
	n.add_child(t)
	# the split-rail fence along the lot
	for k in 4:
		_cyl(n, 0.025, 0.3, Vector3(-1.6 + k * 0.5, 0.15, -0.5), OLD_WOOD.darkened(0.1))
	for y in [0.12, 0.25]:
		_box(n, Vector3(1.55, 0.03, 0.03), Vector3(-0.85, y, -0.5), OLD_WOOD)


## Whitlock's Landing: a little shingled kiosk with a map board, boulders round the lot.
func _kiosk(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw, true)
	for x in [-0.35, 0.35]:
		_box(n, Vector3(0.07, 0.75, 0.07), Vector3(x, 0.37, 0), OLD_WOOD.darkened(0.1))
	_box(n, Vector3(0.66, 0.42, 0.04), Vector3(0, 0.48, 0), OLD_WOOD)
	_box(n, Vector3(0.56, 0.32, 0.01), Vector3(0, 0.48, 0.025), PAPER)      # the map board
	_box(n, Vector3(0.84, 0.04, 0.42), Vector3(0, 0.84, 0.06), Color(0.36, 0.33, 0.3), Vector3(0.35, 0, 0))   # shingled roof
	_box(n, Vector3(0.84, 0.04, 0.42), Vector3(0, 0.84, -0.06), Color(0.36, 0.33, 0.3), Vector3(-0.35, 0, 0))
	for k in 6:
		var a := k * TAU / 6.0 + _rng.randf() * 0.4
		var r := 1.2 + _rng.randf() * 0.3
		var b := _box(n, Vector3(0.24, 0.18, 0.2) * (0.8 + _rng.randf() * 0.5), Vector3(cos(a) * r, 0.08, sin(a) * r + 0.6), Color(0.52, 0.5, 0.47), Vector3(0, _rng.randf() * TAU, 0.2))
		b.material_override = _mat(Color(0.5, 0.49, 0.46).lerp(Color(0.6, 0.57, 0.5), _rng.randf()))


## Spectacle Pond's access: a small brown launch sign by the dirt cartop path.
func _launch_sign(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw)
	_box(n, Vector3(0.06, 0.5, 0.06), Vector3(0, 0.25, 0), OLD_WOOD)
	_box(n, Vector3(0.42, 0.24, 0.03), Vector3(0, 0.5, 0.03), MW_GREEN)
	var t := Label3D.new()
	t.text = "SPECTACLE POND" if GameState.map_id != &"long_pond" else "TAMARACK PARK"
	t.font_size = 20
	t.pixel_size = 0.002
	t.modulate = Color(0.95, 0.93, 0.85)
	t.outline_size = 0
	t.position = Vector3(0, 0.5, 0.05)
	n.add_child(t)


## A concrete launch ramp: a wide slab from the top edge `p` running along +x (turned by
## `yaw`), draped on the ground over land and sloping on down under the water, with low curbs.
func _ramp(p: Vector2, yaw: float, length: float, width: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dirv := Vector2(cos(yaw), sin(yaw))
	var side := Vector2(-dirv.y, dirv.x)
	var n := 24
	var prev := []
	var last_land_y := 0.1
	var land_end := -1.0
	for i in n + 1:
		var f := float(i) / float(n)
		var c := p + dirv * length * f
		var row := []
		for sgn in [-1.0, 1.0]:
			var q: Vector2 = c + side * width * 0.5 * sgn
			var t := Vector2i(q.floor())
			var y: float
			if not w.map.is_water(t):
				y = w.ground_h(q.x, q.y) + 0.03
				last_land_y = y
				land_end = f
			else:
				var k := (f - maxf(land_end, 0.0)) / maxf(1.0 - maxf(land_end, 0.0), 0.01)
				y = lerpf(minf(last_land_y, 0.06), -0.45, k)
			row.append(Vector3(q.x, y, q.y))
		if i > 0:
			for v in [prev[0], row[0], row[1], prev[0], row[1], prev[1]]:
				st.set_color(CONCRETE.lightened(0.04 if (i % 4) < 2 else 0.0))   # the grooved bands
				st.add_vertex(v)
			for e in [0, 1]:   # curbs
				var up := Vector3(0, 0.07, 0)
				for v in [prev[e], prev[e] + up, row[e] + up, prev[e], row[e] + up, row[e]]:
					st.set_color(CONCRETE.darkened(0.12))
					st.add_vertex(v)
		prev = row
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := _mat(Color.WHITE, 0.9)
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	add_child(mi)


func _lake_name() -> String:
	return String(DB.maps[GameState.map_id].display_name).to_upper() if DB.maps.has(GameState.map_id) else ""


## A boulder in the lake, `size` tiles across. `high` is meters over the water; a negative one
## is that far under it, a dark shape you only see from close by. The big flat one has bushes.
func _lake_rock(p: Vector2, size: float, high: float) -> void:
	var n := Node3D.new()
	n.position = Vector3(p.x, 0.0, p.y)
	n.rotation.y = _rng.randf() * TAU
	add_child(n)
	var top := high * 0.4
	var grey := Color(0.62, 0.58, 0.53).lerp(Color(0.5, 0.49, 0.47), _rng.randf())
	var parts := 1 if size < 1.0 else 5
	for k in parts:
		var a := k * TAU / 4.0 + _rng.randf() * 0.5
		var off := Vector3.ZERO if k == 0 else Vector3(cos(a), 0, sin(a)) * size * 0.27
		var r := size * (0.5 if parts == 1 else 0.36 if k == 0 else 0.25)
		var m := CylinderMesh.new()   # (a chunky, tapered block: flat on top)
		var h := 0.7
		m.height = h
		m.bottom_radius = r * 1.1
		m.top_radius = r * _rng.randf_range(0.6, 0.85) if high < 0.6 or parts > 1 else r * 0.25
		m.radial_segments = 7
		m.rings = 0
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = _mat(grey.darkened(_rng.randf() * 0.12) if high > 0.0 else Color(0.2, 0.2, 0.17))
		mi.position = off + Vector3(0, top - h * 0.5 - (0.0 if k == 0 else _rng.randf() * 0.08), 0)
		mi.rotation = Vector3(_rng.randf_range(-0.1, 0.1), _rng.randf() * TAU, _rng.randf_range(-0.1, 0.1))
		n.add_child(mi)
	if parts > 1 and high > 0.6:
		for k in 5:
			var a2 := _rng.randf() * TAU
			var s := SphereMesh.new()
			s.radius = _rng.randf_range(0.09, 0.17)
			s.height = s.radius * 1.5
			s.radial_segments = 7
			s.rings = 4
			var b := MeshInstance3D.new()
			b.mesh = s
			b.material_override = _mat(Color(0.33, 0.5, 0.2).lerp(Color(0.5, 0.62, 0.24), _rng.randf()))
			b.position = Vector3(cos(a2) * size * 0.34, top + 0.05, sin(a2) * size * 0.34)
			n.add_child(b)


## Asian clams on a sandy shallow: a scatter of thumbnail shells, tan and white.
func _clam_bed(p: Vector2) -> void:
	var n := Node3D.new()
	add_child(n)
	var laid := 0
	for k in 600:   # (washed up along the waterline, where you can see them)
		var at := p + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * 3.2
		var gh := w.ground_h(at.x, at.y)
		if gh < -0.05 or gh > 0.14:
			continue
		laid += 1
		if laid > 60:
			break
		var c := Color(0.86, 0.8, 0.64).lerp(Color(0.96, 0.95, 0.9), _rng.randf())
		_box(n, Vector3(0.07, 0.025, 0.055), Vector3(at.x, gh + 0.015, at.y), c, Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf() * TAU, 0))


var _gate_arms: Array = []       # [pivot, open yaw, shut yaw]

## The state ramp's entrance (Booker's street view shots): a pair of chain-link swing gates with
## stop signs between yellow posts, fence each side, the gray attendant's shed and a picnic table.
func _lot_gate(p: Vector2) -> void:
	var steel := Color(0.66, 0.68, 0.7)
	var n := _root(p, 0.0)
	for s in [-1.0, 1.0]:
		_cyl(n, 0.07, 0.55, Vector3(0.0, 0.27, s * 1.75), Color(0.93, 0.7, 0.12))
		var arm := Node3D.new()
		arm.position = Vector3(0.0, 0.0, s * 1.65)
		n.add_child(arm)
		var L := 1.6
		for y in [0.1, 0.5]:
			_box(arm, Vector3(0.035, 0.035, L), Vector3(0, y, -s * L * 0.5), steel)
		for k in 4:
			_box(arm, Vector3(0.03, 0.42, 0.03), Vector3(0, 0.3, -s * L * k / 3.0), steel)
		for k in 9:
			_box(arm, Vector3(0.008, 0.4, 0.008), Vector3(0, 0.3, -s * (0.1 + k * 0.17)), steel.darkened(0.15), Vector3(0.5 * (1 if k % 2 == 0 else -1), 0, 0))
		var sign_ := _cyl(arm, 0.16, 0.02, Vector3(0.03, 0.34, -s * L * 0.55), Color(0.75, 0.1, 0.1), Vector3(0, 0, PI * 0.5), 8)
		sign_.name = "Stop"
		for f in [1.0, -1.0]:
			var t := Label3D.new()
			t.text = "STOP"
			t.font_size = 22
			t.pixel_size = 0.0035
			t.outline_size = 0
			t.position = Vector3(0.03 + f * 0.014, 0.34, -s * L * 0.55)
			t.rotation.y = PI * 0.5 * f
			arm.add_child(t)
		_gate_arms.append([arm, s * 1.5, 0.0])
		for k in 5:   # the fence on out to the trees
			_box(n, Vector3(0.04, 0.55, 0.04), Vector3(0, 0.27, s * (2.0 + k * 0.92)), steel)
		for y in [0.08, 0.52]:
			_box(n, Vector3(0.025, 0.025, 3.7), Vector3(0, y, s * 3.85), steel)
		_box(n, Vector3(0.008, 0.42, 3.7), Vector3(0, 0.3, s * 3.85), steel.darkened(0.25)).transparency = 0.6
	var shed := Node3D.new()
	shed.position = Vector3(1.5, 0, 3.5)
	n.add_child(shed)
	_box(shed, Vector3(1.0, 0.8, 0.8), Vector3(0, 0.4, 0), Color(0.6, 0.64, 0.67))
	for s in [-1.0, 1.0]:
		_box(shed, Vector3(1.12, 0.04, 0.56), Vector3(0, 0.93, s * 0.22), Color(0.25, 0.26, 0.29), Vector3(s * 0.6, 0, 0))
	_box(shed, Vector3(0.96, 0.24, 0.3), Vector3(0, 0.86, 0), Color(0.6, 0.64, 0.67))
	_box(shed, Vector3(0.02, 0.6, 0.46), Vector3(0.505, 0.32, 0), Color(0.93, 0.94, 0.94))
	_box(shed, Vector3(0.22, 0.24, 0.02), Vector3(-0.1, 0.5, -0.405), Color(0.2, 0.24, 0.28))
	_box(n, Vector3(0.8, 0.04, 0.3), Vector3(1.6, 0.32, 4.7), OLD_WOOD)   # the picnic table
	for s in [-1.0, 1.0]:
		_box(n, Vector3(0.8, 0.03, 0.12), Vector3(1.6, 0.18, 4.7 + s * 0.3), OLD_WOOD)
		_box(n, Vector3(0.05, 0.32, 0.6), Vector3(1.6 + s * 0.28, 0.16, 4.7), OLD_WOOD.darkened(0.1))
	_swing_gates(100.0)


func _swing_gates(dt: float) -> void:
	var shut := Story.active() and Story.lot_shut()
	for g in _gate_arms:
		g[0].rotation.y = move_toward(g[0].rotation.y, g[2] if shut else g[1], dt * 0.8)


## Painted stall lines on the ramp lot: two rows of long trailer stalls, facing a middle aisle.
func _lot_lines(p: Vector2, size: Vector2) -> void:
	var white := Color(0.88, 0.88, 0.84)
	var y0 := w.surface_h(p.x, p.y) + 0.012
	var n := Node3D.new()
	n.position = Vector3(p.x, y0, p.y)
	add_child(n)
	var stall := 0.9
	var depth := size.y * 0.3
	var k := -size.x * 0.5 + 0.6
	while k < size.x * 0.5 - 0.5:
		for zc in [-size.y * 0.5 + 0.3 + depth * 0.5, size.y * 0.5 - 0.3 - depth * 0.5]:
			_box(n, Vector3(0.05, 0.01, depth), Vector3(k, 0, zc), white)
		k += stall
	# the hatched no-parking strip by the entrance
	for j in 5:
		_box(n, Vector3(0.05, 0.01, 0.6), Vector3(size.x * 0.5 - 0.4, 0, size.y * 0.5 - 0.5 - j * 0.25), white, Vector3(0, 0.7, 0))


## The boatyard office (the 'Gwam): a low gray shed by the highway with a BOATYARD board
## and a counter window facing the road, where you rent a boat (YardMenu, main.gd).
func _yard_office(p: Vector2, yaw: float) -> void:
	var n := _root(p, yaw, true)
	var siding := Color(0.62, 0.64, 0.62)
	_box(n, Vector3(4.4, 1.1, 2.6), Vector3(0, 0.55, 0), siding)
	_box(n, Vector3(4.7, 0.08, 2.9), Vector3(0, 1.14, 0), Color(0.32, 0.33, 0.34))      # flat roof
	_box(n, Vector3(1.0, 0.45, 0.04), Vector3(0.6, 0.62, 1.31), Color(0.35, 0.45, 0.5))   # counter window
	_box(n, Vector3(1.1, 0.06, 0.2), Vector3(0.6, 0.38, 1.38), OLD_WOOD)                # its sill
	_box(n, Vector3(0.45, 0.85, 0.04), Vector3(-1.2, 0.43, 1.31), Color(0.25, 0.3, 0.38))   # door
	_box(n, Vector3(1.9, 0.34, 0.05), Vector3(0, 1.4, 1.2), Color(0.92, 0.9, 0.84))     # the board
	var t := Label3D.new()
	t.text = "BOATYARD"
	t.font_size = 40
	t.pixel_size = 0.004
	t.modulate = Color(0.2, 0.3, 0.45)
	t.outline_size = 0
	t.position = Vector3(0, 1.4, 1.23)
	n.add_child(t)
	_box(n, Vector3(0.9, 0.5, 0.5), Vector3(1.6, 0.25, 1.6), Color(0.85, 0.85, 0.82))   # a stack of hull wraps


# ------------------------------------------------------------ highway traffic (not Turner)

## Cars and trucks along the widest road on the map (the 'Gwam: Route 25 over its bridge),
## both ways, all day; fewer at night, with headlights. Instead of the plane (Booker).
const CAR_SPEED := 5.0       # tiles a second
const CAR_COUNT := 14
var _road := PackedVector2Array()
var _road_len := PackedFloat32Array()
var _road_half := 1.0
var _cars: Array = []        # {node, s (tiles along), dir (+1/-1), speed}


func _setup_traffic() -> void:
	var best := {}
	for ln in w.map.lines:
		if ln.kind == "road" and (best.is_empty() or float(ln.width) > float(best.width)):
			best = ln
	if best.is_empty() or float(best.width) < 3.0:
		return   # (no highway here)
	_road = LakeMap.curve(best.points, 0.5)
	_road_half = float(best.width) * 0.5
	_road_len.resize(_road.size())
	var acc := 0.0
	for i in _road.size():
		if i > 0:
			acc += _road[i].distance_to(_road[i - 1])
		_road_len[i] = acc
	# spread out along each lane so nobody starts on top of anybody
	var per_lane := CAR_COUNT / 2
	for i in CAR_COUNT:
		var dir := 1 if i % 2 == 0 else -1
		var k := i / 2
		var node := _car_model()
		var want := CAR_SPEED * _rng.randf_range(0.85, 1.15)
		_cars.append({"node": node, "s": acc * (float(k) + _rng.randf() * 0.4) / float(per_lane), "dir": dir,
			"want": want, "speed": want, "len": float(node.get_meta("length")), "day_only": i % 3 == 0})


## Cars and trucks from the kit (scripts/iso/town_kit.gd), in real metres like the boats.
const CAR_KINDS := ["sedan", "sedan", "sedan", "wagon", "wagon", "pickup", "pickup", "box"]


const CAR_LENGTH := {"sedan": 4.7, "wagon": 4.6, "pickup": 5.1, "box": 6.8}   # metres
const CAR_GAP := 1.0          # tiles kept clear behind the car ahead, stopped
const CAR_HEADWAY := 0.7      # and this many seconds more at speed
const CAR_ACCEL := 2.5        # tiles/s/s speeding up
const CAR_BRAKE := 8.0        # tiles/s/s slowing down


func _car_model() -> Node3D:
	var kind: String = CAR_KINDS[_rng.randi() % CAR_KINDS.size()]
	var n := TownKit.car(kind, _rng)
	n.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
	n.set_meta("length", float(CAR_LENGTH[kind]) * IsoWorld.BOAT_SCALE)
	add_child(n)
	return n


## Each car keeps its distance behind the next one in its lane (Booker: faster ones drove
## straight through slower ones): it eases off toward the leader's speed as the gap closes,
## and can never move up past the leader's tail.
func _follow_traffic(dt: float, total: float) -> void:
	for dir in [1, -1]:
		var lane: Array = []
		for c in _cars:
			if int(c.dir) == dir:
				lane.append(c)
		if lane.size() < 2:
			continue
		# front to back along the direction of travel
		lane.sort_custom(func(a, b): return float(a.s) * dir > float(b.s) * dir)
		for i in lane.size():
			var c: Dictionary = lane[i]
			var ahead: Dictionary = lane[(i - 1 + lane.size()) % lane.size()]
			var gap := fposmod((float(ahead.s) - float(c.s)) * dir, total) - (float(ahead.len) + float(c.len)) * 0.5
			var safe := CAR_GAP + float(c.speed) * CAR_HEADWAY
			var target := clampf(float(ahead.speed) + (gap - safe) * 1.5, 0.0, float(c.want))
			var v := float(c.speed)
			v = minf(v + CAR_ACCEL * dt, target) if target > v else maxf(v - CAR_BRAKE * dt, target)
			var step := minf(v * dt, maxf(gap - CAR_GAP * 0.5, 0.0))   # (never into the car ahead)
			c.speed = v
			c.s = fposmod(float(c.s) + step * dir, total)


## Where on the road a car is: position and heading, `s` tiles from the start.
func _road_at(s: float) -> Array:
	var i := _road_len.bsearch(s)
	i = clampi(i, 1, _road.size() - 1)
	var a := _road[i - 1]
	var b := _road[i]
	var seg := maxf(_road_len[i] - _road_len[i - 1], 0.001)
	var t := clampf((s - _road_len[i - 1]) / seg, 0.0, 1.0)
	return [a.lerp(b, t), (b - a).normalized()]


func _drive_cars(dt: float) -> void:
	var total := _road_len[_road_len.size() - 1]
	var night := WorldClock.daylight() < 0.3
	_follow_traffic(dt, total)
	for c in _cars:
		var at: Array = _road_at(c.s)
		var p: Vector2 = at[0]
		var d: Vector2 = at[1] * float(c.dir)
		var side := Vector2(-d.y, d.x)
		var q := p - side * _road_half * 0.45   # (drive on the right)
		var n: Node3D = c.node
		n.position = Vector3(q.x, w.surface_h(q.x, q.y), q.y)
		n.rotation.y = atan2(d.x, d.y)
		n.visible = not (night and c.day_only)   # (fewer at night)
		var l := n.get_node_or_null("Lights") as MeshInstance3D
		if l:
			var m := l.material_override as StandardMaterial3D
			m.emission_enabled = night
			m.emission = Color(1.0, 0.9, 0.7)
			m.emission_energy_multiplier = 2.0


## Room for a stored boat at a map point: dry open ground, clear of houses and the shack.
func _yard_free(at: Vector2) -> bool:
	for d in [Vector2(-0.5, -0.6), Vector2(0.5, -0.6), Vector2(-0.5, 0.6), Vector2(0.5, 0.6)]:
		var t := Vector2i((at + d).floor())
		if not w.map.in_bounds(t) or not w.map.is_walkable(t) or w.map.char_at(t) in ["H", "W", "O", "R", "D"]:
			return false
	for pr in w.map.props:
		if at.distance_to(pr.pos) < 1.6:
			return false
	return true


## The boatyard by the ramp, after Booker's street view of the real one: mostly bigger boats
## than this pond could float (saltwater cruisers, center consoles, small sailboats) on
## trailers or jack stands, plenty of empty trailers, chain-link round it. Shrink-wrap comes
## on in the fall and stays through winter. Models: scripts/iso/town_kit.gd.
const TownKit := preload("res://scripts/iso/town_kit.gd")
const YARD_COL := 1.55       # tiles between boats side by side
const YARD_ROW := 4.6        # tiles per row of boats (a 10 m cruiser is about 4.3)


func _boatyard(p: Vector2, size: Vector2) -> void:
	var n := _root(p, 0.0)
	var S := IsoWorld.BOAT_SCALE
	var wrap_p: float = [0.25, 0.0, 0.3, 0.75][clampi(WorldClock.season, 0, 3)]
	var cols := maxi(1, int(size.x / YARD_COL))
	var rows := maxi(1, int(size.y / YARD_ROW))
	var aisle := (size.y - rows * YARD_ROW) / float(rows)
	for r in rows:
		var front := r == rows - 1   # (the row along the fence by the road: mostly empty trailers)
		for c in cols:
			var at := Vector2(-size.x * 0.5 + YARD_COL * (c + 0.5), -size.y * 0.5 + (YARD_ROW + aisle) * (r + 0.5))
			var roll := _rng.randf()
			if roll < 0.06:
				continue   # an empty spot
			var kind := "trailer"
			if roll < (0.45 if front else 0.2):
				kind = "trailer"
			elif roll < 0.52:
				kind = "console"
			elif roll < 0.7:
				kind = "cruiser"
			elif roll < 0.78:
				kind = "flybridge"
			else:
				kind = "sail"
			if kind in ["console", "cruiser", "flybridge"] and _rng.randf() < wrap_p:
				kind = "wrap"
			var trailer_p: float = {"console": 0.7, "sail": 0.55, "cruiser": 0.25, "flybridge": 0.05, "wrap": 0.3, "trailer": 1.0}[kind]
			var built: Array = TownKit.yard_boat(kind, _rng, _rng.randf() < trailer_p)
			if float(built[1]) * S > YARD_ROW - 0.15 and kind != "trailer":
				(built[0] as Node).free()
				built = TownKit.yard_boat(kind, _rng, false)   # (too long on its trailer: up on stands)
			var long_t := float(built[1]) * S
			var ok := true
			for k in 5:
				if not _yard_free(p + at + Vector2(0, (float(k) / 4.0 - 0.5) * long_t * 0.9)):
					ok = false
					break
			if not ok:
				(built[0] as Node).free()
				continue   # (the shop, the ramp or the water there)
			var b := Node3D.new()
			var g := w.ground_h(p.x + at.x, p.y + at.y) - n.position.y
			b.position = Vector3(at.x + _rng.randf_range(-0.08, 0.08), g, at.y)
			b.rotation.y = (0.0 if kind == "trailer" or _rng.randf() < 0.75 else PI) + _rng.randf_range(-0.05, 0.05)
			n.add_child(b)
			var mi: MeshInstance3D = built[0]
			mi.scale = Vector3.ONE * S
			b.add_child(mi)
	_yard_fence(p, size, n)


## Chain-link round a boatyard, open on the side toward the nearest road (the gate) and
## broken where it would cross a building, the ramp or water.
func _yard_fence(p: Vector2, size: Vector2, n: Node3D) -> void:
	var h := size * 0.5 + Vector2(0.3, 0.3)
	var corners := [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]
	var gate := -1
	var best := INF
	for ln in w.map.lines:
		if not (ln.kind in ["road", "dirt"]):
			continue
		for q in LakeMap.curve(ln.points, 1.0):
			var d: Vector2 = q - p
			if d.length() < best:
				best = d.length()
				var ax := absf(d.x) / h.x
				var ay := absf(d.y) / h.y
				gate = (1 if d.x > 0 else 3) if ax > ay else (2 if d.y > 0 else 0)
	var ground := func(q: Vector2) -> float: return w.ground_h(p.x + q.x, p.y + q.y) - n.position.y
	for side in 4:
		if side == gate:
			continue
		var a: Vector2 = corners[side]
		var b: Vector2 = corners[(side + 1) % 4]
		var steps := maxi(1, int(ceil(a.distance_to(b))))
		var run: Array = []
		for k in steps + 1:
			var q := a.lerp(b, float(k) / float(steps))
			var t := Vector2i((p + q).floor())
			var free := w.map.in_bounds(t) and w.map.is_walkable(t) and not (w.map.char_at(t) in ["H", "W", "O", "R", "D"])
			if free:
				run.append(q)
			if (not free or k == steps) and run.size() > 1:
				TownKit.fence(n, run, ground)
			if not free:
				run = []
