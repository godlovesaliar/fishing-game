class_name ItemView
extends TextureRect
## A small live 3D picture of an item (lure, bait, fish, rod, reel, line, gear, food)
## for the menus. Uses the built model at assets/models/items/<category>/<id>.glb when
## there is one, otherwise a simple stand-in made of primitives. Frames the model by its
## bounds; `spin` turns it slowly (for the selected card).

const MODEL_DIR := "res://assets/models/items/"

var spin := false
var _vp: SubViewport
var _pivot: Node3D
var _cam: Camera3D


## `res` is the item's data resource (LureData, FishSpecies, RodData...). `model`
## names another model in the same category to show instead (a legend fish).
static func make(res: Resource, px_size: Vector2, model := "") -> ItemView:
	var v := ItemView.new()
	v.custom_minimum_size = px_size
	v.size = px_size
	v._build(res, model)
	return v


func _build(res: Resource, model_id := "") -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	_vp = SubViewport.new()
	_vp.size = Vector2i(custom_minimum_size * 3.0)   # rendered at screen resolution, not canvas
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
	env.environment.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.environment.ambient_light_energy = 0.7
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	_vp.add_child(sun)
	_pivot = Node3D.new()
	_vp.add_child(_pivot)
	var model := ItemView.model_for(res, model_id)
	_pivot.add_child(model)
	# centre on the model's bounds, viewed from the side and a little above
	var box := _bounds(model)
	model.position = -box.get_center()
	_pivot.rotation.y = -0.35
	if res is LineData:
		_pivot.rotation = Vector3(0.0, -1.0, 0.0)   # spools: show the side, not the end
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var aspect := custom_minimum_size.x / maxf(1.0, custom_minimum_size.y)
	_cam.size = maxf(longest / aspect, box.size.y) * 1.25
	_cam.near = 0.001
	_cam.far = longest * 10.0
	_cam.transform = Transform3D(Basis.IDENTITY, Vector3(0, longest * 0.6, longest * 2.0)).looking_at(Vector3.ZERO)
	_vp.add_child(_cam)


func _process(dt: float) -> void:
	if spin and _pivot:
		_pivot.rotation.y += dt * 1.2


static func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var t := n.global_transform.affine_inverse() * m.global_transform if m.is_inside_tree() else _rel(n, m)
		var b := t * m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		box = AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	return box


## Transform of `m` relative to ancestor `n`, without being in the tree.
static func _rel(n: Node3D, m: Node3D) -> Transform3D:
	var t := m.transform
	var p := m.get_parent()
	while p and p != n:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


# ------------------------------------------------------------ models

static func model_for(res: Resource, model_id := "") -> Node3D:
	if res is RodData and res.rod_type == "spincast":
		# the princess rod has no model file: the same rod as in hand, laid along +X
		var holder := Node3D.new()
		var fr := FishingRod.make(res, load("res://data/reels/push_button.tres"), load("res://data/lines/mono_4.tres"))
		fr.transform = Transform3D(Basis(Vector3(0, 0, 1), -PI / 2.0), Vector3(-(fr.butt + fr.length / 2.0), 0, 0))
		holder.add_child(fr)
		return holder
	if res is ReelData and res.reel_type == "spincast":
		return SpincastReel.make()
	if res is ReelData:
		# the same reel as on the rod and in the fight, with its spool full
		var path := ReelView.MODEL_DIR + String(res.id) + ".glb"
		if ResourceLoader.exists(path):
			var reel := (load(path) as PackedScene).instantiate() as Node3D
			var line := reel.find_child("Line", true, false) as Node3D
			if line:
				var spin: bool = res.reel_type == "spinning"
				var r := ReelView.SPIN_LIP if spin else ReelView.CAST_LIP
				line.scale = Vector3(1, r, r) if spin else Vector3(r, r, 1)
			return reel
	var cat := _category(res)
	var id := res.resource_path.get_file().get_basename()
	if model_id != "" and ResourceLoader.exists(MODEL_DIR + cat + "/" + model_id + ".glb"):
		id = model_id
	for path in [MODEL_DIR + cat + "/" + id + ".glb", MODEL_DIR + cat + "/" + _shared_model(cat) + ".glb"]:
		if path.ends_with("/.glb") or not ResourceLoader.exists(path):
			continue
		var scn := load(path) as PackedScene
		if scn:
			var n := scn.instantiate() as Node3D
			if res is LineData:
				_tint(n, _line_color(res))
			elif res is FoodData and id == "sandwich":   # (the bait shop's, in plastic wrap)
				var b := _bounds(n)
				n.add_child(CoffeeKit.wrap(b.size, b.get_center()))
			return n
	return _stand_in(res)


static func _category(res: Resource) -> String:
	if res is LureData: return "lures"
	if res is FishSpecies: return "species"
	if res is RodData: return "rods"
	if res is ReelData: return "reels"
	if res is LineData: return "lines"
	if res is GearData: return "gear"
	if res is FoodData: return "food"
	return "misc"


## Categories where one model stands for every item.
static func _shared_model(cat: String) -> String:
	return "spool" if cat == "lines" else ""


static func _tint(n: Node, col: Color) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		(mi as MeshInstance3D).material_override = m


static func _line_color(ln: LineData) -> Color:
	match ln.line_type:
		"braid": return Color(0.3, 0.5, 0.3)
		"fluorocarbon": return Color(0.75, 0.85, 0.9)
	return Color(0.85, 0.85, 0.75)


static func _mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


static func _add(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, scl := Vector3.ONE, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(col)
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _sph(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m


static func _box(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = s
	return m


static func _cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = 16
	return m


## Simple stand-ins until the built models arrive.
static func _stand_in(res: Resource) -> Node3D:
	var n := Node3D.new()
	if res is LureData:
		_lure(n, res)
	elif res is FishSpecies:
		_fish(n, res)
	elif res is RodData:
		var dark := Color(0.15, 0.15, 0.17) if res.rod_type == "baitcaster" else Color(0.35, 0.22, 0.15)
		_add(n, _cyl(0.006, 0.018, 2.0), Vector3.ZERO, dark, Vector3.ONE, Vector3(0, 0, PI / 2))
		_add(n, _cyl(0.03, 0.03, 0.45), Vector3(-0.75, 0, 0), Color(0.55, 0.42, 0.3), Vector3.ONE, Vector3(0, 0, PI / 2))
		_reel(n, res.rod_type, Vector3(-0.45, -0.06, 0), 0.6)
	elif res is ReelData:
		_reel(n, res.reel_type, Vector3.ZERO, 1.0)
	elif res is LineData:
		_add(n, _cyl(0.5, 0.5, 0.5), Vector3.ZERO, _line_color(res), Vector3.ONE, Vector3(PI / 2, 0, 0))
		_add(n, _cyl(0.6, 0.6, 0.06), Vector3(0, 0, 0.28), Color(0.25, 0.3, 0.4), Vector3.ONE, Vector3(PI / 2, 0, 0))
		_add(n, _cyl(0.6, 0.6, 0.06), Vector3(0, 0, -0.28), Color(0.25, 0.3, 0.4), Vector3.ONE, Vector3(PI / 2, 0, 0))
	elif res is GearData:
		_gear(n, res)
	elif res is FoodData:
		_food(n, res)
	else:
		_add(n, _box(Vector3.ONE * 0.5), Vector3.ZERO, Color.GRAY)
	return n


static func _reel(n: Node3D, kind: String, at: Vector3, s: float) -> void:
	if kind == "baitcaster":
		_add(n, _cyl(0.08 * s, 0.08 * s, 0.14 * s), at, Color(0.2, 0.22, 0.25), Vector3.ONE, Vector3(PI / 2, 0, 0))
		_add(n, _box(Vector3(0.04, 0.12, 0.02) * s), at + Vector3(0, 0, 0.1 * s), Color(0.6, 0.6, 0.62))
	else:
		_add(n, _cyl(0.07 * s, 0.07 * s, 0.1 * s), at + Vector3(0, -0.1 * s, 0), Color(0.3, 0.32, 0.35), Vector3.ONE, Vector3(0, 0, PI / 2))
		_add(n, _box(Vector3(0.02, 0.1, 0.02) * s), at + Vector3(0, -0.03 * s, 0), Color(0.25, 0.25, 0.28))
		_add(n, _box(Vector3(0.02, 0.1, 0.02) * s), at + Vector3(0, -0.12 * s, 0.09 * s), Color(0.6, 0.6, 0.62))


static func _lure(n: Node3D, l: LureData) -> void:
	var a := l.color_a
	var b := l.color_b
	var id := String(l.id)
	if id.contains("crawler") or id == "texas_worm" or id == "stick_worm":
		for k in 9:
			_add(n, _sph(0.06), Vector3(k * 0.09 - 0.36, sin(k * 0.8) * 0.06, 0), a)
		return
	if id == "bread":   # a sliced loaf in its bag
		n.add_child(BreadLoaf.make())
		return
	if id == "shiners" or id == "mumpers":
		_add(n, _sph(0.2), Vector3.ZERO, a, Vector3(1.8, 0.6, 0.45))
		_add(n, _cyl(0.0, 0.12, 0.18), Vector3(-0.38, 0, 0), b, Vector3(1, 1, 0.3), Vector3(0, 0, PI / 2))
		_add(n, _sph(0.03), Vector3(0.26, 0.03, 0.08), Color.BLACK)
		return
	match l.action:
		"flutter":
			_add(n, _sph(0.2), Vector3.ZERO, a, Vector3(1.6, 0.3, 0.8))
			_add(n, _box(Vector3(0.05, 0.05, 0.05)), Vector3(0.3, 0, 0), b)
		"walk":
			_add(n, _sph(0.2), Vector3.ZERO, a, Vector3(1.8, 0.9, 0.9))
			_add(n, _cyl(0.17, 0.17, 0.04), Vector3(0.34, 0, 0), b.darkened(0.3), Vector3.ONE, Vector3(0, 0, PI / 2))
		"hop":
			_add(n, _sph(0.1), Vector3(0.2, 0, 0), b)
			for k in 7:
				_add(n, _box(Vector3(0.35, 0.015, 0.015)), Vector3(-0.08, (k - 3) * 0.02, 0), a, Vector3.ONE, Vector3(0, 0, (k - 3) * 0.08))
		"swim":
			_add(n, _sph(0.16), Vector3.ZERO, a, Vector3(2.0, 0.7, 0.5))
			_add(n, _box(Vector3(0.02, 0.2, 0.15)), Vector3(-0.36, 0, 0), b)
		_:
			_add(n, _sph(0.2), Vector3.ZERO, a, Vector3(1.7, 0.9, 0.7))
			_add(n, _box(Vector3(0.18, 0.02, 0.14)), Vector3(0.36, -0.08, 0), Color(0.85, 0.9, 0.95), Vector3.ONE, Vector3(0, 0, -0.4))
			_add(n, _sph(0.04), Vector3(0.24, 0.06, 0.12), Color.WHITE)
			_add(n, _sph(0.04), Vector3(0.24, 0.06, -0.12), Color.WHITE)
	# a treble hook under the belly
	_add(n, _box(Vector3(0.01, 0.12, 0.01)), Vector3(0.0, -0.22, 0), Color(0.6, 0.6, 0.62))


static func _fish(n: Node3D, sp: FishSpecies) -> void:
	var cols: Array = IsoSlice.FISH_COLORS.get(String(sp.id), [Color(0.45, 0.48, 0.4), Color(0.8, 0.8, 0.72), Color(0.2, 0.2, 0.18)])
	var length := 1.0
	var depth := 0.34 if String(sp.id) != "chain_pickerel" else 0.2
	if String(sp.id) in ["banded_sunfish", "black_crappie"]:
		depth = 0.5
	_add(n, _sph(0.5), Vector3.ZERO, cols[0], Vector3(length * 0.82, depth, depth * 0.5))
	_add(n, _sph(0.5), Vector3(0, -depth * 0.18, 0), cols[1], Vector3(length * 0.7, depth * 0.65, depth * 0.46))
	for k in 4:
		_add(n, _box(Vector3(0.04, depth * 0.55, depth * 0.5)), Vector3((k - 1.5) * 0.14, depth * 0.05, 0), cols[2])
	_add(n, _cyl(0.0, depth * 0.45, length * 0.28), Vector3(-length * 0.5, 0, 0), cols[0].darkened(0.1), Vector3(1, 1, 0.25), Vector3(0, 0, -PI / 2))
	_add(n, _cyl(0.0, length * 0.2, depth * 0.45), Vector3(0, depth * 0.45, 0), cols[0].darkened(0.15), Vector3(1, 1, 0.15))
	_add(n, _sph(depth * 0.09), Vector3(length * 0.32, depth * 0.1, depth * 0.25), Color(0.08, 0.08, 0.07))


static func _gear(n: Node3D, g: GearData) -> void:
	match String(g.id):
		"firestarter":   # a paper-wrapped log, its label band round the middle
			_add(n, _cyl(0.16, 0.16, 0.8), Vector3.ZERO, Color(0.55, 0.38, 0.22), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _cyl(0.165, 0.165, 0.34), Vector3.ZERO, Color(0.85, 0.3, 0.15), Vector3.ONE, Vector3(0, 0, PI / 2))
		"tent":
			var pm := PrismMesh.new()
			pm.size = Vector3(1.0, 0.7, 1.2)
			_add(n, pm, Vector3.ZERO, Color(0.24, 0.4, 0.28), Vector3.ONE, Vector3(0, PI / 2, 0))
		"sleeping_bag":
			_add(n, _cyl(0.25, 0.25, 0.9), Vector3.ZERO, Color(0.3, 0.4, 0.6), Vector3.ONE, Vector3(0, 0, PI / 2))
		"nails":   # a paper box of them, a few spilled
			_add(n, _box(Vector3(0.5, 0.36, 0.34)), Vector3(0, 0.02, 0), Color(0.72, 0.6, 0.42))
			_add(n, _box(Vector3(0.51, 0.16, 0.35)), Vector3(0, 0.0, 0), Color(0.62, 0.2, 0.15))
			for i in 4:
				_add(n, _cyl(0.012, 0.008, 0.2), Vector3(-0.18 + i * 0.12, -0.14, 0.27 + (i % 2) * 0.05), Color(0.55, 0.56, 0.58), Vector3.ONE, Vector3(0, i * 0.7, PI / 2))
		"tar_paper":   # a black roll, its end hanging loose
			_add(n, _cyl(0.17, 0.17, 0.95), Vector3.ZERO, Color(0.14, 0.14, 0.15), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _cyl(0.05, 0.05, 0.96), Vector3.ZERO, Color(0.6, 0.47, 0.32), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _box(Vector3(0.95, 0.02, 0.24)), Vector3(0, -0.165, 0.12), Color(0.17, 0.17, 0.18))
			_add(n, _cyl(0.174, 0.174, 0.14), Vector3.ZERO, Color(0.86, 0.8, 0.66), Vector3.ONE, Vector3(0, 0, PI / 2))
		"door":   # planks and two battens
			for i in 4:
				_add(n, _box(Vector3(0.125, 1.0, 0.04)), Vector3(-0.195 + i * 0.13, 0, 0), Color(0.62, 0.47, 0.31).darkened(0.07 * (i % 2)))
			for y in [-0.32, 0.32]:
				_add(n, _box(Vector3(0.5, 0.08, 0.03)), Vector3(0, y, 0.03), Color(0.5, 0.37, 0.24))
			_add(n, _box(Vector3(0.03, 0.12, 0.05)), Vector3(0.19, 0.0, 0.04), Color(0.18, 0.18, 0.19))
		"rug":   # rolled, tied with twine
			_add(n, _cyl(0.18, 0.18, 0.9), Vector3.ZERO, Color(0.55, 0.24, 0.2), Vector3.ONE, Vector3(0, 0, PI / 2))
			for x in [-0.36, -0.12, 0.12, 0.36]:
				_add(n, _cyl(0.184, 0.184, 0.07), Vector3(x, 0, 0), Color(0.82, 0.72, 0.52), Vector3.ONE, Vector3(0, 0, PI / 2))
		"seine":
			n.add_child(BaitGear.seine_rolled())
		"minnow_trap":
			n.add_child(BaitGear.minnow_trap())
		"coffee_pot":
			n.add_child(CoffeeKit.pot())
		"coffee_grounds":
			n.add_child(CoffeeKit.grounds())
		"cooler":
			_add(n, _box(Vector3(0.9, 0.5, 0.5)), Vector3.ZERO, Color(0.8, 0.25, 0.2))
			_add(n, _box(Vector3(0.92, 0.1, 0.52)), Vector3(0, 0.3, 0), Color(0.92, 0.92, 0.9))
		"headlamp":
			_add(n, _cyl(0.4, 0.4, 0.06), Vector3.ZERO, Color(0.2, 0.2, 0.2), Vector3.ONE, Vector3(PI / 2, 0, 0))
			_add(n, _box(Vector3(0.22, 0.16, 0.14)), Vector3(0, 0, 0.42), Color(0.9, 0.7, 0.2))
		"cook_kit":
			_add(n, _cyl(0.35, 0.3, 0.3), Vector3.ZERO, Color(0.55, 0.55, 0.58))
			_add(n, _box(Vector3(0.5, 0.04, 0.06)), Vector3(0.5, 0.1, 0), Color(0.3, 0.3, 0.3))
		"depth_finder":
			_add(n, _box(Vector3(0.6, 0.45, 0.15)), Vector3.ZERO, Color(0.15, 0.15, 0.17))
			_add(n, _box(Vector3(0.45, 0.3, 0.02)), Vector3(0, 0.03, 0.08), Color(0.3, 0.6, 0.7))
		"wire_leader":
			_add(n, _cyl(0.01, 0.01, 1.0), Vector3.ZERO, Color(0.7, 0.7, 0.72), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _sph(0.05), Vector3(0.5, 0, 0), Color(0.6, 0.6, 0.62))
		"pry_bar":
			_add(n, _cyl(0.03, 0.03, 1.4), Vector3.ZERO, Color(0.18, 0.18, 0.2), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _box(Vector3(0.05, 0.18, 0.06)), Vector3(0.72, 0.07, 0), Color(0.18, 0.18, 0.2), Vector3.ONE, Vector3(0, 0, -0.5))
		"ice_auger":
			n.add_child(auger_model())
		"shovel":
			_add(n, _cyl(0.03, 0.03, 1.1), Vector3(-0.2, 0, 0), Color(0.55, 0.4, 0.25), Vector3.ONE, Vector3(0, 0, PI / 2))
			_add(n, _box(Vector3(0.35, 0.03, 0.28)), Vector3(0.5, 0, 0), Color(0.4, 0.42, 0.45))
		"hand_cart":
			_add(n, _box(Vector3(0.7, 0.08, 0.5)), Vector3(0, 0.15, 0), Color(0.3, 0.45, 0.3))
			_add(n, _cyl(0.15, 0.15, 0.06), Vector3(0, 0, 0.28), Color(0.12, 0.12, 0.12), Vector3.ONE, Vector3(PI / 2, 0, 0))
			_add(n, _cyl(0.15, 0.15, 0.06), Vector3(0, 0, -0.28), Color(0.12, 0.12, 0.12), Vector3.ONE, Vector3(PI / 2, 0, 0))
			_add(n, _cyl(0.02, 0.02, 0.6), Vector3(-0.55, 0.35, 0), Color(0.3, 0.3, 0.3), Vector3.ONE, Vector3(0, 0, -0.9))
		"spill_kit":
			_add(n, _cyl(0.3, 0.3, 0.6), Vector3.ZERO, Color(0.9, 0.75, 0.15))
			_add(n, _cyl(0.31, 0.31, 0.06), Vector3(0, 0.3, 0), Color(0.15, 0.15, 0.15))
		_:
			_add(n, _box(Vector3(0.6, 0.4, 0.4)), Vector3.ZERO, Color(0.5, 0.45, 0.35))


static func _food(n: Node3D, f: FoodData) -> void:
	match String(f.id):
		"fish_sandwich":   # a grilled fillet between two slices of soft white bread, poking out the sides
			var white := Color(0.97, 0.95, 0.89)
			var crust := Color(0.8, 0.6, 0.36)
			for y in [-0.11, 0.11]:
				_add(n, _box(Vector3(0.8, 0.09, 0.78)), Vector3(0, y, 0), crust)         # the crust round the edge
				_add(n, _box(Vector3(0.74, 0.1, 0.72)), Vector3(0, y, 0), white)        # the soft middle
				_add(n, _cyl(0.2, 0.2, 0.8), Vector3(0, y, -0.3), crust, Vector3(0.35, 1.0, 0.6), Vector3(0, 0, PI / 2))   # the slice's domed top
			var fillet := _add(n, _sph(0.4), Vector3(0.05, 0.0, 0.02), Color(0.78, 0.56, 0.3), Vector3(1.35, 0.18, 0.62))
			fillet.rotation.y = 0.15
			for k in 3:   # grill bars showing where the fillet pokes out
				_add(n, _box(Vector3(0.05, 0.02, 0.3)), Vector3(-0.5 + k * 0.5, 0.06, 0.02), Color(0.3, 0.18, 0.08), Vector3.ONE, Vector3(0, 0.35, 0))
		"cooked_fish":   # (stand-in only: the pack and the cooking scene show the real fish, cooked)
			_add(n, _sph(0.4), Vector3(0, 0, 0), Color(0.62, 0.42, 0.2), Vector3(1.4, 0.32, 0.6))
			_add(n, _box(Vector3(0.34, 0.06, 0.4)), Vector3(0.62, 0, 0), Color(0.5, 0.33, 0.16))
			for k in 3:
				_add(n, _box(Vector3(0.05, 0.03, 0.42)), Vector3(-0.3 + k * 0.28, 0.12, 0), Color(0.22, 0.14, 0.08))
		"sandwich":
			_add(n, _box(Vector3(0.8, 0.12, 0.8)), Vector3(0, -0.12, 0), Color(0.9, 0.8, 0.6))
			_add(n, _box(Vector3(0.84, 0.08, 0.84)), Vector3(0, 0, 0), Color(0.5, 0.7, 0.3))
			_add(n, _box(Vector3(0.8, 0.12, 0.8)), Vector3(0, 0.12, 0), Color(0.9, 0.8, 0.6))
		"canned_stew":
			_add(n, _cyl(0.3, 0.3, 0.6), Vector3.ZERO, Color(0.7, 0.7, 0.72))
			_add(n, _cyl(0.31, 0.31, 0.35), Vector3.ZERO, Color(0.7, 0.3, 0.2))
		"coffee":   # a paper cup: tapered, a cardboard sleeve, a lid
			_add(n, _cyl(0.26, 0.2, 0.7), Vector3.ZERO, Color(0.94, 0.92, 0.87))
			_add(n, _cyl(0.255, 0.225, 0.26), Vector3(0, 0.02, 0), Color(0.62, 0.44, 0.28))
			_add(n, _cyl(0.25, 0.28, 0.07), Vector3(0, 0.385, 0), Color(0.2, 0.18, 0.17))
		_:
			_add(n, _box(Vector3(0.6, 0.8, 0.2)), Vector3.ZERO, Color(0.85, 0.6, 0.3))


## A hand auger for the ice: the spiral at the bottom, the offset crank and its two knobs.
## A unit tall, standing on its point.
static func auger_model() -> Node3D:
	var n := Node3D.new()
	var add := func(mesh: Mesh, at: Vector3, col: Color, rot := Vector3.ZERO) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = at
		mi.rotation = rot
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 0.6
		mi.material_override = m
		n.add_child(mi)
	var rod := func(r: float, h: float) -> CylinderMesh:
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = h
		c.radial_segments = 8
		c.rings = 1
		return c
	var red := Color(0.72, 0.14, 0.1)
	var steel := Color(0.7, 0.72, 0.74)
	add.call(rod.call(0.017, 0.68), Vector3(0, 0.36, 0), red)
	for k in 14:   # the flighting, one blade at a time up the shaft
		var b := BoxMesh.new()
		b.size = Vector3(0.17, 0.012, 0.05)
		add.call(b, Vector3(0, 0.03 + k * 0.027, 0), steel, Vector3(0.35, -k * 0.52, 0))
	add.call(rod.call(0.017, 0.2), Vector3(0.1, 0.7, 0), red, Vector3(0, 0, PI / 2))
	add.call(rod.call(0.017, 0.2), Vector3(0.2, 0.79, 0), red)
	add.call(rod.call(0.017, 0.2), Vector3(0.1, 0.88, 0), red, Vector3(0, 0, PI / 2))
	add.call(rod.call(0.026, 0.12), Vector3(0.2, 0.79, 0), Color(0.12, 0.12, 0.12))
	add.call(rod.call(0.017, 0.1), Vector3(0, 0.92, 0), red)
	add.call(rod.call(0.05, 0.03), Vector3(0, 0.985, 0), Color(0.12, 0.12, 0.12))
	return n
