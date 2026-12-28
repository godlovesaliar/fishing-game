class_name PondContent
extends Node3D
## Turner Pond's places, from Booker's memory: the props along the trails and at the
## clearings, the two rusted jeeps (one in the woods, one on the bottom of the Swimming
## Hole where Bampy lives), the dam's spillway and sign, the vernal pools on the parking
## path (wet with frogs in spring, mud by late summer), junk to clean up, and the plants
## along the shore. Placements come from the layout's "# spot" lines (tools/gen_turner_pond.py);
## the shore plants are scattered from the tiles.

const JEEP := "res://assets/models/props/jeep_rusted.glb"
const SPILLWAY := "res://assets/models/props/spillway.glb"
const SIGN := "res://assets/models/props/caution_sign.glb"
const ALGAE := Color(0.16, 0.22, 0.11)

var w: IsoWorld
var map: LakeMap
var season := 1
var _rng := RandomNumberGenerator.new()
var _frogs: Array[Dictionary] = []
var _foam: Array[Dictionary] = []
var mat_areas: Array[Rect2] = []
var _antler: Node3D
## Shore junk by id ("lj0", "lj1"... in layout order, as HomeBase names it), so what you
## pick up can disappear.
var junk_nodes := {}

## Booker's words for the things you can pick up.
const FIND_TEXT := {"antler": "An antler from a 10 point buck. Should add it to the box in the garage..."}
var _t := 0.0


func build(world: IsoWorld) -> void:
	w = world
	map = world.map
	season = WorldClock.season
	_rng.seed = 1966
	Camp.trap_spots.clear()
	for sp in map.spots:
		await Loading.breathe()   # (a slice per frame while a load screen is up)
		var p: Vector2 = sp.pos
		var a: PackedFloat32Array = sp.args
		var kind: String = sp.kind
		match kind:
			"jeep":
				_place(jeep_model(false), p, a[0] if a.size() > 0 else 0.0, 0.0)
			"jeep_sunk":
				_place(jeep_model(true), p, a[0] if a.size() > 0 else 0.0, 0.0)
			"spillway":
				# intake (+X) faces the pond to the north, the open railing side the road (and
				# beside the road, never under it with its railings standing up through the asphalt)
				if map.path_at(p) == LakeMap.ON_ROAD:
					while map.path_at(p) == LakeMap.ON_ROAD:
						p.y -= 0.1
					p.y -= 0.7
				_place(_scene(SPILLWAY), p, PI / 2 + (a[0] if a.size() > 0 else 0.0), 0.04, true)
			"caution_sign":
				_place(_scene(SIGN), p, -PI / 2 + (a[0] if a.size() > 0 else 0.0), maxf(0.0, IsoWorld.ROAD_MIN_H - w.ground_h(p.x, p.y)), false, true)
			"vernal":
				_vernal_pool(p, a[0] if a.size() > 0 else 1.2)
			"wetland":
				# the little wetland pond: no fish, but a trap fills fast, half of it crayfish
				Camp.trap_spots.append({"center": p, "radius": (a[0] if a.size() > 0 else 2.0) + 1.5, "mult": 2.0, "crayfish": true})
			"clearing":
				_clearing(p, a[0] if a.size() > 0 else 1.5)
			"deer_point":
				_deer_point(p, a[0] if a.size() > 0 else 1.5)
			"duck_blind":
				_duck_blind(p, a[0] if a.size() > 0 else 0.0)
			"riffle":
				_riffle(p, a[0] if a.size() > 0 else 1.5)
			"wheel_stop":
				var stop := _wheel_stop()
				w.rest(stop, p, a[0] if a.size() > 0 else 0.0, Vector2(0.4, 0.05))
				add_child(stop)
			"mats":
				if a.size() >= 2:
					mat_areas.append(Rect2(p, Vector2(a[0], a[1]) - p))
			_:
				if kind.begins_with("junk_"):
					_junk(kind.substr(5), p, a[0] if a.size() > 0 else 0.0)
	await _shore_plants()
	await Loading.breathe()
	_mats()
	await Loading.breathe()
	var animals := Wildlife.new()
	LookMask.tag(animals)   # (birds and animals stay crisp in the Hybrid look)
	add_child(animals)
	animals.build(w)


## A parking spot's wheel stop in the bait shop's dirt lot: an old weathered timber.
func _wheel_stop() -> Node3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.9, 0.07, 0.12)
	mi.mesh = b
	mi.position.y = 0.035
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.36, 0.3)
	m.roughness = 1.0
	mi.material_override = m
	var n := Node3D.new()
	n.add_child(mi)
	return n


## The rusted jeep; the sunken one comes out dark and furred with algae.
static func jeep_model(sunk: bool) -> Node3D:
	if not ResourceLoader.exists(JEEP):
		return null
	var n: Node3D = (load(JEEP) as PackedScene).instantiate()
	if sunk:
		_tint(n, ALGAE, 0.5)
	return n


## Short names for junk you reel in (labels only; any lines about them are Booker's to write).
const JUNK_NAMES := {"tire": "Old tire", "boot": "Boot", "bucket": "Bucket", "bottle": "Bottle",
		"board": "Board", "cart": "Shopping cart"}


## Junk lying on the pond bottom, in map units (a tile), origin on the bottom; silted over.
static func junk_model(kind: String) -> Node3D:
	var root := Node3D.new()
	var silt := Color(0.24, 0.22, 0.16)
	var add := func(mesh: Mesh, at: Vector3, rot: Vector3, col: Color) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = at
		mi.rotation = rot
		var m := StandardMaterial3D.new()
		m.albedo_color = col.lerp(silt, 0.35)
		m.roughness = 1.0
		mi.material_override = m
		root.add_child(mi)
	match kind:
		"tire":
			var tm := TorusMesh.new()
			tm.inner_radius = 0.075
			tm.outer_radius = 0.15
			tm.rings = 14
			tm.ring_segments = 6
			add.call(tm, Vector3(0, 0.1, 0), Vector3(PI / 2 - 0.5, 0, 0), Color(0.08, 0.08, 0.08))
		"boot":
			var leg := BoxMesh.new()
			leg.size = Vector3(0.06, 0.12, 0.07)
			var foot := BoxMesh.new()
			foot.size = Vector3(0.13, 0.05, 0.065)
			add.call(leg, Vector3(-0.03, 0.06, 0), Vector3(0, 0, 0.3), Color(0.12, 0.14, 0.1))
			add.call(foot, Vector3(0.03, 0.025, 0), Vector3.ZERO, Color(0.12, 0.14, 0.1))
		"bucket":
			_bucket(root)
		"bottle":
			var bm := CylinderMesh.new()
			bm.top_radius = 0.012
			bm.bottom_radius = 0.025
			bm.height = 0.1
			bm.radial_segments = 8
			add.call(bm, Vector3(0, 0.025, 0), Vector3(0, 0, PI / 2), Color(0.25, 0.45, 0.22))
		"board":
			var pm := BoxMesh.new()
			pm.size = Vector3(0.7, 0.03, 0.1)
			add.call(pm, Vector3(0, 0.02, 0), Vector3(0, 0, 0.1), Color(0.38, 0.32, 0.24))
		"cart":
			var body := BoxMesh.new()
			body.size = Vector3(0.36, 0.18, 0.24)
			add.call(body, Vector3(0, 0.15, 0), Vector3(0.2, 0, 1.4), Color(0.55, 0.55, 0.55))
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.03
			wheel.bottom_radius = 0.03
			wheel.height = 0.02
			add.call(wheel, Vector3(0.18, 0.28, 0.1), Vector3(PI / 2, 0, 0), Color(0.1, 0.1, 0.1))
	return root


## An old plastic pail on its side, mouth open: rim, wire handle, a dark inside with muck in it.
static func _bucket(root: Node3D) -> void:
	var pail := Node3D.new()
	pail.position = Vector3(0, 0.062, 0)
	pail.rotation = Vector3(0, 0, 1.35)
	root.add_child(pail)
	var put := func(mesh: Mesh, at: Vector3, col: Color, inside := false) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = at
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 1.0
		if inside:
			m.cull_mode = BaseMaterial3D.CULL_FRONT
		mi.material_override = m
		pail.add_child(mi)
		return mi
	var wall := func(low: float, high: float, grow: float) -> CylinderMesh:   # (a band of the side, by height)
		var cm := CylinderMesh.new()
		cm.bottom_radius = lerpf(0.052, 0.07, low) + grow
		cm.top_radius = lerpf(0.052, 0.07, high) + grow
		cm.height = 0.15 * (high - low)
		cm.radial_segments = 16
		cm.rings = 0
		cm.cap_top = false
		cm.cap_bottom = low == 0.0
		return cm
	var white := Color(0.5, 0.49, 0.42)
	put.call(wall.call(0.0, 0.3, 0.0), Vector3(0, -0.0525, 0), Color(0.27, 0.27, 0.17))   # (scummed over where it sat)
	put.call(wall.call(0.3, 1.0, 0.0), Vector3(0, 0.0225, 0), white)
	put.call(wall.call(0.0, 1.0, -0.003), Vector3.ZERO, Color(0.13, 0.12, 0.09), true)
	for ring in [[0.8, 0.005], [0.97, 0.007]]:
		put.call(wall.call(ring[0] - 0.03, ring[0] + 0.03, ring[1]), Vector3(0, 0.15 * (ring[0] - 0.5), 0), white.lightened(0.12))
	# the wire handle, fallen across the mouth
	var last := Vector3.ZERO
	for i in 9:
		var a := PI * i / 8.0
		var p := Vector3(cos(a) * 0.078, 0.055 + sin(a) * 0.045, sin(a) * 0.07)
		if i > 0:
			var rod := CylinderMesh.new()
			rod.top_radius = 0.0028
			rod.bottom_radius = 0.0028
			rod.height = last.distance_to(p) * 1.1
			rod.radial_segments = 5
			rod.rings = 0
			var mi: MeshInstance3D = put.call(rod, (last + p) * 0.5, Color(0.24, 0.17, 0.11))
			mi.quaternion = Quaternion(Vector3.UP, (p - last).normalized())
		last = p


static func _tint(n: Node, col: Color, amount: float) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if m is StandardMaterial3D:
				var m2 := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
				m2.albedo_color = m2.albedo_color.lerp(col, amount).darkened(amount * 0.3)
				m2.metallic = 0.0
				mi.set_surface_override_material(i, m2)
	for c in n.get_children():
		_tint(c, col, amount)


func _scene(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	return (load(path) as PackedScene).instantiate()


## Stands a model on the ground (or the pond bottom) at a map point, turned by `yaw`.
func _place(n: Node3D, p: Vector2, yaw: float, lift: float, flat := false, occlude := false) -> void:
	if n == null:
		return
	var h := 0.0 if flat else w.ground_h(p.x, p.y)
	n.position = Vector3(p.x, h + lift, p.y)
	n.rotation.y = yaw
	add_child(n)
	if occlude and Angler.CRISP:
		w._occlude(n)


# ------------------------------------------------------------------ vernal pools

func _vernal_pool(c: Vector2, r: float) -> void:
	# spring: brim full and loud with frogs; summer: shrunk to a puddle in a ring of mud;
	# fall: half full again; winter: a skin of ice
	var fill: float = [1.0, 0.45, 0.7, 0.95][season]
	var h: float = w.pool_levels[c]
	var mud := _blob(c, r * 1.12, Color(0.33, 0.27, 0.18), h + 0.012, 11)
	mud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var water_col := Color(0.17, 0.19, 0.2) if season != 3 else Color(0.78, 0.83, 0.86)
	var pool := _blob(c, r * fill, water_col, h + 0.022, 23, season != 3)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# sedges and a few dead sticks around the rim
	var xs := []
	var cs := []
	var blade := BoxMesh.new()
	blade.size = Vector3(0.02, 0.28, 0.02)
	for k in int(14 * r):
		var ang := _rng.randf() * TAU
		var q := c + Vector2(r * _rng.randf_range(0.95, 1.25), 0).rotated(ang)
		var b := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.4))
		xs.append(Transform3D(b, Vector3(q.x, w.ground_h(q.x, q.y) + 0.12, q.y)))
		cs.append(_season_green().lightened(_rng.randf() * 0.15))
	w._multimesh(blade, xs, cs)
	if season <= 1:
		for k in (5 if season == 0 else 2):
			_frog(c, r * fill)


func _blob(c: Vector2, r: float, col: Color, y: float, seed_: int, shiny := false) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 18
	var pts: Array[Vector3] = []
	for k in n:
		var a := TAU * k / n
		var rr := r * (0.82 + 0.18 * sin(a * 3.0 + seed_) + 0.08 * cos(a * 5.0 + seed_ * 0.7))
		pts.append(Vector3(c.x + cos(a) * rr, y, c.y + sin(a) * rr))
	for k in n:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(c.x, y, c.y))
		st.add_vertex(pts[k])
		st.add_vertex(pts[(k + 1) % n])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.15 if shiny else 1.0
	m.metallic_specular = 0.8 if shiny else 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	add_child(mi)
	return mi


## A green frog on the rim that plops into the pool when you walk up, and climbs back out later.
func _frog(c: Vector2, r: float) -> void:
	var ang := _rng.randf() * TAU
	var home := c + Vector2(r * 0.98, 0).rotated(ang)
	var f := Node3D.new()
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.05
	sm.radial_segments = 8
	sm.rings = 4
	body.mesh = sm
	body.scale = Vector3(1.0, 0.8, 1.35)
	var green := Color(0.3, 0.45, 0.16).lerp(Color(0.42, 0.38, 0.18), _rng.randf())
	body.material_override = w._mat(green)
	body.position.y = 0.02
	f.add_child(body)
	for s in [-1, 1]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.01
		em.height = 0.02
		em.radial_segments = 6
		em.rings = 3
		eye.mesh = em
		eye.material_override = w._mat(Color(0.12, 0.1, 0.05))
		eye.position = Vector3(s * 0.016, 0.042, -0.03)
		f.add_child(eye)
	var y := w.ground_h(home.x, home.y)
	f.position = Vector3(home.x, y, home.y)
	f.rotation.y = -ang + PI / 2   # facing the water
	add_child(f)
	_frogs.append({"node": f, "home": f.position, "pool": Vector3(c.x, y, c.y).lerp(f.position, 0.35), "state": 0, "t": 0.0})


func _process(dt: float) -> void:
	_t += dt
	for fo in _foam:
		# flecks of foam slide down off the riffle and fade, then start over
		var k := fmod(_t * 0.25 + float(fo.ph), 1.0)
		var n: MeshInstance3D = fo.node
		n.position = (fo.a as Vector3).lerp(fo.b, k)
		n.transparency = 0.2 + 0.8 * k
	if w == null or w.ow == null:
		return
	var me := IsoWorld.to3(w.ow.player.position)
	if _antler != null and Vector2(me.x - _antler.position.x, me.z - _antler.position.z).length() < 0.45:
		# walk over the shed antler and you pick it up
		GameState.finds.append("antler")
		w.ow.toast.emit(FIND_TEXT.antler)
		_antler.queue_free()
		_antler = null
	for fr in _frogs:
		var f: Node3D = fr.node
		match int(fr.state):
			0:   # sitting; jumps in when you get close
				if Vector2(me.x - f.position.x, me.z - f.position.z).length() < 1.6:
					fr.state = 1
					fr.t = 0.0
			1:   # one hop, into the water
				fr.t += dt * 2.6
				var k := minf(1.0, float(fr.t))
				var a: Vector3 = fr.home
				var b: Vector3 = fr.pool
				f.position = a.lerp(b, k) + Vector3(0, sin(k * PI) * 0.12, 0)
				if k >= 1.0:
					f.visible = false
					fr.state = 2
					fr.t = 0.0
			2:   # under; back out once you've moved off
				fr.t += dt
				if float(fr.t) > 9.0 and Vector2(me.x - (fr.home as Vector3).x, me.z - (fr.home as Vector3).z).length() > 3.0:
					f.position = fr.home
					f.visible = true
					fr.state = 0


# ------------------------------------------------------------------ clearings and junk

## A treeless fishing spot: a flat sitting rock at the water's edge and a few tufts.
func _clearing(c: Vector2, r: float) -> void:
	var best := Vector2.INF
	for k in 16:
		var q := c + Vector2(r * 0.85, 0).rotated(TAU * k / 16.0)
		var t := Vector2i(floori(q.x), floori(q.y))
		if map.is_walkable(t) and not map.is_water(t) and w._near_water(t, 1) and (best == Vector2.INF or _rng.randf() < 0.3):
			best = q
	if best == Vector2.INF:
		return
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.22
	sm.height = 0.2
	sm.radial_segments = 7
	sm.rings = 3
	rock.mesh = sm
	rock.scale = Vector3(1.3, 0.55, 1.0)
	rock.material_override = w._mat(SeasonLook.snowed(w.pal, Color(0.5, 0.49, 0.46), 0.4))
	rock.position = Vector3(best.x, w.ground_h(best.x, best.y) + 0.03, best.y)
	rock.rotation.y = _rng.randf() * TAU
	add_child(rock)


func _junk(kind: String, p: Vector2, yaw: float) -> void:
	var root := Node3D.new()
	w.rest(root, p, yaw, Vector2(0.2, 0.15))
	add_child(root)
	root.set_meta("junk", kind)
	junk_nodes["lj%d" % junk_nodes.size()] = root
	match kind:
		"tire":
			var tm := TorusMesh.new()
			tm.inner_radius = 0.075
			tm.outer_radius = 0.15
			tm.rings = 14
			tm.ring_segments = 6
			var tire := MeshInstance3D.new()
			tire.mesh = tm
			tire.material_override = w._mat(Color(0.08, 0.08, 0.08))
			if _rng.randf() < 0.5:
				tire.position.y = 0.02   # lying flat in the leaves
			else:
				tire.rotation = Vector3(PI / 2 - 0.35, 0, 0)   # leaning, half sunk in the dirt
				tire.position.y = 0.09
			root.add_child(tire)
		"bottles":
			for k in 3:
				var c: Color = [Color(0.2, 0.4, 0.18), Color(0.35, 0.2, 0.08), Color(0.7, 0.75, 0.72)][k]
				_stick(root, Vector3(_rng.randf_range(-0.12, 0.12), 0.016, _rng.randf_range(-0.12, 0.12)), 0.016, 0.075, c)
		"cans":
			for k in 4:
				var c2: Color = [Color(0.65, 0.12, 0.1), Color(0.7, 0.7, 0.72), Color(0.15, 0.25, 0.55), Color(0.65, 0.12, 0.1)][k]
				_stick(root, Vector3(_rng.randf_range(-0.15, 0.15), 0.014, _rng.randf_range(-0.15, 0.15)), 0.014, 0.045, c2)
		"bag":
			var bag := MeshInstance3D.new()
			var bm := SphereMesh.new()
			bm.radius = 0.1
			bm.height = 0.14
			bm.radial_segments = 8
			bm.rings = 4
			bag.mesh = bm
			bag.scale = Vector3(1.2, 0.7, 1.0)
			var m := w._mat(Color(0.06, 0.06, 0.07), 0.25)
			bag.material_override = m
			bag.position.y = 0.05
			root.add_child(bag)
		"scrap":
			for k in 3:
				var plank := MeshInstance3D.new()
				var pm := BoxMesh.new()
				pm.size = Vector3(_rng.randf_range(0.4, 0.7), 0.025, 0.08)
				plank.mesh = pm
				plank.material_override = w._mat(Color(0.42, 0.36, 0.28).lerp(Color(0.5, 0.5, 0.47), _rng.randf()))
				plank.position = Vector3(_rng.randf_range(-0.1, 0.1), 0.02 + k * 0.025, _rng.randf_range(-0.1, 0.1))
				plank.rotation = Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf() * PI, 0)
				root.add_child(plank)


## A small cylinder lying on its side (a bottle or a can).
func _stick(parent: Node3D, at: Vector3, r: float, length: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.6 if length > 0.06 else r
	cm.bottom_radius = r
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = w._mat(col, 0.35)
	mi.position = at
	mi.rotation = Vector3(PI / 2, _rng.randf() * TAU, 0)
	parent.add_child(mi)


# ------------------------------------------------------------------ shore plants

func _season_green() -> Color:
	return [Color(0.42, 0.58, 0.22), Color(0.33, 0.5, 0.2), Color(0.6, 0.45, 0.2), Color(0.5, 0.42, 0.3)][season]


## Cattails and pickerelweed in the shallows at the bank, ferns and skunk cabbage on the
## wet ground by the water. Winter leaves only the brown cattail stalks.
## Another lake's shore plants, ahead of time (IsoWorld.prefetch): into Loading.cache.
func prefetch(world: IsoWorld) -> void:
	w = world
	map = world.map
	season = WorldClock.season
	await _shore_plants()


func _shore_plants() -> void:
	var stalk := BoxMesh.new()
	stalk.size = Vector3(0.022, 0.6, 0.022)
	var head := CylinderMesh.new()
	head.top_radius = 0.022
	head.bottom_radius = 0.022
	head.height = 0.11
	head.radial_segments = 6
	head.rings = 1
	var spike := CylinderMesh.new()
	spike.top_radius = 0.008
	spike.bottom_radius = 0.02
	spike.height = 0.12
	spike.radial_segments = 5
	spike.rings = 1
	var leaf := SphereMesh.new()
	leaf.radius = 0.06
	leaf.height = 0.03
	leaf.radial_segments = 6
	leaf.rings = 2
	var fern := _fern_mesh()
	var xs := []
	var cs := []
	var xh := []
	var ch := []
	var xk := []
	var ck := []
	var xl := []
	var cl := []
	var xf := []
	var cf := []
	var stalk_col: Color = [Color(0.4, 0.55, 0.25), Color(0.3, 0.46, 0.2), Color(0.62, 0.52, 0.3), Color(0.55, 0.47, 0.33)][season]
	# the same lake in the same season again: where every plant stood last time (Loading.cache)
	var key := "%s:%d" % [w._map_key, season]
	var kept: Dictionary = Loading.kept("shore:" + w._map_id())
	if kept.get("key", "") == key:
		var a: Array = kept.a
		xs = a[0]; cs = a[1]; xh = a[2]; ch = a[3]; xk = a[4]; ck = a[5]; xl = a[6]; cl = a[7]; xf = a[8]; cf = a[9]
	else:
		# (rolled on their own, so they only hang on the map and the season: then they can
		# be worked out ahead of time, IsoWorld.prefetch)
		var rng_was := _rng
		_rng = RandomNumberGenerator.new()
		_rng.seed = 1967
		await _plant_shore(stalk_col, xs, cs, xh, ch, xk, ck, xl, cl, xf, cf)
		_rng = rng_was
		Loading.keep_put("shore:" + w._map_id(), {"key": key,
				"a": [xs, cs, xh, ch, xk, ck, xl, cl, xf, cf].duplicate(true)})
	for pair in [[stalk, xs, cs], [head, xh, ch], [spike, xk, ck], [leaf, xl, cl], [fern, xf, cf]]:
		if not (pair[1] as Array).is_empty():
			w._multimesh(pair[0], pair[1], pair[2])


func _plant_shore(stalk_col: Color, xs: Array, cs: Array, xh: Array, ch: Array, xk: Array, ck: Array,
		xl: Array, cl: Array, xf: Array, cf: Array) -> void:
	for y in map.height:
		if y % Loading.every(16) == 0:
			await Loading.breathe()
		for x in map.width:
			if x % Loading.every(1 << 20, 128) == 127:
				await Loading.breathe()
			var t := Vector2i(x, y)
			var c := map.char_at(t)
			if map.is_water(t):
				if not w._shoreline(t) or map.depth_at_tile(t) > 1.5:
					continue
				var cv := map.cover_at_tile(t)
				var roll := _rng.randf()
				if (cv == "weeds" and roll < 0.35) or (w._near_cover(t, "lily") and roll < 0.08) or (_near_char(t, "M") and roll < 0.5):
					# a stand of cattails
					for k in _rng.randi_range(4, 8):
						var p := Vector3(x + _rng.randf(), 0, y + _rng.randf())
						var hgt := _rng.randf_range(0.8, 1.15)
						var b := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.18)).scaled(Vector3(1, hgt, 1))
						var base := Vector3(p.x, -0.02, p.z)
						xs.append(Transform3D(b, base + b.y * 0.3))
						cs.append(stalk_col.lightened(_rng.randf() * 0.1))
						if season != 0 and _rng.randf() < 0.7:
							xh.append(Transform3D(b.orthonormalized(), base + b.y * 0.52))
							ch.append(Color(0.33, 0.21, 0.12) if season != 3 else Color(0.5, 0.42, 0.33))
				elif (cv == "lily" or cv == "") and roll < 0.12 and season < 3:
					# pickerelweed: a clump of leaves standing out of the water, purple spikes in summer
					for k in 5:
						var p2 := Vector3(x + 0.5 + _rng.randf_range(-0.35, 0.35), 0.1 + _rng.randf() * 0.08, y + 0.5 + _rng.randf_range(-0.35, 0.35))
						var b2 := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), 1.2).scaled(Vector3(1, 1, 1.6))
						xl.append(Transform3D(b2, p2))
						cl.append(_season_green())
					if season == 1:
						for k in 2:
							xk.append(Transform3D(Basis.IDENTITY, Vector3(x + 0.5 + _rng.randf_range(-0.25, 0.25), 0.22, y + 0.5 + _rng.randf_range(-0.25, 0.25))))
							ck.append(Color(0.45, 0.3, 0.65))
				continue
			if season == 3 or not map.is_walkable(t) or c in ["p", "=", "Z", "U", "s", "K", "u", "^", "X"]:
				continue
			if not w._near_water(t, 2):
				continue
			var r := _rng.randf()
			if (c == "T" or c == "." or c == ",") and r < 0.22:
				for k in _rng.randi_range(1, 3):
					var p3 := Vector3(x + _rng.randf(), 0, y + _rng.randf())
					p3.y = w.ground_h(p3.x, p3.z)
					var s := _rng.randf_range(0.7, 1.2)
					xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p3))
					cf.append(_season_green().darkened(_rng.randf() * 0.15))
			elif (c == "C" or c == "M") and r < 0.12 and season <= 1:
				# skunk cabbage: broad leaves low in the wet swamp
				for k in 4:
					var p4 := Vector3(x + 0.5 + _rng.randf_range(-0.3, 0.3), 0, y + 0.5 + _rng.randf_range(-0.3, 0.3))
					p4.y = w.ground_h(p4.x, p4.z) + 0.05
					var b4 := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, 0.9).scaled(Vector3(1.4, 1, 2.0))
					xl.append(Transform3D(b4, p4))
					cl.append(Color(0.3, 0.48, 0.18).lightened(_rng.randf() * 0.1))


func _near_char(t: Vector2i, ch: String) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if map.char_at(t + d) == ch:
			return true
	return false


## A low fern: seven fronds arching out from the middle.
func _fern_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 7:
		var a := TAU * k / 7.0 + 0.3
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x) * 0.04
		var mid := d * 0.14 + Vector3(0, 0.12, 0)
		var tip := d * 0.3 + Vector3(0, 0.05, 0)
		for v in [Vector3.ZERO, mid + side, mid - side, mid + side, tip, mid - side]:
			st.set_color(Color.WHITE)
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# ------------------------------------------------------------------ the east side

## The hidden end of the deer trail: a sandy point on the bog bay, a log to sit on, and
## a shed antler in the ferns for whoever finds it.
func _deer_point(c: Vector2, r: float) -> void:
	var log_ := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.07
	cm.height = 0.9
	cm.radial_segments = 7
	log_.mesh = cm
	log_.material_override = w._mat(SeasonLook.snowed(w.pal, Color(0.36, 0.3, 0.22), 0.5))
	var lp := c + Vector2(-r * 0.45, -r * 0.35)
	log_.position.y = 0.06
	log_.rotation.z = PI / 2
	var lie := Node3D.new()
	w.rest(lie, lp, 0.6, Vector2(0.4, 0.06))
	lie.add_child(log_)
	add_child(lie)
	if GameState.finds.has("antler"):
		return   # already picked up
	var antler := Node3D.new()
	antler.set_meta("find", "antler")
	_antler = antler
	var bone := Color(0.78, 0.72, 0.6)
	var beam := c + Vector2(r * 0.3, -r * 0.5)
	antler.position = Vector3(beam.x, w.ground_h(beam.x, beam.y) + 0.015, beam.y)
	antler.rotation.y = 0.8
	add_child(antler)
	var prev := Vector3.ZERO
	for k in range(1, 6):
		# the main beam curves round; a tine stands up off each joint (one side of a 10 point rack)
		var a := 0.42 * k
		var q := Vector3(sin(a) * 0.12, 0.0, -cos(a) * 0.12 + 0.12)
		var seg := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.006
		sm.bottom_radius = 0.008
		sm.height = prev.distance_to(q) + 0.01
		sm.radial_segments = 5
		sm.rings = 1
		seg.mesh = sm
		seg.material_override = w._mat(bone)
		seg.transform = Transform3D(Basis.looking_at((q - prev).normalized(), Vector3.UP) * Basis(Vector3.RIGHT, PI / 2), (prev + q) * 0.5)
		antler.add_child(seg)
		if k < 5:
			var tine := MeshInstance3D.new()
			var tm := CylinderMesh.new()
			tm.top_radius = 0.002
			tm.bottom_radius = 0.006
			tm.height = 0.045 if k == 1 else 0.065
			tm.radial_segments = 5
			tine.mesh = tm
			tine.material_override = w._mat(bone)
			tine.position = q + Vector3(0, tm.height * 0.5, 0)
			tine.rotation.z = 0.3
			antler.add_child(tine)
		prev = q


## An old plywood duck blind on posts out on the bog mats, brush tucked round it.
func _duck_blind(p: Vector2, yaw: float) -> void:
	var root := Node3D.new()
	root.position = Vector3(p.x, 0.0, p.y)
	root.rotation.y = yaw
	add_child(root)
	var ply := SeasonLook.snowed(w.pal, Color(0.42, 0.36, 0.26), 0.3)
	var post := Color(0.3, 0.25, 0.19)
	for sx in [-0.45, 0.45]:
		for sz in [-0.26, 0.26]:
			var pm := BoxMesh.new()
			pm.size = Vector3(0.05, 0.75, 0.05)
			var mi := MeshInstance3D.new()
			mi.mesh = pm
			mi.material_override = w._mat(post)
			mi.position = Vector3(sx, 0.2, sz)
			root.add_child(mi)
	var floor_ := BoxMesh.new()
	floor_.size = Vector3(1.0, 0.04, 0.6)
	var fl := MeshInstance3D.new()
	fl.mesh = floor_
	fl.material_override = w._mat(ply.darkened(0.15))
	fl.position = Vector3(0, 0.1, 0)
	root.add_child(fl)
	# three walls; the side facing the open bay is left low for shooting over
	for wall in [[Vector3(0, 0.33, 0.29), Vector3(1.0, 0.42, 0.03)], [Vector3(-0.49, 0.33, 0), Vector3(0.03, 0.42, 0.6)],
			[Vector3(0.49, 0.33, 0), Vector3(0.03, 0.42, 0.6)], [Vector3(0, 0.22, -0.29), Vector3(1.0, 0.2, 0.03)]]:
		var bm := BoxMesh.new()
		bm.size = wall[1]
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = w._mat(ply.lerp(Color(0.3, 0.3, 0.24), _rng.randf() * 0.3))
		mi.position = wall[0]
		root.add_child(mi)
	# dry brush stuck in round the top
	var straw: Color = [Color(0.6, 0.55, 0.36), Color(0.55, 0.5, 0.32), Color(0.62, 0.5, 0.3), Color(0.6, 0.55, 0.45)][season]
	for k in 40:
		var side := _rng.randi() % 4
		var u := _rng.randf_range(-0.5, 0.5)
		var at: Vector3 = [Vector3(u, 0.5, 0.31), Vector3(-0.51, 0.5, u * 0.6), Vector3(0.51, 0.5, u * 0.6), Vector3(u, 0.34, -0.31)][side]
		var bm := BoxMesh.new()
		bm.size = Vector3(0.012, _rng.randf_range(0.2, 0.36), 0.012)
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = w._mat(straw.darkened(_rng.randf() * 0.2))
		mi.position = at
		mi.rotation = Vector3(_rng.randf_range(-0.4, 0.4), 0, _rng.randf_range(-0.4, 0.4))
		root.add_child(mi)


## Where the river comes in: stones breaking the surface, foam sliding off them. Baitfish
## gather in moving water, so a minnow trap set here fills faster.
func _riffle(c: Vector2, r: float) -> void:
	Camp.trap_spots.append({"center": c, "radius": r + 1.5, "mult": 1.8, "riffle": true})
	var stone := w._mat(SeasonLook.snowed(w.pal, Color(0.44, 0.43, 0.4), 0.5))
	var wet_stone := w._mat(Color(0.3, 0.3, 0.27))
	for k in 14:
		var q := c + Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r) * 1.4)
		var t := Vector2i(floori(q.x), floori(q.y))
		var water := map.is_water(t)
		var sm := SphereMesh.new()
		sm.radius = _rng.randf_range(0.07, 0.16)
		sm.height = sm.radius * 1.3
		sm.radial_segments = 7
		sm.rings = 3
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = wet_stone if water else stone
		mi.scale = Vector3(1.3, 0.7, 1.0)
		mi.position = Vector3(q.x, (0.0 if water else w.ground_h(q.x, q.y)) + sm.radius * 0.15, q.y)
		mi.rotation.y = _rng.randf() * TAU
		add_child(mi)
		if water and season != 3:
			for f in 2:
				var foam := MeshInstance3D.new()
				var fm := CylinderMesh.new()
				fm.top_radius = _rng.randf_range(0.03, 0.06)
				fm.bottom_radius = fm.top_radius
				fm.height = 0.004
				fm.radial_segments = 6
				foam.mesh = fm
				var m := StandardMaterial3D.new()
				m.albedo_color = Color(0.92, 0.92, 0.88)
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				foam.material_override = m
				add_child(foam)
				var a := Vector3(q.x, 0.012, q.y + 0.1)
				_foam.append({"node": foam, "a": a, "b": a + Vector3(_rng.randf_range(-0.2, 0.2), 0, 0.9), "ph": _rng.randf()})


## Big mats of emergent plants (sedge, water willow, pickerelweed) grown out over the
## shallows, like the Google Earth views of the bog bay and the north arm. They grow over
## lily and weed water away from open water, in patches; boats still push through them.
func _mats() -> void:
	if mat_areas.is_empty():
		return
	var noise := FastNoiseLite.new()
	noise.seed = 1949
	noise.frequency = 0.09
	var pad := CylinderMesh.new()
	pad.top_radius = 0.7
	pad.bottom_radius = 0.76
	pad.height = 0.03
	pad.radial_segments = 11
	pad.rings = 1
	var tuft := _tuft_mesh()
	var xp := []
	var cp := []
	var xt := []
	var ct := []
	var base: Color = [Color(0.4, 0.5, 0.22), Color(0.36, 0.47, 0.2), Color(0.6, 0.48, 0.24), Color(0.56, 0.5, 0.38)][season]
	var tall: float = [0.8, 1.0, 0.9, 0.55][season]
	for area in mat_areas:
		for y in range(int(area.position.y), int(area.end.y)):
			for x in range(int(area.position.x), int(area.end.x)):
				var t := Vector2i(x, y)
				if not map.is_water(t) or map.depth_at_tile(t) > 1.9:
					continue
				var cv := map.cover_at_tile(t)
				if cv != "lily" and cv != "weeds":
					continue
				var open := 0
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var c2 := map.cover_at_tile(t + Vector2i(dx, dy))
						if map.is_water(t + Vector2i(dx, dy)) and c2 != "lily" and c2 != "weeds":
							open += 1
				if open > 3 or noise.get_noise_2d(x, y) < -0.3:
					continue
				var col := base.lerp(Color(0.5, 0.45, 0.26), _rng.randf() * 0.3).lerp(Color(0.3, 0.45, 0.2), maxf(0.0, noise.get_noise_2d(x * 3.0, y * 3.0)))
				xp.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(1.0, 1.0, _rng.randf_range(0.8, 1.2))),
						Vector3(x + 0.5 + _rng.randf_range(-0.15, 0.15), 0.05, y + 0.5 + _rng.randf_range(-0.15, 0.15))))   # above the wave crests
				cp.append(col.darkened(0.3))
				for k in _rng.randi_range(10, 15):
					var s: float = _rng.randf_range(0.7, 1.2) * tall
					xt.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)),
							Vector3(x + _rng.randf(), 0.01, y + _rng.randf())))
					ct.append(col.lightened(_rng.randf() * 0.12))
	if not xp.is_empty():
		w._multimesh(pad, xp, cp)
		w._multimesh(tuft, xt, ct)


## A clump of grass blades: thin leaning triangles fanned round a point.
func _tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 6:
		var a := TAU * k / 6.0 + 0.4
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x) * 0.035
		var tip := d * 0.12 + Vector3(0, 0.24 + 0.06 * (k % 2), 0)
		for v in [-side, side, tip, side, -side, tip]:
			st.set_color(Color.WHITE)
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()
