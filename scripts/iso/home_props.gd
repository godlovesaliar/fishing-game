class_name HomeProps
extends Node3D
## What the home base loop puts in the 3D world (autoload/home_base.gd): stones and
## sticks to pick up, logs and stumps where trees came down, the axe in its stump on the
## island, the dumpster by the bait shack, the jam in the Shawmut culvert, fire rings and
## the fire, your tent, and the home you build up from it (platform, shack, cabin) with
## its woodpile. Pickups are kept by id and only added or removed as they change.

const STONE := Color(0.5, 0.49, 0.46)
const BARK := Color(0.36, 0.28, 0.2)
const EARTH := Color(0.33, 0.24, 0.16)
const WOOD := Color(0.62, 0.5, 0.34)       # cut ends, split wood
const STICK := Color(0.4, 0.32, 0.22)
const CANVAS := Color(0.24, 0.4, 0.28)     # the tent (as before)
const TARP := Color(0.3, 0.38, 0.46)
const ROOF := Color(0.33, 0.27, 0.22)
const DUMPSTER := Color(0.2, 0.33, 0.24)
var _shack_glass: StandardMaterial3D   # the shack's window: lit when the lantern is

var w: IsoWorld
var _items := {}          # id -> Node3D: pickups, stumps, dropped logs and junk
var _built: Node3D        # rings, fire, tent, home, woodpile (rebuilt on change)
var _fixed: Node3D        # dumpster (with what's in it), the culvert jam, the axe stump
var _flames: Array[MeshInstance3D] = []
var _fire_light: OmniLight3D
var _t := 0.0
var _mats := {}
var _felled_n := 0
var _yaw := 0.4             # the turn of whatever is being built (tent, home, ring seat)
var _ghost: Node3D          # the placement preview (main.gd moves it about)
var _ghost_key := ""
var _ghost_ok_mat: StandardMaterial3D
var _ghost_bad_mat: StandardMaterial3D


func build(world: IsoWorld) -> void:
	w = world
	HomeBase.world_changed.connect(refresh)
	HomeBase.changed.connect(_refresh_built)
	Camp.camp_moved.connect(_refresh_built)
	refresh()


func refresh() -> void:
	if w == null:
		return
	if not GameState.at_home():
		_refresh_built()   # (another lake: only your tent, or the rented one)
		return   # (the home base loop is Turner Pond's)
	_sync_items()
	_refresh_fixed()
	_refresh_built()
	# shore junk drawn by the pond's content: hide what you've picked up
	if w.content:
		for id in w.content.junk_nodes:
			var gone := HomeBase.taken.has(id) or HomeBase.dumped.has(id) or HomeBase._in_haul(id)
			(w.content.junk_nodes[id] as Node3D).visible = not gone


func _mat(c: Color) -> StandardMaterial3D:
	if not _mats.has(c):
		_mats[c] = w._mat(SeasonLook.snowed(w.pal, c, 0.25))
	return _mats[c]


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, w.ground_h(p.x, p.y), p.y)


## Lies `n` on the ground at `p` along its slope (IsoWorld.rest). The placement preview is
## built at the origin and moved about, so it stays level.
func _lie(n: Node3D, p: Vector2, yaw: float, half: Vector2) -> void:
	if _ghost and _built == _ghost:
		n.position = _ground(p)
		n.rotation.y = yaw
	else:
		w.rest(n, p, yaw, half)


## Stones under a home's corners, down to the ground where it falls away from the logs.
func _piers(root: Node3D, half: Vector2) -> void:
	for x in [-half.x, 0.0, half.x]:
		for z in [-half.y, half.y]:
			var q := root.transform * Vector3(x, 0, z)
			var gap := root.position.y - w.ground_h(q.x, q.z)
			if gap > 0.0:
				w._box(root, Vector3(0.18, gap + 0.09, 0.18), Vector3(x, 0.05 - (gap + 0.09) * 0.5, z), STONE)


# ------------------------------------------------------------ pickups

func _sync_items() -> void:
	var want := {}
	for s in HomeBase.stones:
		if not HomeBase.taken.has(s.id):
			want[s.id] = [_stones, s.pos, int(s.n)]
	for s in HomeBase.sticks:
		if not HomeBase.sticks_taken.has(s.id):
			want[s.id] = [_sticks, s.pos, int(s.n)]
	for dr in HomeBase.dropped:
		want[dr.id] = [_log if dr.kind == "log" else _junk, Vector2(dr.x, dr.y), String(dr.kind)]
	var k := 0
	for f in HomeBase.felled:
		var out: bool = f.size() > 2
		want[("hole%d" if out else "stump%d") % k] = [_hole if out else _stump, Vector2(float(f[0]), float(f[1])), 0]
		k += 1
	for id in _items.keys():
		if not want.has(id):
			(_items[id] as Node3D).queue_free()
			_items.erase(id)
	for id in want:
		if _items.has(id):
			continue
		var spec: Array = want[id]
		var n: Node3D = (spec[0] as Callable).call(spec[1], spec[2])
		n.set_meta("home", id)
		add_child(n)
		_items[id] = n
	if w.trees and HomeBase.felled.size() != _felled_n:
		_felled_n = HomeBase.felled.size()
		w.trees.clear_tiles(w.map.cleared.keys())
		w.trees.fell(HomeBase.felled)


func _rock(parent: Node3D, at: Vector3, r: float, rng: RandomNumberGenerator) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 1.4
	sm.radial_segments = 6
	sm.rings = 3
	mi.mesh = sm
	mi.scale = Vector3(rng.randf_range(1.0, 1.4), rng.randf_range(0.55, 0.8), 1.0)
	mi.rotation.y = rng.randf() * TAU
	mi.position = at + Vector3(0, r * 0.35, 0)
	mi.material_override = _mat(STONE.lerp(Color(0.42, 0.4, 0.36), rng.randf()))
	parent.add_child(mi)


func _stones(p: Vector2, n: int) -> Node3D:
	var root := Node3D.new()
	w.rest(root, p, 0.0, Vector2(0.1, 0.1))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p)
	for i in n + 1:
		_rock(root, Vector3(rng.randf_range(-0.08, 0.08), 0, rng.randf_range(-0.08, 0.08)), rng.randf_range(0.04, 0.065), rng)
	return root


## A round piece of wood: radius, length, lying along local x.
func _wood(parent: Node3D, at: Vector3, r: float, length: float, yaw: float, col: Color, tilt := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r * 1.08
	cm.height = length
	cm.radial_segments = 7
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = _mat(col)
	mi.position = at
	mi.rotation = Vector3(tilt, yaw, PI / 2)
	parent.add_child(mi)
	return mi


func _sticks(p: Vector2, n: int) -> Node3D:
	var root := Node3D.new()
	w.rest(root, p, 0.0, Vector2(0.18, 0.18))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p) + 7
	for i in n + 1:
		_wood(root, Vector3(rng.randf_range(-0.06, 0.06), 0.015 + i * 0.012, rng.randf_range(-0.06, 0.06)), 0.011, rng.randf_range(0.3, 0.45), rng.randf() * TAU, STICK.lightened(rng.randf() * 0.15))
	return root


func _log(p: Vector2, _kind: String) -> Node3D:
	var root := Node3D.new()
	w.rest(root, p, float(hash(p) % 628) / 100.0, Vector2(0.36, 0.07))
	_wood(root, Vector3(0, 0.07, 0), 0.07, 0.75, 0.0, BARK)
	for s in [-1.0, 1.0]:   # the sawn ends
		var cap := _wood(root, Vector3(s * 0.376, 0.07, 0), 0.066, 0.006, 0.0, WOOD)
		cap.material_override = _mat(WOOD)
	return root


func _junk(p: Vector2, kind: String) -> Node3D:
	var n := PondContent.junk_model(kind)
	w.rest(n, p, float(hash(p) % 628) / 100.0, Vector2(0.12, 0.12))
	return n


func _stump(p: Vector2, _n: int) -> Node3D:
	var root := Node3D.new()
	root.position = _ground(p)
	var cm := CylinderMesh.new()
	cm.top_radius = 0.075
	cm.bottom_radius = 0.1
	cm.height = 0.2   # (its foot is in the ground, for slopes)
	cm.radial_segments = 8
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.position.y = 0.02
	mi.material_override = _mat(BARK)
	root.add_child(mi)
	var top := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.07
	tm.bottom_radius = 0.07
	tm.height = 0.01
	tm.radial_segments = 8
	top.mesh = tm
	top.position.y = 0.121
	top.material_override = _mat(WOOD)
	root.add_child(top)
	return root


## Where a stump came out: a low patch of turned earth, filled back in.
func _hole(p: Vector2, _n: int) -> Node3D:
	var root := Node3D.new()
	w.rest(root, p, float(hash(p) % 628) / 100.0, Vector2(0.15, 0.15))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p) + 3
	for i in 4:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(0.09, 0.14)
		sm.height = sm.radius * 2.0
		sm.radial_segments = 8
		sm.rings = 4
		mi.mesh = sm
		mi.scale.y = 0.14   # (nearly flat: the truck rolls over it)
		mi.position = Vector3(rng.randf_range(-0.09, 0.09), 0.0, rng.randf_range(-0.09, 0.09))
		mi.material_override = _mat(EARTH.lightened(rng.randf() * 0.08))
		root.add_child(mi)
	return root


# ------------------------------------------------------------ fixed places

func _refresh_fixed() -> void:
	if _fixed:
		_fixed.queue_free()
	_fixed = Node3D.new()
	add_child(_fixed)
	if HomeBase.dumpster_pos != Vector2.INF:
		_dumpster(HomeBase.dumpster_pos)
	if HomeBase.axe_pos != Vector2.INF:
		_axe_stump(HomeBase.axe_pos, not HomeBase.has_axe)
	if HomeBase.culvert_pos != Vector2.INF and not HomeBase.culvert_clear:
		_jam(HomeBase.culvert_pos)


## A front-load dumpster: steel box, two lids (one propped), forklift pockets; what's been
## dumped heaps up over the rim as the cleanup goes on.
func _dumpster(p: Vector2) -> void:
	var root := Node3D.new()
	root.position = _ground(p)
	_fixed.add_child(root)
	w._box(root, Vector3(1.1, 0.6, 0.62), Vector3(0, 0.22, 0), DUMPSTER)
	w._box(root, Vector3(1.14, 0.05, 0.66), Vector3(0, 0.5, 0), DUMPSTER.darkened(0.2))   # rim
	for s in [-0.3, 0.3]:
		w._box(root, Vector3(0.14, 0.06, 0.66), Vector3(s, 0.14, 0), DUMPSTER.darkened(0.35))   # fork pockets
	var lid := w._box(root, Vector3(0.54, 0.03, 0.66), Vector3(-0.28, 0.54, 0), Color(0.12, 0.13, 0.12))
	lid.rotation.z = 0.04
	var open := w._box(root, Vector3(0.54, 0.03, 0.66), Vector3(0.28, 0.62, -0.28), Color(0.12, 0.13, 0.12))
	open.rotation.x = -1.2   # propped back
	# what's in it so far
	var n := HomeBase.dumped.size()
	var kinds := ["tire", "bucket", "board", "bottle", "boot", "cart"]
	for i in mini(n, 9):
		var j := PondContent.junk_model(kinds[i % kinds.size()])
		# heaped in the open half, rising over the rim as it fills
		j.position = Vector3(0.1 + (i % 3) * 0.13, 0.4 + (i / 3) * 0.07, ((i * 37) % 5) * 0.09 - 0.18)
		j.rotation.y = i * 1.3
		root.add_child(j)


## The old axe left in a chopping stump by the island's fire ring.
func _axe_stump(p: Vector2, with_axe: bool) -> void:
	var root := Node3D.new()
	root.position = _ground(p)
	root.rotation.y = 0.6
	_fixed.add_child(root)
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12
	cm.bottom_radius = 0.15
	cm.height = 0.3
	cm.radial_segments = 9
	var st := MeshInstance3D.new()
	st.mesh = cm
	st.position.y = 0.07
	st.material_override = _mat(BARK.darkened(0.1))
	root.add_child(st)
	var top := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.115
	tm.bottom_radius = 0.115
	tm.height = 0.01
	tm.radial_segments = 9
	top.mesh = tm
	top.position.y = 0.221
	top.material_override = _mat(WOOD.darkened(0.15))
	root.add_child(top)
	if not with_axe:
		return
	var axe := Node3D.new()
	axe.position = Vector3(0.02, 0.23, 0)
	axe.rotation.z = -0.5   # bitten into the top, handle up at an angle
	root.add_child(axe)
	w._box(axe, Vector3(0.11, 0.055, 0.018), Vector3(-0.02, 0.0, 0), Color(0.3, 0.3, 0.32))      # head
	w._box(axe, Vector3(0.02, 0.4, 0.022), Vector3(0.03, 0.2, 0), Color(0.62, 0.46, 0.28))       # hickory handle


## Logs, branches and trash jammed in the culvert under Shawmut Ave: the spot is the
## middle of the crossing and the jam's local X runs with the water (yaw from the map's
## "# spot culvert_jam" line), so the pile sits under the road deck and pokes out on
## both sides. JAM_HALF is how far each end reaches from the middle (the road is about
## 2 tiles across the flow).
const JAM_HALF := 1.85


func _jam(p: Vector2) -> void:
	var root := Node3D.new()
	root.position = Vector3(p.x, 0.0, p.y)
	root.rotation.y = HomeBase.culvert_yaw
	_fixed.add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1132
	# long logs driven through the pipe, sticking out of both mouths
	for i in 5:
		var len := rng.randf_range(2.6, 3.4)
		var x := rng.randf_range(-0.25, 0.25)
		_wood(root, Vector3(x, 0.03 + (i % 3) * 0.035, rng.randf_range(-0.32, 0.32)), rng.randf_range(0.045, 0.07), len, rng.randf_range(-0.25, 0.25), BARK.darkened(0.2), rng.randf_range(-0.15, 0.15))
	# a tangle at each mouth: short logs, branches and rubble piled against the pipe
	for side in [-1.0, 1.0]:
		var mouth: float = side * (JAM_HALF - 0.35)
		for i in 3:
			_wood(root, Vector3(mouth + rng.randf_range(-0.25, 0.25), 0.03 + i * 0.03, rng.randf_range(-0.4, 0.4)), rng.randf_range(0.035, 0.06), rng.randf_range(0.5, 0.9), rng.randf_range(0.8, 2.3), BARK.darkened(0.25), rng.randf_range(-0.3, 0.3))
		for i in 7:
			_wood(root, Vector3(mouth + rng.randf_range(-0.35, 0.35), 0.05, rng.randf_range(-0.45, 0.45)), 0.012, rng.randf_range(0.3, 0.55), rng.randf() * TAU, STICK.darkened(0.2), rng.randf_range(-0.4, 0.4))
		for i in 3:   # broken concrete and stones washed in
			var rock := MeshInstance3D.new()
			var bx := BoxMesh.new()
			bx.size = Vector3(rng.randf_range(0.08, 0.16), rng.randf_range(0.05, 0.09), rng.randf_range(0.08, 0.14))
			rock.mesh = bx
			rock.material_override = w._mat(Color(0.5, 0.49, 0.46).darkened(rng.randf_range(0.0, 0.25)))
			rock.position = Vector3(mouth + rng.randf_range(-0.3, 0.3), 0.02, rng.randf_range(-0.4, 0.4))
			rock.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
			root.add_child(rock)
	var junk := ["bottle", "bucket", "bottle"]
	for i in junk.size():
		var j := PondContent.junk_model(junk[i])
		j.position = Vector3((-1.0 if i % 2 == 0 else 1.0) * rng.randf_range(0.9, 1.3), 0.0, rng.randf_range(-0.3, 0.3))
		root.add_child(j)
	var bag := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.09
	bm.height = 0.1
	bag.mesh = bm
	bag.material_override = w._mat(Color(0.07, 0.07, 0.08), 0.25)
	bag.position = Vector3(JAM_HALF - 0.4, 0.04, -0.2)
	root.add_child(bag)


# ------------------------------------------------------------ camp and home

## Where a ring sits on its tile (as the island's always has).
static func ring_pos(t: Vector2i) -> Vector2:
	return Vector2(t) + Vector2(1.0, 0.9)


func _refresh_built() -> void:
	if w == null:
		return
	if _built:
		_built.queue_free()
	_flames.clear()
	_fire_light = null
	_built = Node3D.new()
	add_child(_built)
	if not GameState.at_home():
		if Camp.has_camp():
			_yaw = Camp.camp_yaw
			_tent(Camp.tent_spot(), 0.0)
		if Camp.pup_pitched():
			_yaw = float(Camp.pup.get("yaw", 0.4))
			_tent(Camp.pup_spot(), 0.0, PUP_CANVAS)
		return
	for g in HomeBase.rings:
		_yaw = HomeBase.ring_yaw(g)
		_ring(HomeBase.ring_spot(g), true)
	var home := HomeBase.home_tile
	var lvl := HomeBase.home_level
	if HomeBase.has_home():
		var at := HomeBase.home_at()
		_yaw = HomeBase.home_yaw
		match lvl:
			1:
				_platform(at)
			2:
				_shack(at)
			3:
				_cabin(at)
		_woodpile(HomeBase.woodpile_at())
	if Camp.has_camp():
		var tent_home := HomeBase.has_home() and Camp.camp_tile == home and lvl >= 1
		if not (tent_home and lvl >= 2):
			_yaw = HomeBase.home_yaw if tent_home else Camp.camp_yaw
			_tent(HomeBase.home_at() if tent_home else Camp.tent_spot(), 0.11 if tent_home else 0.0)
	if HomeBase.fire_lit():
		if lvl >= 3 and HomeBase.fire_tile == home:
			_hearth_glow(HomeBase.home_at())
		else:
			_fire(HomeBase.ring_spot(HomeBase.fire_tile))


## Eight stones round a fire pit; a ring you built has a log to sit on, turned by `_yaw`.
func _ring(p: Vector2, seat := false) -> void:
	var c := _ground(p)
	if seat:
		var root := Node3D.new()
		_lie(root, p + Vector2(sin(_yaw), cos(_yaw)) * 0.42, _yaw, Vector2(0.25, 0.06))
		_built.add_child(root)
		_wood(root, Vector3(0, 0.06, 0), 0.06, 0.5, 0.0, BARK)
	for i in 8:
		var a := TAU * i / 8.0
		var st := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.07
		sm.radial_segments = 5
		sm.rings = 2
		st.mesh = sm
		st.material_override = _mat(STONE)
		st.position = c + Vector3(cos(a) * 0.16, 0.03, sin(a) * 0.16)
		if not (_ghost and _built == _ghost):
			st.position.y = w.ground_h(st.position.x, st.position.z) + 0.03
		_built.add_child(st)


## The A-frame tent (tools/blender/build_tent.py), modelled in real metres like the angler.
const TENT_MODEL := "res://assets/models/camp/tent.glb"
const TENT_SCALE := Angler.HEIGHT / Angler.RIG_HEIGHT


## The rented pup tent: the same tent in the shop's orange.
const PUP_CANVAS := Color(0.85, 0.45, 0.18)


func _tent(p: Vector2, lift: float, tint := Color(0, 0, 0, 0)) -> void:
	if ResourceLoader.exists(TENT_MODEL):
		var model: Node3D = (load(TENT_MODEL) as PackedScene).instantiate()
		model.scale = Vector3.ONE * TENT_SCALE * (0.85 if tint.a > 0.0 else 1.0)
		if tint.a > 0.0:
			_tint_canvas(model, tint)
		if lift > 0.0:
			model.position = _ground(p) + Vector3(0, lift, 0)
			model.rotation.y = _yaw
		else:
			_lie(model, p, _yaw, Vector2(0.4, 0.5))
		if lift > 0.0 and model.has_node("Tent_Lines"):
			(model.get_node("Tent_Lines") as Node3D).visible = false   # on the platform it's tied to the deck
		_built.add_child(model)
		if Angler.CRISP:
			w._occlude(model)
		return
	var tent := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.9, 0.6, 1.1)
	tent.mesh = pm
	tent.material_override = _mat(CANVAS)
	tent.position = _ground(p) + Vector3(0, 0.3 + lift, 0)
	tent.rotation.y = _yaw
	_built.add_child(tent)
	if Angler.CRISP:
		w._occlude(tent)


## Recolors the tent model's fabric (its lightest-green surfaces) to `c`.
func _tint_canvas(root: Node, c: Color) -> void:
	for ch in root.get_children():
		_tint_canvas(ch, c)
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m is StandardMaterial3D:
				var sm := m as StandardMaterial3D
				if sm.albedo_color.g > sm.albedo_color.r and sm.albedo_color.g > sm.albedo_color.b:   # (the green canvas)
					var nm := sm.duplicate() as StandardMaterial3D
					nm.albedo_color = c
					mi.set_surface_override_material(i, nm)


## Five logs side by side, notched onto two sleepers: the tent goes up a hand off the mud.
func _platform(p: Vector2) -> void:
	var root := Node3D.new()
	root.position = _ground(p)
	root.rotation.y = _yaw
	_built.add_child(root)
	_piers(root, Vector2(0.48, 0.45))
	for z in [-0.45, 0.45]:
		_wood(root, Vector3(0, 0.04, z), 0.045, 1.1, 0.0, BARK.darkened(0.15))
	for i in 7:
		_wood(root, Vector3(-0.48 + i * 0.16, 0.1, 0), 0.07, 1.25, PI / 2, BARK.lightened((i % 2) * 0.06))


## The shack: boards up on a log deck, a tar paper roof that sheds to the back, a plank
## door and one small window that glows when the lantern's lit inside.
func _shack(p: Vector2) -> void:
	var root := Node3D.new()
	root.position = _ground(p)
	root.rotation.y = _yaw
	_built.add_child(root)
	_piers(root, Vector2(0.6, 0.5))
	_platform_in(root)
	var wx := 0.62
	var wz := 0.5
	var deck := 0.15
	var front := 1.04   # wall heights
	var back := 0.86
	var rng := RandomNumberGenerator.new()
	rng.seed = 64
	var n := 9
	for i in n:   # front and back: upright boards, none quite the same
		var wide := wx * 2.0 / n
		var x := -wx + wide * (i + 0.5)
		for z in [wz, -wz]:
			var h: float = (front if z > 0.0 else back) + rng.randf_range(-0.012, 0.0)
			w._box(root, Vector3(wide - 0.008, h, 0.03), Vector3(x, deck + h * 0.5, z), _board(rng))
	n = 7
	for i in n:   # the sides, cut to the slope
		var wide := wz * 2.0 / n
		var z := -wz + wide * (i + 0.5)
		var h := lerpf(back, front, (z + wz) / (wz * 2.0))
		for s in [-wx, wx]:
			w._box(root, Vector3(0.03, h, wide - 0.008), Vector3(s, deck + h * 0.5, z), _board(rng))
	for x in [-wx, wx]:   # corner posts
		w._box(root, Vector3(0.055, front, 0.055), Vector3(x, deck + front * 0.5, wz), BARK)
		w._box(root, Vector3(0.055, back, 0.055), Vector3(x, deck + back * 0.5, -wz), BARK)
	# the roof: boards under tar paper, lapped in three runs and battened down
	var roof := Node3D.new()
	roof.position = Vector3(0, deck + (front + back) * 0.5 + 0.03, 0)
	roof.rotation.x = atan2(front - back, wz * 2.0)
	root.add_child(roof)
	w._box(roof, Vector3(wx * 2.0 + 0.2, 0.025, wz * 2.0 + 0.3), Vector3.ZERO, _board(rng))
	for i in 3:
		var lap := w._box(roof, Vector3(wx * 2.0 + 0.23, 0.014, 0.47), Vector3(0, 0.022 + i * 0.005, -0.43 + i * 0.43), HomeKit.TAR.lightened(0.05 + 0.03 * (i % 2)))
		lap.rotation.x = 0.012
	for x in [-0.55, 0.0, 0.55]:
		w._box(roof, Vector3(0.03, 0.014, wz * 2.0 + 0.3), Vector3(x, 0.045, 0), BARK.lightened(0.15))
	# the door, with its battens and a peg for a handle
	var d := 0.22
	for i in 3:
		w._box(root, Vector3(0.118, 0.8, 0.025), Vector3(d - 0.12 + i * 0.12, deck + 0.4, wz + 0.025), Color(0.6, 0.46, 0.3).darkened(0.05 * (i % 2)))
	for y in [0.16, 0.64]:
		w._box(root, Vector3(0.34, 0.06, 0.015), Vector3(d, deck + y, wz + 0.045), Color(0.5, 0.38, 0.25))
	w._box(root, Vector3(0.03, 0.03, 0.04), Vector3(d - 0.14, deck + 0.4, wz + 0.055), HomeKit.IRON)
	w._box(root, Vector3(0.42, 0.06, 0.2), Vector3(d, 0.07, wz + 0.24), BARK.lightened(0.1))   # step
	# the window
	_shack_glass = StandardMaterial3D.new()
	_shack_glass.albedo_color = Color(0.3, 0.38, 0.42)
	_shack_glass.roughness = 0.25
	_shack_glass.emission_enabled = true
	_shack_glass.emission = HomeKit.GLOW
	_shack_glass.emission_energy_multiplier = 0.0
	var pane := w._box(root, Vector3(0.28, 0.24, 0.02), Vector3(-0.28, deck + 0.58, wz + 0.018), Color.WHITE) as MeshInstance3D
	pane.material_override = _shack_glass
	for k in [[Vector3(0.34, 0.03, 0.03), Vector3(0, 0.135, 0)], [Vector3(0.36, 0.035, 0.045), Vector3(0, -0.135, 0)],
			[Vector3(0.03, 0.27, 0.03), Vector3(-0.155, 0, 0)], [Vector3(0.03, 0.27, 0.03), Vector3(0.155, 0, 0)],
			[Vector3(0.015, 0.24, 0.02), Vector3.ZERO], [Vector3(0.28, 0.015, 0.02), Vector3.ZERO]]:
		w._box(root, k[0], Vector3(-0.28, deck + 0.58, wz + 0.028) + k[1], BARK.lightened(0.12))
	if Angler.CRISP:
		w._occlude(root)


func _board(rng: RandomNumberGenerator) -> Color:
	return Color(0.55, 0.43, 0.3).lerp(Color(0.44, 0.38, 0.32), rng.randf()).darkened(rng.randf() * 0.08)


func _platform_in(root: Node3D) -> void:
	for i in 9:
		_wood(root, Vector3(-0.64 + i * 0.16, 0.08, -0.05), 0.07, 1.25, PI / 2, BARK.lightened((i % 2) * 0.06))


## A log cabin: walls of stacked logs, a gable roof, a door, a window, and a stone chimney.
func _cabin(p: Vector2) -> void:
	var root := Node3D.new()
	root.position = _ground(p)
	root.rotation.y = _yaw
	_built.add_child(root)
	var wx := 0.85
	var wz := 0.7
	# a fieldstone footing down to the lowest ground under it
	var drop := 0.0
	for c in [Vector3(-wx - 0.2, 0, -wz), Vector3(wx, 0, -wz), Vector3(-wx - 0.2, 0, wz), Vector3(wx, 0, wz)]:
		var q: Vector3 = root.transform * c
		drop = maxf(drop, root.position.y - w.ground_h(q.x, q.z))
	if drop > 0.005:
		w._box(root, Vector3(wx * 2.0 + 0.14, drop + 0.05, wz * 2.0 + 0.14), Vector3(0, 0.03 - (drop + 0.05) * 0.5, 0), STONE)
		w._box(root, Vector3(0.36, drop + 0.05, 0.36), Vector3(-wx - 0.2, 0.03 - (drop + 0.05) * 0.5, 0), STONE)
	for row in 8:
		var y := 0.07 + row * 0.12
		var shade := BARK.lightened((row % 2) * 0.05)
		_wood(root, Vector3(0, y, -wz), 0.065, wx * 2.0 + 0.2, 0.0, shade)
		_wood(root, Vector3(0, y, wz), 0.065, wx * 2.0 + 0.2, 0.0, shade)
		for s in [-wx, wx]:
			_wood(root, Vector3(s, y + 0.06, 0), 0.065, wz * 2.0 + 0.2, PI / 2, BARK.lightened(((row + 1) % 2) * 0.05))
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(wz * 2.0 + 0.5, 0.62, wx * 2.0 + 0.45)
	roof.mesh = pm
	roof.material_override = _mat(ROOF)
	roof.rotation.y = PI / 2
	roof.position = Vector3(0, 1.0 + 0.31, 0)
	root.add_child(roof)
	# gable ends: a triangle of short logs is too fussy at this size, so boards
	var gable := MeshInstance3D.new()
	var gm := PrismMesh.new()
	gm.size = Vector3(wz * 2.0, 0.56, wx * 2.0 - 0.02)
	gable.mesh = gm
	gable.material_override = _mat(BARK.lightened(0.1))
	gable.rotation.y = PI / 2
	gable.position = Vector3(0, 1.0 + 0.28, 0)
	root.add_child(gable)
	w._box(root, Vector3(0.34, 0.62, 0.04), Vector3(0.2, 0.33, wz + 0.07), Color(0.25, 0.17, 0.11))   # door
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.3, 0.38, 0.42)
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.72, 0.4)
	glass.emission_energy_multiplier = 1.4 if HomeBase.fire_lit() and HomeBase.fire_tile == HomeBase.home_tile else 0.0
	var win := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.3, 0.24, 0.04)
	win.mesh = bm
	win.material_override = glass
	win.position = Vector3(-0.42, 0.6, wz + 0.07)
	root.add_child(win)
	# fieldstone chimney up the end wall
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for k in 11:
		w._box(root, Vector3(0.36 - k * 0.012, 0.13, 0.36 - k * 0.012), Vector3(-wx - 0.2, 0.07 + k * 0.13, 0), STONE.lerp(Color(0.42, 0.4, 0.36), rng.randf()))
	if Angler.CRISP:
		w._occlude(root)


## Whatever's on the woodpile: logs stacked between stakes, the stones, a bundle of sticks.
func _woodpile(p: Vector2) -> void:
	var root := Node3D.new()
	_lie(root, p, _yaw, Vector2(0.5, 0.35))
	_built.add_child(root)
	var logs := mini(int(HomeBase.pile.logs), 15)
	var i := 0
	var row := 0
	while i < logs:
		var per := 5 - row
		for k in mini(per, logs - i):
			_wood(root, Vector3(0, 0.07 + row * 0.125, -0.28 + k * 0.14 + row * 0.07), 0.065, 0.7, 0.0, BARK.lightened((k % 2) * 0.05))
			i += 1
		row += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for k in mini(int(HomeBase.pile.stones), 14):
		_rock(root, Vector3(0.55 + rng.randf_range(-0.14, 0.14), 0, 0.2 + rng.randf_range(-0.14, 0.14)), rng.randf_range(0.045, 0.065), rng)
	for k in mini(int(HomeBase.pile.sticks), 10):
		_wood(root, Vector3(0.5, 0.02 + k * 0.012, -0.3 + rng.randf_range(-0.04, 0.04)), 0.011, 0.42, rng.randf_range(-0.2, 0.2), STICK)


## A fire of sticks in the ring: a little tepee and flames that lick about, lighting the camp.
func _fire(p: Vector2) -> void:
	var c := _ground(p)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		var stick := _wood(_built, c + Vector3(cos(a) * 0.06, 0.07, sin(a) * 0.06), 0.014, 0.2, -a, STICK.darkened(0.3))
		stick.rotation = Vector3(0, -a, PI / 2 - 1.0)
	for k in 3:
		var f := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.085 - k * 0.018
		cm.height = 0.3 - k * 0.06
		cm.radial_segments = 6
		f.mesh = cm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = [Color(1.0, 0.55, 0.15), Color(1.0, 0.75, 0.3), Color(1.0, 0.92, 0.6)][k]
		f.material_override = m
		f.position = c + Vector3(0, 0.06 + cm.height * 0.5, 0)
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_built.add_child(f)
		_flames.append(f)
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.62, 0.3)
	_fire_light.omni_range = 3.2
	_fire_light.position = c + Vector3(0, 0.3, 0)
	_built.add_child(_fire_light)


func _hearth_glow(p: Vector2) -> void:
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.62, 0.3)
	_fire_light.omni_range = 2.2
	_fire_light.position = _ground(p) + Vector3(0, 0.5, 0.5)
	_built.add_child(_fire_light)


func _process(dt: float) -> void:
	if _shack_glass:
		_shack_glass.emission_energy_multiplier = 1.0 * (1.0 - WorldClock.daylight()) if HomeBase.room.light else 0.0
	_t += dt
	if HomeBase.fire_lit() != (_fire_light != null):
		_refresh_built()   # burned down (or lit elsewhere)
	if _fire_light:
		var night := 1.0 - WorldClock.daylight()
		_fire_light.light_energy = (0.35 + night * 1.5) * (0.85 + 0.15 * sin(_t * 11.0) * sin(_t * 7.3))
	for i in _flames.size():
		var f := _flames[i]
		f.scale = Vector3(1.0, 0.8 + 0.3 * absf(sin(_t * (6.0 + i * 2.3) + i)), 1.0)
		f.rotation.y = _t * (1.5 + i)


# ------------------------------------------------------------ placing things

## The see-through stand-in for a tent or a fire ring about to be placed, green where it
## can go and red where it can't, with a ring on the ground round it.
func show_ghost(kind: String, p: Vector2, yaw: float, ok: bool) -> void:
	if _ghost_ok_mat == null:
		_ghost_ok_mat = _ghost_mat(Color(0.55, 0.95, 0.55, 0.5))
		_ghost_bad_mat = _ghost_mat(Color(1.0, 0.4, 0.35, 0.5))
	var key := "%s/%s" % [kind, ok]
	if _ghost == null or key != _ghost_key:
		hide_ghost()
		_ghost_key = key
		_ghost = Node3D.new()
		add_child(_ghost)
		var keep := _built
		var keep_yaw := _yaw
		_built = _ghost
		_yaw = 0.0
		if kind == "tent" or kind == "pup":
			_tent(Vector2.ZERO, 0.0)
		else:
			_ring(Vector2.ZERO, true)
		_built = keep
		_yaw = keep_yaw
		var disc := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.5 if kind in ["tent", "pup"] else 0.3
		tm.outer_radius = tm.inner_radius + 0.03
		tm.rings = 24
		tm.ring_segments = 4
		disc.mesh = tm
		disc.scale = Vector3(1, 0.2, 1)
		disc.position.y = 0.02
		_ghost.add_child(disc)
		_tint_ghost(_ghost, _ghost_ok_mat if ok else _ghost_bad_mat)
	# (the builders placed it on the ground at the origin: move it to the spot)
	_ghost.position = Vector3(p.x, w.ground_h(p.x, p.y) - w.ground_h(0.0, 0.0), p.y)
	_ghost.rotation.y = yaw


func hide_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	_ghost_key = ""


func _ghost_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = 12
	return m


func _tint_ghost(n: Node, m: Material) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).material_override = m
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_tint_ghost(c, m)
