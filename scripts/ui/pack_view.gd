class_name PackView
extends TextureRect
## The pack menu's 3D scene (models in assets/models/pack/pack.glb, built by
## tools/blender/build_pack.py): a canvas groundsheet with your bag stood on it and
## what you carry laid out around it, and your angler standing behind in what they wear. Opening it throws
## the flap back and everything comes out of the bag to its place. `gear` lifts the
## camera off the groundsheet and up to the angler (the Gear view).
##
## Real metres: X across the sheet, Z toward the camera, the sheet at y 0.

const MODEL := "res://assets/models/pack/pack.glb"
const BAG_AT := Vector3(0.0, 0.0, -0.31)
const MOUTH := Vector3(0.0, 0.34, -0.31)
const FLAP_AT := Vector3(0.0, 0.40, -0.0893)    # its hinge, from the bag's bottom centre
const FLAP_OPEN := -3.75
const ANGLER_AT := Vector3(0.0, 0.0, -0.86)
const FLY := 0.42            # seconds each thing takes from the bag to its place
const STAGGER := 0.035
## Cameras: [from, at]. The groundsheet sits left of the middle, clear of the note.
const CAM_PACK := [Vector3(0.25, 1.80, 1.00), Vector3(0.25, 0.02, -0.045)]
const SHEET_BACK := Vector3(0.0, 0.0, -0.5)   # the sheet's back edge: it's opened out from here
## The Gear view's camera for each slot, and which way the angler turns for it.
const CAM_GEAR := {
	"back": [Vector3(0.42, 1.36, 1.75), Vector3(0.42, 1.12, -0.86), PI],
	"torso": [Vector3(0.42, 1.36, 1.75), Vector3(0.42, 1.12, -0.86), 0.0],
	"waist": [Vector3(0.42, 1.24, 1.70), Vector3(0.42, 1.04, -0.86), 0.35],
	"legs": [Vector3(0.42, 1.02, 1.75), Vector3(0.42, 0.60, -0.86), 0.0],
}

var selected := ""           # key of the thing picked out (Pack view)
var gear := false            # false the groundsheet, true the angler
var slot := "torso"
var turn := 0.0              # extra turn of the angler, from the player (radians)
var angler: Node3D

var _vp: SubViewport
var _cam: Camera3D
var _parts := {}             # node name -> Mesh
var _flap: Node3D
var _things := {}            # key -> {base, holder, at, r, i}
var _ring: MeshInstance3D
var _t := 0.0
var _g := 0.0                # 0 the groundsheet .. 1 the angler, eased toward `gear`
var _from := Vector3.ZERO    # the gear camera, eased between slots
var _at := Vector3.ZERO
var _yaw := 0.0
var _sheet: Node3D           # what things are laid on: the groundsheet, or the truck's seat
var _open := 1.0             # how far it's opened out (see widen)
var _seat_back: Node3D       # in the truck: the bench seat's back (hidden in the Gear view)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


## Sets up the scene at `px` canvas size.
func setup(px: Vector2) -> void:
	custom_minimum_size = px
	size = px
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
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
	env.environment.ambient_light_color = Color(0.84, 0.84, 0.82)
	env.environment.ambient_light_energy = 0.42
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.light_energy = 0.78
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 6.0
	_vp.add_child(sun)
	var fill := DirectionalLight3D.new()     # a little from the front, so a cap brim doesn't black out the face
	fill.rotation_degrees = Vector3(-8, 12, 0)
	fill.light_energy = 0.16
	_vp.add_child(fill)
	_cam = Camera3D.new()
	_cam.fov = 34.0
	_cam.near = 0.05
	_cam.far = 12.0
	_cam.cull_mask = 0xFFFFF     # (the angler draws on a layer of its own)
	_vp.add_child(_cam)
	var scn := (load(MODEL) as PackedScene).instantiate()
	for n in scn.find_children("*", "MeshInstance3D", true, false):
		_parts[String(n.name)] = (n as MeshInstance3D).mesh
	scn.free()
	_sheet = Node3D.new()
	_vp.add_child(_sheet)
	if GameState.player_ref and bool(GameState.player_ref.get("driving")):
		_bench_seat()   # in the truck: laid out on the seat beside you
	else:
		_sheet.add_child(part("PK_Tarp"))
	var bag := Node3D.new()
	bag.position = BAG_AT
	bag.rotation.y = 0.06
	_vp.add_child(bag)
	if GameState.wearing(&"big_pack"):
		bag.add_child(part("PK_Bag"))
		_flap = part("PK_Flap")
		_flap.position = FLAP_AT
		bag.add_child(_flap)
	else:
		bag.add_child(ToteBag.make())   # (what you carry things in until you buy the pack)
	angler = load("res://scripts/iso/angler.gd").new()
	angler.scale = Vector3.ONE * (Angler.RIG_HEIGHT / Angler.HEIGHT)
	angler.position = ANGLER_AT
	_vp.add_child(angler)
	angler.play("idle", 0.0)
	WornGear.dress(angler, GameState.worn)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.955
	tm.outer_radius = 1.0
	tm.rings = 48
	_ring = MeshInstance3D.new()
	_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color("ece4d0")
	_ring.material_override = rm
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(_ring)
	_from = CAM_GEAR[slot][0]
	_at = CAM_GEAR[slot][1]
	_apply(0.0)


## The truck's bench seat in place of the groundsheet: a gray vinyl cushion as big as the
## sheet (its top at y 0, where things lie), piped edges, and the seat back behind.
func _bench_seat() -> void:
	var vinyl := StandardMaterial3D.new()
	vinyl.albedo_color = Color("6d7178")
	vinyl.roughness = 0.55
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("3c3f45")
	dark.roughness = 0.7
	var box := func(size: Vector3, at: Vector3, m: Material, parent: Node3D) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = at
		mi.material_override = m
		parent.add_child(mi)
		return mi
	var seat := Node3D.new()
	_sheet.add_child(seat)
	box.call(Vector3(1.6, 0.12, 1.05), Vector3(0.0, -0.06, -0.02), vinyl, seat)
	for k in 5:   # stitched pleats across the cushion
		box.call(Vector3(0.006, 0.003, 1.0), Vector3(-0.64 + k * 0.32, 0.0005, -0.02), dark, seat)
	box.call(Vector3(1.62, 0.02, 0.02), Vector3(0.0, -0.005, 0.505), dark, seat)   # piping along the front edge
	_seat_back = Node3D.new()
	_sheet.add_child(_seat_back)
	box.call(Vector3(1.6, 0.55, 0.12), Vector3(0.0, 0.2, -0.62), vinyl, _seat_back).rotation.x = -0.12
	box.call(Vector3(1.62, 0.02, 0.13), Vector3(0.0, 0.47, -0.65), dark, _seat_back)


## One of the built models, by its node name.
func part(n: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _parts.get(n)
	return mi


func has_part(n: String) -> bool:
	return _parts.has(n)


# ------------------------------------------------------------ laying things out

## Opens the sheet out to `k` times its size, for a load that wouldn't fit on it. It grows
## from its back edge (the bag stays put) and the camera backs off to keep it framed.
func widen(k: float) -> void:
	_open = k
	_sheet.transform = Transform3D(Basis.from_scale(Vector3(k, 1.0, k)), _opened(Vector3.ZERO))


## Where a point over the sheet goes when it's opened out.
func _opened(p: Vector3) -> Vector3:
	return SHEET_BACK + (p - SHEET_BACK) * _open


## Puts a thing on the groundsheet at `at` (x, z). `r` is the half size of the ring that
## marks it. Things come out of the bag in the order they're laid.
func lay(key: String, thing: Node3D, at: Vector2, r: Vector2) -> void:
	var base := Node3D.new()
	var holder := Node3D.new()
	holder.add_child(thing)
	base.add_child(holder)
	_vp.add_child(base)
	_things[key] = {"base": base, "holder": holder, "at": Vector3(at.x, 0.004, at.y), "r": r, "i": _things.size()}


## Takes a thing off the sheet, or swaps what's there for `thing` (a smaller pile).
func replace(key: String, thing: Node3D) -> void:
	if not _things.has(key):
		return
	var holder: Node3D = _things[key].holder
	for c in holder.get_children():
		c.queue_free()
	if thing:
		holder.add_child(thing)
	else:
		_things[key].base.queue_free()
		_things.erase(key)


## Scales a model (one that hasn't been moved) to fit in a box and stands it at the origin.
static func fitted(model: Node3D, room: Vector3) -> Node3D:
	var root := Node3D.new()
	root.add_child(model)
	var b := ItemView._bounds(root)
	var k := minf(room.x / maxf(b.size.x, 0.001), minf(room.y / maxf(b.size.y, 0.001), room.z / maxf(b.size.z, 0.001)))
	model.scale = Vector3.ONE * k
	model.position = -Vector3(b.get_center().x, b.position.y, b.get_center().z) * k
	return root


## The tent as you carry it: rolled up in its sack, lying along Z with the drawstring end
## toward you, two straps round it.
static func tent_sack() -> Node3D:
	var root := Node3D.new()
	var green := Color(0.24, 0.40, 0.25)
	var strap := Color(0.13, 0.14, 0.13)
	var along := Vector3(PI / 2.0, 0, 0)
	var y := 0.075
	ItemView._add(root, ItemView._cyl(0.075, 0.075, 0.36), Vector3(0, y, 0), green, Vector3.ONE, along)
	ItemView._add(root, ItemView._sph(0.075), Vector3(0, y, -0.18), green, Vector3(1, 1, 0.3))
	ItemView._add(root, ItemView._cyl(0.026, 0.075, 0.05), Vector3(0, y, 0.205), green.darkened(0.08), Vector3.ONE, along)
	ItemView._add(root, ItemView._cyl(0.028, 0.028, 0.012), Vector3(0, y, 0.232), strap, Vector3.ONE, along)      # the cord
	ItemView._add(root, ItemView._cyl(0.045, 0.024, 0.03), Vector3(0, y, 0.252), green.lightened(0.06), Vector3.ONE, along)
	for z in [-0.1, 0.09]:
		ItemView._add(root, ItemView._cyl(0.078, 0.078, 0.022), Vector3(0, y, z), strap, Vector3.ONE, along)
		ItemView._add(root, ItemView._box(Vector3(0.03, 0.012, 0.032)), Vector3(0.02, y + 0.077, z), Color(0.62, 0.62, 0.6))
	return root


## `n` stones heaped up in three layers (the big pack's load starts from a wider bottom).
func stones(n: int) -> Node3D:
	var root := Node3D.new()
	var wide := n > 12
	var layers := [[8, 0.125], [5, 0.068], [1, 0.0], [3, 0.045], [1, 0.0]] if wide else [[6, 0.098], [1, 0.0], [4, 0.055], [1, 0.0]]
	var heights := [0.0, 0.0, 0.0, 0.047, 0.09] if wide else [0.0, 0.0, 0.047, 0.09]
	var i := 0
	for k in layers.size():
		for j in layers[k][0]:
			if i >= n:
				return root
			var s := part("PK_Stone_%d" % (i % 3))
			var a: float = TAU * j / float(layers[k][0]) + 0.2 + k * 0.4
			s.position = Vector3(cos(a), 0, sin(a) * 0.85) * float(layers[k][1]) + Vector3(0, heights[k], 0)
			s.rotation = Vector3(0.12 * sin(i * 2.1), i * 2.4, 0.12 * cos(i * 1.3))
			root.add_child(s)
			i += 1
	return root


## `n` sticks in a loose bundle.
func sticks(n: int) -> Node3D:
	var root := Node3D.new()
	var rows := [7, 6, 5] if n > 12 else [5, 4, 3]
	var i := 0
	for r in rows.size():
		var across: int = mini(rows[r], n - i)
		for k in across:
			var s := part("PK_Stick_%d" % (i % 3))
			s.position = Vector3(0.018 * sin(i * 2.7), 0.010 + r * 0.017, (k - (across - 1) * 0.5) * 0.024)
			s.rotation = Vector3(i * 1.9, 0.09 * sin(i * 3.3) + (PI if i % 2 else 0.0), 0.0)
			root.add_child(s)
			i += 1
	return root


## `n` logs: two (or three) side by side, the rest on top.
func logs(n: int) -> Node3D:
	var root := Node3D.new()
	var base := n if n <= 2 else (2 if n == 3 else 3)
	for i in n:
		var s := part("PK_Log")
		var top := i >= base
		var of := n - base if top else base
		s.position = Vector3(0.012 * sin(i * 2.3), 0.083 if top else 0.0, ((i - base if top else i) - (of - 1) * 0.5) * 0.102)
		s.rotation.y = (PI if i % 2 == 0 else 0.0) + 0.05 * sin(i * 1.9)
		root.add_child(s)
	return root


## The junk you're hauling, each piece cut down to size, three to a row.
func junk(kinds: Array) -> Node3D:
	var root := Node3D.new()
	var rows := ceili(kinds.size() / 3.0)
	var room := 0.125 if rows < 3 else 0.1
	for i in kinds.size():
		var kind := String(kinds[i])
		var m: Node3D = part("PK_Junk_" + kind) if has_part("PK_Junk_" + kind) else PondContent.junk_model(kind)
		var f := fitted(m, Vector3(room, room, room))
		f.position = Vector3((i % 3 - (mini(kinds.size(), 3) - 1) * 0.5) * 0.146, 0, (i / 3 - (rows - 1) * 0.5) * (room + 0.02))
		f.rotation.y = -0.35 + 0.4 * sin(i * 2.3)
		root.add_child(f)
	return root


# ------------------------------------------------------------ moving

static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## Skips to everything laid out (tests, and things added later).
func settle() -> void:
	_t = 10.0
	_g = 1.0 if gear else 0.0
	_from = CAM_GEAR[slot][0]
	_at = CAM_GEAR[slot][1]
	_yaw = float(CAM_GEAR[slot][2]) + turn


## The menu closed: stop drawing (the scene stays until the menu opens again).
func stop() -> void:
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)
	angler.process_mode = Node.PROCESS_MODE_DISABLED


func _process(dt: float) -> void:
	_t += dt
	_g = move_toward(_g, 1.0 if gear else 0.0, dt * 1.5)
	_apply(dt)


func _apply(dt: float) -> void:
	if _cam == null or _ring == null:
		return
	var k := 1.0 - exp(-dt * 7.0)
	if _flap:
		_flap.rotation.x = FLAP_OPEN * _ease(_t / 0.45)
	for key in _things:
		var th: Dictionary = _things[key]
		var f := _ease((_t - 0.22 - float(th.i) * STAGGER) / FLY)
		var base: Node3D = th.base
		base.visible = f > 0.0
		base.position = MOUTH.lerp(th.at, f) + Vector3(0, 0.22 * sin(f * PI), 0)
		base.scale = Vector3.ONE * lerpf(0.25, 1.0, f)
		var on: bool = key == selected and not gear
		var h: Node3D = th.holder
		h.position.y = lerpf(h.position.y, 0.022 + 0.005 * sin(_t * 3.0) if on else 0.0, k)
		h.rotation.y = lerp_angle(h.rotation.y, sin(_t * 1.4) * 0.16 if on else 0.0, k)
	_ring.visible = _things.has(selected) and _t > 0.7 and _g < 0.5
	if _seat_back:
		_seat_back.visible = _g < 0.3   # (out of the way of the angler in the Gear view)
	if _ring.visible:
		var th: Dictionary = _things[selected]
		_ring.position = th.at + Vector3(0, 0.006, 0)
		_ring.scale = Vector3(th.r.x, 0.06, th.r.y)
	# the camera: over the sheet, or up at the angler, a little closer to the slot picked
	var g: Array = CAM_GEAR[slot]
	_from = _from.lerp(g[0], k)
	_at = _at.lerp(g[1], k)
	_yaw = lerp_angle(_yaw, float(g[2]) + turn, k)
	angler.rotation.y = _yaw
	var e := _ease(_g)
	_cam.look_at_from_position(_opened(CAM_PACK[0]).lerp(_from, e), _opened(CAM_PACK[1]).lerp(_at, e))


## Where a thing shows on the canvas.
func on_canvas(key: String) -> Vector2:
	return _cam_point(_things[key].at)


func _cam_point(p: Vector3) -> Vector2:
	return _cam.unproject_position(p) / 3.0


func keys() -> Array:
	return _things.keys()


func place_of(key: String) -> Vector2:
	var p: Vector3 = _things[key].at
	return Vector2(p.x, p.z)
