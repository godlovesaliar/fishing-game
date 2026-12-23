class_name Wildlife
extends Node3D
## Turner Pond's animals (Booker's list): Canada geese off the big island, with a nest in
## spring and a gander who will run you off it; mallards in the coves; painted turtles
## basking on blowdowns that slide off when you come near; a snapping turtle's head in the
## weeds; a great blue heron in the shallows that flies off; an osprey circling the open
## water; rabbits on the trails and squirrels at the edge of the woods. Small low-poly
## figures built here from primitives, one loop drives them all.

## Where the geese live: off the south end of the big island (tiles).
const GEESE_HOME := Vector2(27.5, 174.5)
const NEST := Vector2(26.4, 171.6)

var w: IsoWorld
var map: LakeMap
var season := 1
var _rng := RandomNumberGenerator.new()
var _a: Array[Dictionary] = []
var _t := 0.0
var _mats := {}


func build(world: IsoWorld) -> void:
	w = world
	map = world.map
	season = WorldClock.season
	_rng.seed = 1949
	if map.width < 100:
		return   # Turner Pond's animals; other maps get their own later
	_geese()
	if season != 3:
		_ducks()
		_turtles()
		_herons()
	if season <= 1:
		_osprey()
	_rabbits_and_squirrels()
	_deer()


func _m(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if not _mats.has(key):
		_mats[key] = w._mat(c)
	return _mats[key]


func _ball(parent: Node3D, r: float, at: Vector3, sc: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	mi.mesh = sm
	mi.scale = sc
	mi.position = at
	mi.material_override = _m(c)
	parent.add_child(mi)
	return mi


func _rod(parent: Node3D, r: float, length: float, at: Vector3, rot: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = length
	cm.radial_segments = 5
	cm.rings = 1
	mi.mesh = cm
	mi.position = at
	mi.rotation = rot
	mi.material_override = _m(c)
	parent.add_child(mi)
	return mi


func _add(kind: String, node: Node3D, home: Vector3, extra := {}) -> Dictionary:
	node.position = home
	add_child(node)
	var d := {"kind": kind, "node": node, "home": home, "target": home, "state": 0, "t": _rng.randf() * 5.0, "speed": 0.4}
	d.merge(extra, true)
	_a.append(d)
	return d


func _water_near(c: Vector2, r: float, min_depth := 0.5) -> Vector2:
	for k in 40:
		var p := c + Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r))
		var t := Vector2i(floori(p.x), floori(p.y))
		if map.is_water(t) and map.depth_at_tile(t) >= min_depth:
			return p
	return Vector2.INF


# ------------------------------------------------------------------ figures

## A Canada goose: brown-grey body, black neck and head, white chin strap.
func _goose_node() -> Node3D:
	var g := Node3D.new()
	g.scale = Vector3.ONE * 1.5
	_ball(g, 0.1, Vector3(0, 0.05, 0), Vector3(0.85, 0.6, 1.3), Color(0.45, 0.4, 0.33))
	_ball(g, 0.06, Vector3(0, 0.05, 0.1), Vector3(0.8, 0.5, 0.9), Color(0.85, 0.83, 0.78))   # pale belly/tail
	var neck := _rod(g, 0.018, 0.16, Vector3(0, 0.15, -0.12), Vector3(-0.25, 0, 0), Color(0.06, 0.06, 0.06))
	neck.name = "Neck"
	var head := _ball(g, 0.03, Vector3(0, 0.235, -0.15), Vector3(0.8, 0.8, 1.4), Color(0.06, 0.06, 0.06))
	head.name = "Head"
	_ball(g, 0.012, Vector3(0, 0.0, 0.01), Vector3(2.2, 1.6, 1.4), Color(0.92, 0.92, 0.9)).reparent(head, false)
	var wings := Node3D.new()
	wings.name = "Wings"
	g.add_child(wings)
	for s in [-1, 1]:
		var wing := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.22, 0.012, 0.13)
		wing.mesh = bm
		wing.material_override = _m(Color(0.38, 0.34, 0.28))
		wing.position = Vector3(s * 0.12, 0.09, 0.0)
		wing.visible = false
		wing.name = "W%d" % s
		wings.add_child(wing)
	return g


func _duck_node(drake: bool) -> Node3D:
	var d := Node3D.new()
	d.scale = Vector3.ONE * 1.3
	_ball(d, 0.065, Vector3(0, 0.03, 0), Vector3(0.85, 0.6, 1.3), Color(0.5, 0.45, 0.4) if drake else Color(0.48, 0.36, 0.24))
	_ball(d, 0.032, Vector3(0, 0.1, -0.07), Vector3(1, 1, 1.2), Color(0.12, 0.35, 0.18) if drake else Color(0.5, 0.38, 0.26))
	_ball(d, 0.012, Vector3(0, 0.095, -0.11), Vector3(1, 0.6, 1.8), Color(0.85, 0.7, 0.2))
	return d


func _turtle_node(big: bool) -> Node3D:
	var t := Node3D.new()
	var s := 1.8 if big else 1.0
	_ball(t, 0.05 * s, Vector3(0, 0.012 * s, 0), Vector3(1, 0.42, 1.25), Color(0.18, 0.22, 0.14) if not big else Color(0.25, 0.22, 0.15))
	_ball(t, 0.016 * s, Vector3(0, 0.012 * s, -0.07 * s), Vector3(1, 0.8, 1.3), Color(0.2, 0.25, 0.12))
	if not big:   # the painted turtle's red edge
		var rim := _ball(t, 0.052, Vector3(0, 0.006, 0), Vector3(1, 0.12, 1.25), Color(0.55, 0.2, 0.1))
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return t


## Great blue heron, standing.
func _heron_node() -> Node3D:
	var h := Node3D.new()
	var grey := Color(0.48, 0.52, 0.58)
	_ball(h, 0.07, Vector3(0, 0.32, 0.02), Vector3(0.75, 0.75, 1.4), grey)
	_rod(h, 0.016, 0.2, Vector3(0, 0.45, -0.07), Vector3(-0.35, 0, 0), Color(0.62, 0.64, 0.68))
	_ball(h, 0.028, Vector3(0, 0.56, -0.11), Vector3(0.8, 0.8, 1.2), Color(0.85, 0.86, 0.85))
	_rod(h, 0.008, 0.11, Vector3(0, 0.555, -0.18), Vector3(PI / 2 - 0.1, 0, 0), Color(0.8, 0.65, 0.25))
	for s in [-1, 1]:
		_rod(h, 0.007, 0.27, Vector3(s * 0.025, 0.13, 0.03), Vector3.ZERO, Color(0.35, 0.3, 0.22))
	var wings := Node3D.new()
	wings.name = "Wings"
	h.add_child(wings)
	for s in [-1, 1]:
		var wing := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.42, 0.012, 0.16)
		wing.mesh = bm
		wing.material_override = _m(grey.darkened(0.1))
		wing.position = Vector3(s * 0.22, 0.33, 0.0)
		wing.visible = false
		wings.add_child(wing)
	return h


func _osprey_node() -> Node3D:
	var o := Node3D.new()
	_ball(o, 0.05, Vector3.ZERO, Vector3(0.8, 0.7, 1.6), Color(0.9, 0.9, 0.88))
	_ball(o, 0.03, Vector3(0, 0.01, -0.08), Vector3.ONE, Color(0.92, 0.92, 0.9))
	for s in [-1, 1]:
		var wing := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.36, 0.01, 0.1)
		wing.mesh = bm
		wing.material_override = _m(Color(0.3, 0.24, 0.18))
		wing.position = Vector3(s * 0.2, 0.01, 0.0)
		wing.rotation.z = s * 0.15
		o.add_child(wing)
	return o


func _rabbit_node() -> Node3D:
	var r := Node3D.new()
	var brown := Color(0.5, 0.4, 0.3) if season != 3 else Color(0.55, 0.47, 0.38)
	_ball(r, 0.045, Vector3(0, 0.04, 0.01), Vector3(0.9, 0.85, 1.2), brown)
	_ball(r, 0.028, Vector3(0, 0.08, -0.045), Vector3.ONE, brown)
	for s in [-1, 1]:
		_ball(r, 0.01, Vector3(s * 0.012, 0.12, -0.04), Vector3(0.7, 2.6, 0.6), brown.darkened(0.1))
	_ball(r, 0.014, Vector3(0, 0.05, 0.06), Vector3.ONE, Color(0.92, 0.9, 0.86))
	return r


func _squirrel_node() -> Node3D:
	var q := Node3D.new()
	var grey := Color(0.5, 0.49, 0.47)
	_ball(q, 0.03, Vector3(0, 0.035, 0), Vector3(0.9, 0.9, 1.3), grey)
	_ball(q, 0.02, Vector3(0, 0.06, -0.035), Vector3.ONE, grey)
	_ball(q, 0.025, Vector3(0, 0.07, 0.045), Vector3(0.8, 1.8, 0.8), grey.lightened(0.1))
	return q


## A whitetail: tan in summer, grey-brown in winter, white flag of a tail.
func _deer_node(buck: bool) -> Node3D:
	var d := Node3D.new()
	var coat := Color(0.55, 0.38, 0.22) if season <= 1 else Color(0.42, 0.36, 0.3)
	_ball(d, 0.1, Vector3(0, 0.33, 0), Vector3(0.8, 0.85, 2.5), coat)
	for sx in [-0.05, 0.05]:
		for sz in [-0.17, 0.17]:
			_rod(d, 0.014, 0.28, Vector3(sx, 0.14, sz), Vector3.ZERO, coat.darkened(0.2))
	var head := Node3D.new()
	head.position = Vector3(0, 0.38, -0.2)
	d.add_child(head)
	_rod(head, 0.028, 0.18, Vector3(0, 0.07, -0.04), Vector3(-0.45, 0, 0), coat)
	_ball(head, 0.04, Vector3(0, 0.15, -0.1), Vector3(0.75, 0.8, 1.6), coat)
	_ball(head, 0.012, Vector3(0, 0.14, -0.16), Vector3.ONE, Color(0.1, 0.08, 0.07))
	for s2 in [-1, 1]:
		_ball(head, 0.014, Vector3(s2 * 0.035, 0.2, -0.07), Vector3(0.6, 1.6, 0.4), coat.darkened(0.1))
		if buck and season >= 1:
			_rod(head, 0.006, 0.09, Vector3(s2 * 0.025, 0.23, -0.08), Vector3(-0.3, 0, s2 * 0.5), Color(0.75, 0.7, 0.58))
	var tail := _ball(d, 0.03, Vector3(0, 0.36, 0.26), Vector3(0.8, 1.4, 0.6), Color(0.93, 0.91, 0.87))
	d.set_meta("head", head)
	d.set_meta("tail", tail)
	return d


# ------------------------------------------------------------------ who lives where

## Two or three deer browse along the deer trail at dawn and dusk, and bound off,
## tails up, when they see you.
func _deer() -> void:
	for ln in map.lines:
		if ln.kind != "deer":
			continue
		var pts: Array = ln.points
		for k in 3:
			var i := _rng.randi_range(1, pts.size() - 1)
			var p: Vector2 = (pts[i - 1] as Vector2).lerp(pts[i], _rng.randf()) + Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5))
			var node := _deer_node(k == 0)
			node.rotation.y = _rng.randf() * TAU
			_add("deer", node, Vector3(p.x, w.ground_h(p.x, p.y), p.y))

func _geese() -> void:
	var n := 5 if season != 3 else 3
	for k in n:
		var p := _water_near(GEESE_HOME, 3.0, 0.3)
		if p == Vector2.INF:
			continue
		var g := _goose_node()
		_add("goose", g, Vector3(p.x, 0.0, p.y), {"speed": 0.25})
	if season == 0:
		# nesting: one sits on the nest at the island's edge, her gander guards it
		var nest := Node3D.new()
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.06
		tm.outer_radius = 0.16
		ring.mesh = tm
		ring.material_override = _m(Color(0.45, 0.38, 0.25))
		nest.add_child(ring)
		nest.position = Vector3(NEST.x, w.ground_h(NEST.x, NEST.y), NEST.y)
		add_child(nest)
		var hen := _goose_node()
		hen.scale = Vector3(1.5, 1.2, 1.5)
		hen.position = nest.position + Vector3(0, -0.02, 0)
		hen.rotation.y = 2.4
		add_child(hen)
		var gander := _goose_node()
		var gp := NEST + Vector2(0.9, 0.7)
		_add("gander", gander, Vector3(gp.x, w.ground_h(gp.x, gp.y), gp.y), {"speed": 0.25, "nest": nest.position})


func _ducks() -> void:
	for c: Vector2 in [Vector2(40.0, 150.0), Vector2(95.0, 120.0), Vector2(120.0, 60.0), Vector2(64.0, 175.0)]:
		for k in 2:
			var p := _water_near(c, 5.0, 0.3)
			if p != Vector2.INF:
				_add("duck", _duck_node(k == 0), Vector3(p.x, 0.0, p.y), {"speed": 0.2})


func _turtles() -> void:
	# painted turtles bask on blowdowns along wooded shores; a few logs get one or two
	var logs: Array[Vector2i] = []
	for y in map.height:
		for x in map.width:
			if map.char_at(Vector2i(x, y)) == "q":
				logs.append(Vector2i(x, y))
	var r2 := RandomNumberGenerator.new()
	r2.seed = 77
	for k in mini(14, logs.size()):
		var t: Vector2i = logs[r2.randi() % logs.size()]
		for j in r2.randi_range(1, 2):
			var p := Vector3(t.x + 0.5 + j * 0.12, 0.06, t.y + 0.5 + j * 0.05)
			var tu := _turtle_node(false)
			tu.rotation.y = r2.randf() * TAU
			_add("turtle", tu, p)
	# a snapping turtle's head breaks the surface in the weedy shallows now and then
	for c: Vector2 in [Vector2(52.0, 167.0), Vector2(130.0, 30.0), Vector2(62.0, 196.0)]:
		var p2 := _water_near(c, 3.0, 0.5)
		if p2 != Vector2.INF:
			var sn := _turtle_node(true)
			_add("snapper", sn, Vector3(p2.x, -0.12, p2.y))


func _herons() -> void:
	for c: Vector2 in [Vector2(46.0, 205.0), Vector2(58.0, 160.0), Vector2(135.0, 95.0)]:
		for k in 40:
			var p := c + Vector2(_rng.randf_range(-4, 4), _rng.randf_range(-4, 4))
			var t := Vector2i(floori(p.x), floori(p.y))
			if map.is_water(t) and map.depth_at_tile(t) <= 1.0 and w._shoreline(t):
				var h := _heron_node()
				h.rotation.y = _rng.randf() * TAU
				_add("heron", h, Vector3(p.x, w.ground_h(p.x, p.y) * 0.3, p.y))
				break


func _osprey() -> void:
	_add("osprey", _osprey_node(), Vector3(60.0, 4.0, 120.0), {"center": Vector3(70.0, 4.0, 110.0), "radius": 14.0})


func _rabbits_and_squirrels() -> void:
	var spots: Array[Vector2] = []
	for ln in map.lines:
		if ln.kind in ["foot", "overgrown", "trail"]:
			for p in ln.points:
				spots.append(p)
	for k in mini(8, spots.size()):
		var p: Vector2 = spots[_rng.randi() % spots.size()] + Vector2(_rng.randf_range(-0.8, 0.8), _rng.randf_range(-0.8, 0.8))
		var node := _rabbit_node() if k % 2 == 0 else _squirrel_node()
		node.rotation.y = _rng.randf() * TAU
		_add("rabbit" if k % 2 == 0 else "squirrel", node, Vector3(p.x, w.ground_h(p.x, p.y), p.y))


# ------------------------------------------------------------------ behaviour

func _process(dt: float) -> void:
	_t += dt
	if w == null or w.ow == null:
		return
	var me := IsoWorld.to3(w.ow.player.position)
	var hour := WorldClock.minutes / 60.0
	for a in _a:
		var n: Node3D = a.node
		var to_me := Vector2(me.x - n.position.x, me.z - n.position.z)
		var dist := to_me.length()
		a.t = float(a.t) - dt
		match String(a.kind):
			"goose", "duck":
				_paddle(a, dt, dist, to_me, 2.5 if a.kind == "duck" else 2.0)
			"gander":
				_gander(a, dt, me, dist)
			"turtle":
				_turtle(a, dt, dist, hour)
			"snapper":
				# surfaces for a few seconds, then gone for a while
				if float(a.t) <= 0.0:
					a.state = 1 - int(a.state)
					a.t = _rng.randf_range(4.0, 7.0) if int(a.state) == 1 else _rng.randf_range(15.0, 40.0)
				var y := -0.02 if int(a.state) == 1 and dist > 2.0 else -0.14
				n.position.y = lerpf(n.position.y, y, dt * 2.0)
			"heron":
				_heron(a, dt, dist)
			"osprey":
				var ang := _t * 0.12
				var c: Vector3 = a.center
				var r: float = a.radius
				n.position = c + Vector3(cos(ang) * r, sin(_t * 0.3) * 0.4, sin(ang) * r)
				n.rotation.y = -ang
				n.rotation.z = 0.25
			"rabbit", "squirrel":
				_critter(a, dt, dist, to_me)
			"deer":
				_deer_tick(a, dt, dist, to_me, hour)


## Geese and ducks drift about near home, and paddle away if you come close.
func _paddle(a: Dictionary, dt: float, dist: float, to_me: Vector2, shy: float) -> void:
	var n: Node3D = a.node
	var home: Vector3 = a.home
	var target: Vector3 = a.target
	if dist < shy:
		var away := -to_me.normalized() * 1.5
		var cand := n.position + Vector3(away.x, 0, away.y)
		if map.is_water(Vector2i(floori(cand.x), floori(cand.z))):
			target = cand
	elif float(a.t) <= 0.0 or n.position.distance_to(target) < 0.1:
		var p := _water_near(Vector2(home.x, home.z), 3.0, 0.3)
		if p != Vector2.INF:
			target = Vector3(p.x, 0.0, p.y)
		a.t = _rng.randf_range(6.0, 14.0)
	a.target = target
	_move(n, target, float(a.speed) * (3.0 if dist < shy else 1.0), dt)
	n.position.y = sin(_t * 1.3 + home.x) * 0.006


func _deer_tick(a: Dictionary, dt: float, dist: float, to_me: Vector2, hour: float) -> void:
	var n: Node3D = a.node
	var home: Vector3 = a.home
	var head: Node3D = n.get_meta("head")
	var tail: Node3D = n.get_meta("tail")
	var out := (hour > 4.5 and hour < 9.5) or (hour > 16.5 and hour < 21.0)
	match int(a.state):
		0:
			n.visible = out
			if not out:
				return
			# head down browsing, up now and then to look round
			var up := sin(_t * 0.4 + home.x) > 0.6
			head.rotation.x = lerpf(head.rotation.x, 0.0 if up else -1.1, dt * 2.0)
			tail.rotation.x = 0.0
			if dist < 5.0:
				a.state = 1
				a.k = 0.0
				var away := -to_me.normalized()
				a.target = n.position + Vector3(away.x, 0, away.y) * 9.0
				_deer_sound()
		1:
			a.k = float(a.get("k", 0.0)) + dt
			head.rotation.x = lerpf(head.rotation.x, 0.25, dt * 6.0)
			tail.rotation.x = -1.2   # the white flag
			_move(n, a.target, 3.4, dt)
			n.position.y = w.ground_h(n.position.x, n.position.z) + absf(sin(float(a.k) * 6.0)) * 0.22
			if float(a.k) > 2.6:
				n.visible = false
				a.state = 2
				a.t = _rng.randf_range(60.0, 120.0)
		2:
			if float(a.t) <= 0.0 and Vector2(home.x - n.position.x, home.z - n.position.z).length() + dist > 14.0:
				n.position = home
				a.state = 0


var _deer_at := -100000   # (ms) when the last bunch went


## The first one to see you blows a warning, and the hooves go with it. The rest of the
## bunch bolts on the same sound.
func _deer_sound() -> void:
	if Time.get_ticks_msec() - _deer_at < 8000:
		return
	_deer_at = Time.get_ticks_msec()
	Ambience.play("wild_deer_snort", 0.5)
	get_tree().create_timer(0.5).timeout.connect(func(): Ambience.play("wild_deer_run", 0.45))


func _move(n: Node3D, target: Vector3, speed: float, dt: float) -> void:
	var d := Vector3(target.x - n.position.x, 0, target.z - n.position.z)
	var l := d.length()
	if l < 0.02:
		return
	var step := minf(l, speed * dt)
	n.position += d / l * step
	var want := atan2(-d.x, -d.z)
	n.rotation.y = lerp_angle(n.rotation.y, want, minf(1.0, dt * 4.0))


## The spring gander: walk up on the nest and he comes at you, neck out and wings
## spread, and keeps coming till you back off.
func _gander(a: Dictionary, dt: float, me: Vector3, dist: float) -> void:
	var n: Node3D = a.node
	var nest: Vector3 = a.nest
	var me_to_nest := Vector2(me.x - nest.x, me.z - nest.z).length()
	var wings := n.get_node("Wings")
	var angry := me_to_nest < 4.0 or (int(a.state) == 1 and me_to_nest < 6.5)
	a.state = 1 if angry else 0
	for wg in wings.get_children():
		(wg as Node3D).visible = angry
		(wg as Node3D).rotation.z = (sin(_t * 18.0) * 0.4 + 0.3) * (1.0 if wg.name == "W1" else -1.0)
	var neck: Node3D = n.get_node("Neck")
	var head: Node3D = n.get_node("Head")
	if angry:
		# neck low and forward, hissing
		neck.rotation.x = lerpf(neck.rotation.x, -1.1, dt * 6.0)
		head.position = head.position.lerp(Vector3(0, 0.12, -0.25), dt * 6.0)
		if dist > 0.35:
			_move(n, Vector3(me.x, 0, me.z), 1.6, dt)
	else:
		neck.rotation.x = lerpf(neck.rotation.x, -0.25, dt * 3.0)
		head.position = head.position.lerp(Vector3(0, 0.235, -0.15), dt * 3.0)
		var home: Vector3 = a.home
		_move(n, home, 0.4, dt)
	var t := Vector2i(floori(n.position.x), floori(n.position.z))
	n.position.y = 0.0 if map.is_water(t) else w.ground_h(n.position.x, n.position.z)


## Painted turtles: out on the log on warm days; slide off and hide when you come near.
func _turtle(a: Dictionary, dt: float, dist: float, hour: float) -> void:
	var n: Node3D = a.node
	var home: Vector3 = a.home
	var basking := hour > 9.0 and hour < 17.5
	if dist < 3.0 and int(a.state) == 0:
		a.state = 1
		a.t = 0.0
	match int(a.state):
		0:
			n.visible = basking
			n.position = home
		1:   # plop
			a.k = float(a.get("k", 0.0)) + dt * 2.0
			n.position.y = home.y - minf(0.15, float(a.k) * 0.15)
			if float(a.k) > 1.0:
				n.visible = false
				a.state = 2
				a.k = 0.0
				a.t = _rng.randf_range(20.0, 35.0)
		2:
			if float(a.t) <= 0.0 and dist > 5.0:
				a.state = 0


## The heron stands still, then lifts off when you get close and is gone for a while.
func _heron(a: Dictionary, dt: float, dist: float) -> void:
	var n: Node3D = a.node
	var home: Vector3 = a.home
	var wings := n.get_node("Wings")
	match int(a.state):
		0:
			n.visible = true
			n.position = home
			for wg in wings.get_children():
				(wg as Node3D).visible = false
			if dist < 3.5:
				a.state = 1
				a.k = 0.0
		1:
			a.k = float(a.get("k", 0.0)) + dt
			for wg in wings.get_children():
				(wg as Node3D).visible = true
				(wg as Node3D).rotation.z = sin(_t * 9.0) * 0.6 * signf((wg as Node3D).position.x)
			var fwd := Vector3(sin(n.rotation.y), 0, cos(n.rotation.y)) * -1.0
			n.position += (fwd * 2.2 + Vector3(0, 0.8, 0)) * dt
			if float(a.k) > 6.0:
				n.visible = false
				a.state = 2
				a.k = 0.0
				a.t = _rng.randf_range(40.0, 80.0)
		2:
			if float(a.t) <= 0.0 and dist > 6.0:
				a.state = 0


## Rabbits and squirrels sit, nibble, and bolt for cover when you come up the trail.
func _critter(a: Dictionary, dt: float, dist: float, to_me: Vector2) -> void:
	var n: Node3D = a.node
	var home: Vector3 = a.home
	match int(a.state):
		0:
			n.visible = true
			n.position.y = home.y + absf(sin(_t * 3.0 + home.x)) * 0.004
			if dist < 2.2:
				a.state = 1
				a.k = 0.0
				var away := -to_me.normalized()
				a.target = n.position + Vector3(away.x, 0, away.y) * 3.0
		1:
			a.k = float(a.get("k", 0.0)) + dt
			var target: Vector3 = a.target
			_move(n, target, 2.6 if a.kind == "rabbit" else 3.2, dt)
			n.position.y = w.ground_h(n.position.x, n.position.z) + absf(sin(float(a.k) * 14.0)) * 0.06
			if float(a.k) > 1.4:
				n.visible = false
				a.state = 2
				a.k = 0.0
				a.t = _rng.randf_range(25.0, 50.0)
		2:
			if float(a.t) <= 0.0 and Vector2(home.x - n.position.x, home.z - n.position.z).length() + dist > 6.0:
				n.position = home
				a.state = 0
