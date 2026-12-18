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
var _plane_from := Vector3.ZERO
var _plane_to := Vector3.ZERO
const PLANE_SECS := 26.0
const PLANE_HEIGHT := 9.0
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
	_plane = _plane_model()
	_plane.visible = false
	add_child(_plane)
	_plane_wait = _rng.randf_range(30.0, 90.0)


## Where IsoTrees leaves the woods open for a landmark: [center, radius] (tiles).
const CLEAR := {"foundation": 2.9, "trailer": 3.8, "hideout": 1.9, "survey": 2.2,
		"mailbox": 0.7, "eviction": 0.6, "landing": 1.4, "rookery": 0.9}

static func clearings(map) -> Array:
	var out: Array = []
	for sp in map.spots:
		var k := String(sp.kind)
		if CLEAR.has(k):
			out.append([sp.pos, CLEAR[k]])
		elif k == "wetland":
			out.append([sp.pos, maxf(sp.args[0], sp.args[1]) + 0.8])
		elif k == "boardwalk" and sp.args.size() > 1:
			var to := Vector2(sp.args[0], sp.args[1])
			var n := int(ceil(sp.pos.distance_to(to) / 0.8)) + 1
			for i in n:
				out.append([sp.pos.lerp(to, float(i) / float(n - 1)), 1.1])
			out.append([sp.pos + (sp.pos - to).normalized() * 1.2, 1.4])   # (where it starts in the woods)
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
## there, a chimney stub, weeds. The one at the top of the yellow path was your home.
func _foundation(p: Vector2, yaw: float, home: bool) -> void:
	var n := _root(p, yaw)
	var size := Vector2(2.6, 1.9) if home else Vector2(2.2, 1.7)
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
	if home:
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

func _plane_model() -> Node3D:
	var pl := Node3D.new()
	pl.scale = Vector3.ONE * 2.2
	var white := Color(0.92, 0.92, 0.9)
	_cyl(pl, 0.07, 0.9, Vector3.ZERO, white, Vector3(0, 0, PI / 2), 8)                 # fuselage along +x
	_box(pl, Vector3(0.22, 0.02, 1.2), Vector3(0.05, 0.06, 0), white)                 # wing (high-wing)
	_box(pl, Vector3(0.12, 0.015, 0.42), Vector3(-0.42, 0.02, 0), white)              # tailplane
	_box(pl, Vector3(0.12, 0.16, 0.015), Vector3(-0.42, 0.09, 0), Color(0.7, 0.15, 0.12))   # fin
	_box(pl, Vector3(0.9, 0.025, 0.145), Vector3(0, 0.0, 0), Color(0.7, 0.15, 0.12))  # the stripe
	return pl


## Now and then in daylight a small plane crosses the sky (the airport deal never quite
## went away).
func _process(dt: float) -> void:
	if not w or not w.player_model:
		return
	if _plane_t < 0.0:
		_plane_wait -= dt
		if _plane_wait > 0.0 or WorldClock.daylight() < 0.5:
			return
		# a line through the sky that, seen from the camera, crosses right over the angler
		var eye := (Basis(Vector3.UP, w.yaw) * IsoWorld.CAM_OFFSET).normalized()
		var c := w.player_model.position + eye * (PLANE_HEIGHT / eye.y)
		var dir := Vector2.from_angle(_rng.randf() * TAU)
		_plane_from = c - Vector3(dir.x, 0, dir.y) * 40.0
		_plane_to = c + Vector3(dir.x, 0, dir.y) * 40.0
		_plane.rotation = Vector3(0, -dir.angle(), 0)
		_plane.visible = true
		_plane_t = 0.0
		Story.think_once("plane")
		plane_passed.emit()
		return
	_plane_t += dt
	var k := _plane_t / PLANE_SECS
	_plane.position = _plane_from.lerp(_plane_to, k)
	if k >= 1.0:
		_plane.visible = false
		_plane_t = -1.0
		_plane_wait = _rng.randf_range(240.0, 600.0)   # a few game hours apart
