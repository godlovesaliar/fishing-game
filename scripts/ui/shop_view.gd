class_name ShopView
extends TextureRect
## Inside the bait shop, from the customer's side of the counter (models in
## assets/models/shop/shop.glb, built by tools/blender/build_shop.py). The wall behind the
## counter is a row of display bays on a track; picking another bay slides it along. What
## you take flies off its hook and lands on the counter with a price tag on it. `paying`
## moves the camera to the register and slides your things over to it.
##
## Metres: X along the counter, Y up from its top, +Z toward you.

const BAY := 1.30
## Bottom middle of the bay you're looking at. The wall stands well back, and is built a
## little large to make up for it, so its shelves slide past behind the shopkeep.
const WALL_AT := Vector3(-0.375, -0.336, -0.80)
const WALL_SIZE := 1.2
const REGISTER_AT := Vector3(0.80, 0.0, 0.20)
const KEEP_AT := Vector3(0.74, -1.17, -0.22)   # low enough that the whole head, hat and all, is in the picture
const CHIN_UP := 16.0          # degrees: looking up at you, so the brim doesn't hide the face
const CAM_WALL := [Vector3(0.06, 1.14, 1.60), Vector3(0.06, 0.185, -0.30)]
const CAM_PAY := [Vector3(0.40, 1.02, 1.42), Vector3(0.40, 0.20, -0.05)]
const FLY := 0.42
## Where things sit on the counter: the middle of each place, left to right.
const SPOT_X := [-0.43, -0.296, -0.162, -0.028, 0.106, 0.240, 0.374]
const SPOT_Z := 0.34
const ROD_Z := 0.075
## The coffee end of the counter, at your left: the machine, then where its things stand.
const MACHINE_AT := Vector3(-0.775, 0.0, 0.125)
const COUNTER_AT := {&"coffee": Vector3(-0.590, 0.0, 0.115), &"sandwich": Vector3(-0.690, 0.0, 0.315)}
const COUNTER_TAG := {&"coffee": Vector3(0.055, 0.0, 0.090), &"sandwich": Vector3(0.165, 0.0, 0.055)}   # from each
const ON_COUNTER := -1         # the "bay" of things sold off the counter
## The shopkeep (a placeholder look: any of AnglerLook's rows).
const KEEP_LOOK := {"face": "bruce", "eyes": "Brown", "body": "m", "build": "normal", "skin": "Fair", "hair": "Short", "hair_color": "Gray",
	"beard": "Goatee", "hat": "Cap", "hat_color": "Khaki", "top": "Flannel", "top_color": "Blue",
	"vest": "", "jacket": "", "bottom": "Overalls", "bottom_color": "Duck"}
## Harry, who runs Glen Charlie Baits in the 'Gwam's boathouse (Booker 2026-12-20): skinny,
## glasses (added in _glasses), shaggy gray-white hair, a brushy horseshoe moustache, camo tee and a camo ball cap.
const HARRY_LOOK := {"face": "harry", "eyes": "Blue", "body": "m", "build": "thin", "skin": "Fair", "hair": "Medium", "hair_color": "Gray",
	"beard": "Horseshoe", "hat": "Cap", "hat_color": "Camo", "top": "Tee", "top_color": "Camo",
	"vest": "", "jacket": "", "bottom": "Pants", "bottom_color": "Jeans"}
## Ralph, Harry's brother, at Long Pond (Booker 2026-12-21): a buzz cut, a goatee, no hat or
## glasses, a gray long sleeve with New Hampshire on it (_shirt_print).
const RALPH_LOOK := {"face": "ralph", "eyes": "Blue", "body": "m", "build": "normal", "skin": "Fair", "hair": "Buzz", "hair_color": "Gray",
	"beard": "Goatee", "hat": "", "top": "LongSleeve", "top_color": "Gray",
	"vest": "", "jacket": "", "bottom": "Pants", "bottom_color": "Jeans"}
## Wayne, at Onota (Booker 2026-12-21): heavy, bald, a gray goatee, a Hawaiian shirt.
const WAYNE_LOOK := {"eyes": "Hazel", "body": "m", "build": "heavy", "skin": "Fair", "hair": "", "hair_color": "Gray",
	"beard": "Goatee", "hat": "", "top": "Tee", "top_color": "White",
	"vest": "", "jacket": "", "bottom": "Shorts", "bottom_color": "Khaki"}
const RALPH_AT := Vector3(0.52, -1.13, -0.22)   # out from behind the register, so his shirt shows
const PIKE_AT := Vector3(-0.35, 0.765, -0.66)   # over the bays, left of his head
const PRINT_SIZE := 0.25     # metres across (tools/gen_ralph_shirt.py draws it)
const PRINT_Y := 1.325       # its middle, metres off the floor on the standing model
## The boathouse is a different room: whitewashed boards, a blue-gray counter, cooler light.
const BOATHOUSE_WALL := Color(0.70, 0.82, 0.86)
const BOATHOUSE_COUNTER := Color(0.55, 0.66, 0.78)

var bay := 0
var selected := ""             # key of the thing picked out, on the wall or the counter
var on_counter := false        # `selected` is the one on the counter, not the one on the wall
var paying := false
var keep: Node3D

var _vp: SubViewport
var _cam: Camera3D
var _wall: Node3D              # every bay hangs off this; it slides
var _bays: Array = []          # Node3D per bay
var _ends: Array = []
var _shelf_items := {}         # key -> {holder, at (in the bay), lift, bay, res, tag}
var _counter := {}             # key -> {node, spot, from, t, packs, tag, rod}
var _gone: Array = []          # things on their way back to the wall or into the till
var _drawer: Node3D
var _total: Label3D
var _drawer_out := 0.0
var _t := 0.0
var _p := 0.0                  # 0 the wall .. 1 the register, eased toward `paying`
var _slide := 0.0              # the bay in front, eased toward `bay`
var boathouse := false         # away from home: Harry's shop at the 'Gwam


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


## Sets up the room at `px` canvas size (call with this in the tree).
func setup(px: Vector2) -> void:
	custom_minimum_size = px
	size = px
	boathouse = not GameState.at_home()
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("1f2a30") if boathouse else Color("2a241c")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.80, 0.85, 0.90) if boathouse else Color(0.84, 0.83, 0.80)
	env.environment.ambient_light_energy = 0.25
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()       # the shop's lights, over your shoulder
	sun.rotation_degrees = Vector3(-48, -24, 0)
	sun.light_energy = 0.36
	sun.light_color = Color(0.93, 0.96, 1.0) if boathouse else Color(1.0, 0.95, 0.87)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 5.0
	_vp.add_child(sun)
	var fill := DirectionalLight3D.new()      # a little from the front, for the face under the hat
	fill.rotation_degrees = Vector3(-6, 14, 0)
	fill.light_energy = 0.10
	_vp.add_child(fill)
	_cam = Camera3D.new()
	_cam.fov = 35.0
	_cam.near = 0.05
	_cam.far = 12.0
	_cam.cull_mask = 0xFFFFF     # (people draw on a layer of their own)
	_vp.add_child(_cam)
	_wall = Node3D.new()
	_wall.position = WALL_AT
	_wall.scale = Vector3.ONE * WALL_SIZE
	_vp.add_child(_wall)
	for i in 3:
		var c := ShopPacks.part("SH_Counter")
		c.position = Vector3((i - 1) * BAY, 0, 0)
		_vp.add_child(c)
		if boathouse:
			_tint(c, BOATHOUSE_COUNTER)
	for x in [-1, -2, 1, 2]:      # plain wall either side of the bays
		var blank := ShopPacks.part("SH_Board")
		blank.position.x = x * BAY
		_wall.add_child(blank)
		if boathouse:
			_tint(blank, BOATHOUSE_WALL)
			if x == -1:
				_boat_gear(blank)
		if x > 0:
			_ends.append(blank)
	var till := ShopPacks.part("SH_Register")
	till.position = REGISTER_AT
	till.rotation.y = -0.22
	_vp.add_child(till)
	_drawer = ShopPacks.part("SH_Drawer")
	till.add_child(_drawer)
	_total = _print("", 0.030, Color("a8d8a0"))
	_total.shaded = false
	_total.position = Vector3(0, 0.267, 0.0175)
	till.add_child(_total)
	_coffee_machine()
	var bell := ShopPacks.part("SH_Bell")
	bell.position = Vector3(0.45, 0, 0.09)
	_vp.add_child(bell)
	keep = load("res://scripts/iso/angler.gd").new()
	keep.scale = Vector3.ONE * (Angler.RIG_HEIGHT / Angler.HEIGHT)
	keep.position = KEEP_AT
	_vp.add_child(keep)
	keep.remove_from_group("angler")     # (your own new clothes don't go on the shopkeep)
	var ralph := GameState.map_id == Story.LONG_POND
	var wayne := GameState.map_id == Story.ONOTA
	keep.restyle(AnglerLook.complete((RALPH_LOOK if ralph else WAYNE_LOOK if wayne else HARRY_LOOK) if boathouse else KEEP_LOOK))
	if ralph:
		keep.position = RALPH_AT
		_shirt_print(keep)
		if Story.active() and Story.flag("pike_up"):
			_pike_mount()
	elif wayne:
		keep.position = RALPH_AT
		_shirt_print(keep, "Top_Tee", "shirt_wayne", 0.9, true)
	elif boathouse:
		_glasses(keep)
	if boathouse:
		_rental_sign()
	_chin_up(keep)
	keep.play("idle", 0.0)
	if keep.rod:
		for m in keep.rod.find_children("*", "VisualInstance3D", true, false):
			(m as VisualInstance3D).layers = 0
	_apply(0.0)


## Multiplies a shop part's colours by `col` (its own copy of each material).
func _tint(mi: MeshInstance3D, col: Color) -> void:
	if mi.material_override is BaseMaterial3D:
		var o := (mi.material_override as BaseMaterial3D).duplicate() as BaseMaterial3D
		o.albedo_color *= col
		mi.material_override = o
		return
	for i in mi.get_surface_override_material_count():
		var m := mi.get_active_material(i)
		if m is BaseMaterial3D:
			var c := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
			c.albedo_color *= col
			mi.set_surface_override_material(i, c)


func _solid(parent: Node3D, mesh: Mesh, at: Vector3, col: Color, rough := 0.8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	mi.material_override = m
	mi.position = at
	parent.add_child(mi)
	return mi


## Tips the head back in the standing clip (this angler's own copy of it).
func _chin_up(who: Node3D) -> void:
	var a: Animation = who.anim.get_animation("a/idle")
	var turn := Quaternion(Vector3.RIGHT, deg_to_rad(-CHIN_UP))
	for i in a.get_track_count():
		if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and String(a.track_get_path(i)).ends_with("mixamorig_Head"):
			for k in a.track_get_key_count(i):
				a.track_set_key_value(i, k, (a.track_get_key_value(i, k) as Quaternion) * turn)


## The print on Ralph's shirt: his own copy of the shirt's mesh, with where each point falls
## on the picture worked out from the front. `all_over` prints the whole shirt (Wayne's).
func _shirt_print(who: Node3D, part := "Top_LongSleeve", art := "shirt_ralph", across := PRINT_SIZE, all_over := false) -> void:
	var mi: MeshInstance3D = who.model.parts[part]
	var a := mi.mesh.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var out: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var place := PackedFloat32Array()
	for i in at.size():
		place.append_array([at[i].x / across + 0.5, (PRINT_Y - at[i].y) / across + 0.5, 1.0 if all_over or out[i].z > 0.0 else 0.0])
	a[Mesh.ARRAY_CUSTOM0] = place
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mi.mesh = m
	var mat := mi.material_override as ShaderMaterial
	mat.set_shader_parameter("print_tex", load("res://assets/models/angler/tex/%s.png" % art))
	mat.set_shader_parameter("print_on", 1.0)


## The big mounted pike that turns up on Ralph's wall once the chart's done.
func _pike_mount() -> void:
	var m := Node3D.new()
	m.position = PIKE_AT
	_vp.add_child(m)
	_cam.fov = 39.0   # (stood back a step, so it's in the picture)
	var board := BoxMesh.new()
	board.size = Vector3(0.98, 0.21, 0.025)
	_solid(m, board, Vector3.ZERO, Color(0.36, 0.23, 0.13), 0.6)
	var fish := ItemView.model_for(DB.species[&"northern_pike"])
	m.add_child(fish)
	var box := AABB()
	var first := true
	for mi in fish.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (fish.global_transform.affine_inverse() * mi.global_transform) * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var k := 0.88 / maxf(box.size.x, maxf(box.size.y, box.size.z))
	fish.scale *= k
	fish.position = Vector3(0, 0, 0.05) - fish.basis * box.get_center()


## Wire glasses on the keeper's head, measured off this face: a ring round each eye.
func _glasses(who: Node3D) -> void:
	var sk: Skeleton3D = who.skeleton
	var mount := BoneAttachment3D.new()
	mount.bone_name = "mixamorig_Head"
	sk.add_child(mount)
	var head := Node3D.new()      # (the head is bigger than life: AnglerStyle)
	head.scale = AnglerStyle.of(mount.bone_name)
	mount.add_child(head)
	var frame := Color(0.12, 0.11, 0.10)
	# the eye on one side, in the head's own frame: its middle, and how far forward it comes
	var into: Transform3D = who.model.life_rest(mount.bone_name).affine_inverse()
	var mid := Vector3.ZERO
	var n := 0
	var front := -INF
	for v in (who.model.parts["Body_Eyes"] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var q: Vector3 = into * v
		if q.x > 0.0:
			mid += q
			n += 1
			front = maxf(front, q.z)
	mid /= maxi(n, 1)
	var z := front + 0.014
	for side in [-1, 1]:
		var ring := TorusMesh.new()
		ring.inner_radius = 0.0225
		ring.outer_radius = 0.0265
		ring.rings = 16
		ring.ring_segments = 6
		var r := _solid(head, ring, Vector3(side * mid.x, mid.y - 0.002, z), frame, 0.4)
		r.rotation.x = PI / 2
		var arm := BoxMesh.new()
		arm.size = Vector3(0.007, 0.007, 0.13)
		_solid(head, arm, Vector3(side * (mid.x + 0.028), mid.y + 0.004, z - 0.065), frame, 0.4)
	var bridge := BoxMesh.new()
	bridge.size = Vector3(maxf(mid.x * 2.0 - 0.046, 0.008), 0.006, 0.006)
	_solid(head, bridge, Vector3(0, mid.y + 0.006, z), frame, 0.4)


## Boathouse things on the plain wall left of the first bay: a life ring and crossed oars.
func _boat_gear(board: Node3D) -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.10
	ring.outer_radius = 0.15
	var lr := _solid(board, ring, Vector3(0.25, 0.62, 0.06), Color(0.95, 0.40, 0.14))
	lr.rotation.x = PI / 2
	for i in 4:                     # white bands
		var band := BoxMesh.new()
		band.size = Vector3(0.06, 0.054, 0.054)
		var b := _solid(lr, band, Vector3(cos(i * PI / 2 + PI / 4) * 0.125, 0, sin(i * PI / 2 + PI / 4) * 0.125), Color(0.95, 0.95, 0.93))
		b.rotation.y = -(i * PI / 2 + PI / 4)
	for side in [-1, 1]:
		var oar := Node3D.new()
		oar.position = Vector3(-0.25, 0.55, 0.05)
		oar.rotation.z = side * 0.5
		board.add_child(oar)
		var shaft := CylinderMesh.new()
		shaft.top_radius = 0.012
		shaft.bottom_radius = 0.012
		shaft.height = 0.80
		_solid(oar, shaft, Vector3.ZERO, Color(0.72, 0.56, 0.36))
		var blade := BoxMesh.new()
		blade.size = Vector3(0.07, 0.20, 0.012)
		_solid(oar, blade, Vector3(0, -0.46, 0), Color(0.72, 0.56, 0.36))


## The shop's coffee, on the counter with a ring or two where the pot's been put down.
func _coffee_machine() -> void:
	var m := CoffeeKit.machine()
	m.position = MACHINE_AT
	m.rotation.y = 0.22
	m.scale = Vector3.ONE * 0.92
	_vp.add_child(m)
	var marks := Node3D.new()
	_vp.add_child(marks)
	for r in [[Vector3(-0.490, 0.0, 0.265), 0.046], [Vector3(-0.445, 0.0, 0.300), 0.030]]:
		var ring := TorusMesh.new()
		ring.inner_radius = r[1] - 0.0045
		ring.outer_radius = r[1]
		ring.rings = 28
		ring.ring_segments = 4
		var mark := _solid(marks, ring, r[0], Color(0.16, 0.08, 0.03, 0.55), 0.6)
		(mark.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mark.scale.y = 0.15
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Things sold off the counter, in little piles by the coffee machine. `entries` as in stock().
func stock_counter(entries: Array) -> void:
	var top := Node3D.new()
	_vp.add_child(top)
	for i in entries.size():
		var e: Dictionary = entries[i]
		var at: Vector3 = COUNTER_AT.get(e.res.id, Vector3(-0.60 + i * 0.15, 0.0, 0.40))
		var m := _food_pile(top, e.res, at)
		var holder := Node3D.new()
		holder.position = at + _pile_top
		holder.add_child(m)
		top.add_child(holder)
		var tg := ShopPacks.part("SH_Tag")
		tg.position = at + (COUNTER_TAG.get(e.res.id, Vector3(0.0, 0.0, 0.115)) as Vector3)
		tg.rotation.y = 0.10
		top.add_child(tg)
		var l := _print(String(e.tag), 0.026, Color("3a2c22"))
		l.rotation.x = -PI / 2.0
		l.position = Vector3(0.006, 0.0032, 0.0)
		tg.add_child(l)
		_shelf_items[e.key] = {"holder": holder, "at": holder.position, "spot": Vector2(wall_x(at.x), 0.0), "zoom": 1.12, "lift": 0.0, "bay": ON_COUNTER, "res": e.res, "tag": l, "boxes": []}


## A small chalkboard on the counter, left end: the boat rental prices.
func _rental_sign() -> void:
	var sign := Node3D.new()
	sign.position = Vector3(-1.10, 0.0, 0.10)
	sign.rotation.y = 0.25
	_vp.add_child(sign)
	var board := BoxMesh.new()
	board.size = Vector3(0.36, 0.24, 0.015)
	var b := _solid(sign, board, Vector3(0, 0.15, 0), Color(0.16, 0.19, 0.17))
	b.rotation.x = -0.18
	var words := _print("BOAT RENTALS\nJON BOAT $%d\nCANOE $%d" % [Story.RENT_PRICE[&"jon"], Story.RENT_PRICE[&"canoe"]], 0.034, Color(0.94, 0.94, 0.90))
	words.shaded = false
	words.position = Vector3(0, 0.15, 0.010)
	words.rotation.x = -0.18
	sign.add_child(words)


## Printed text standing in the scene, `h` metres tall.
func _print(s: String, h: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = s
	l.font = UiTheme.stamp_font()
	l.font_size = 96
	l.pixel_size = h / 96.0
	l.modulate = col
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return l


# ------------------------------------------------------------ stocking the wall

## Fills the next bay. `entries` are {key, res, tag}; `style` is how the bay is fitted out:
## "pegs", "shelves", "rods" (a rack, with a shelf for reels) or "rail" (clothes).
func stock(entries: Array, style: String) -> void:
	var b := Node3D.new()
	b.position.x = _bays.size() * BAY
	_wall.add_child(b)
	_bays.append(b)
	var board := ShopPacks.part("SH_Board")
	b.add_child(board)
	if boathouse:
		_tint(board, BOATHOUSE_WALL)
	for i in _ends.size():        # plain wall carries on past the last bay
		(_ends[i] as Node3D).position.x = (_bays.size() + i) * BAY
	match style:
		"pegs":
			_rows(b, entries, [0.86, 0.43] if entries.size() > 4 else [0.68], true)
		"rail":
			_rows(b, entries, [0.84], true)
		"rods":
			var rods := entries.filter(func(e): return e.res is RodData)
			var rack := ShopPacks.part("SH_Rack")
			rack.position = Vector3(-0.12, 0.02, 0)
			rack.scale.x = 0.80
			b.add_child(rack)
			for i in rods.size():
				var m := Node3D.new()
				var r := ItemView.model_for(rods[i].res)
				r.rotation = Vector3(0, 0, PI / 2.0)      # stood on its butt, reel toward you
				m.add_child(r)
				var f := PackView.fitted(m, Vector3(0.2, 0.82, 0.2))
				_put(b, rods[i], f, Vector3(-0.54 + i * 0.84 / maxf(rods.size() - 1, 1), 0.05, 0.085), 0.0, 0.02, 0.05)
			var rest := entries.filter(func(e): return not e.res is RodData)
			var n := maxi(1, ceili(rest.size() / 1.0))
			for i in rest.size():
				var s := ShopPacks.part("SH_Shelf")
				s.scale.x = 0.19
				var y := lerpf(0.56, 0.12, i / maxf(n - 1, 1.0))
				s.position = Vector3(0.50, y, 0)
				b.add_child(s)
				_put(b, rest[i], ShopPacks.make(rest[i].res, Vector3(0.22, 0.24, 0.16)), Vector3(0.50, y, 0.10), 0.0, y - 0.008, y)
		_:
			var ys := [0.52, 0.12] if entries.size() > 4 else [0.28]
			for y in ys:
				var s := ShopPacks.part("SH_Shelf")
				s.position.y = y
				b.add_child(s)
			_rows(b, entries, ys, false)


func _rows(b: Node3D, entries: Array, ys: Array, hang: bool) -> void:
	var first := ceili(entries.size() / float(ys.size()))
	if ys.size() > 1:            # (a new row where the packaging changes)
		for i in range(1, entries.size()):
			if ShopPacks.kind_for(entries[i].res) != ShopPacks.kind_for(entries[i - 1].res):
				first = i
				break
	for i in entries.size():
		var row := 0 if i < first else 1
		var n: int = first if row == 0 else entries.size() - first
		var k := i - row * first
		var x := (k - (n - 1) * 0.5) * minf(1.14 / n, 0.33)
		var res: Resource = entries[i].res
		var y: float = ys[row]
		if not hang:
			if res is FoodData:
				_put(b, entries[i], _food_pile(b, res, Vector3(x, y + 0.002, 0.095)), Vector3(x, y + 0.002, 0.095) + _pile_top, 0.0, y - 0.008, y)
				continue
			var m := _sized(ShopPacks.make(res, Vector3(0.2, 0.105 if res.id == &"coffee_grounds" else 0.2, 0.14)), Vector2(1.06 / n, 0.30))
			var line := res is LineData
			if line and res.line_type != "mono":
				m.rotation.x = -0.16                 # tipped back so its label faces you
			var kind := ShopPacks.kind_for(res)
			if kind == "box":                        # propped up at the back, to show the stamp on its lid
				m.rotation.x = 0.36
				m.position.y = ItemView._bounds(m).end.z * tan(0.36)
				m.position.z = -0.042                # (off the price; it only needs lid room once it's picked out)
			_put(b, entries[i], m, Vector3(x, y + 0.002, 0.03 if kind != "" else 0.095), 0.0, y - 0.008, y)
			continue
		# on a hook: a couple more of the same hanging behind the one you'd take
		var peg := ShopPacks.part("SH_Peg")
		peg.position = Vector3(x, y, 0)
		b.add_child(peg)
		var room := Vector2(minf(1.02 / n, 0.42), 0.36 if ys.size() > 1 else 0.62)
		var m := _sized(ShopPacks.make(res, Vector3(0.3, 0.4, 0.08)), room)
		var top := ItemView._bounds(m).end.y
		var drop := top - 0.012
		var packed := ShopPacks.hangs(ShopPacks.kind_for(res))
		if packed and not entries[i].get("last", false):
			var behind := _sized(ShopPacks.make(res, Vector3.ONE, false), room)
			behind.position = Vector3(x + 0.004, y - drop, 0.012)
			behind.rotation.z = 0.02 * sin(i * 2.7)
			b.add_child(behind)
		_put(b, entries[i], m, Vector3(x, y - drop, 0.062 if packed else 0.05), 0.0, y - drop - 0.026, y)


var _pile_top := Vector3.ZERO      # where the last pile's loose one goes, from its middle

## Food is small next to the camp gear, so it's put out in piles: cans in a pyramid, bags
## and sandwiches in threes. Builds all but the one you'd take, and returns that one.
func _food_pile(b: Node3D, res: Resource, at: Vector3) -> Node3D:
	var one := {&"canned_stew": Vector3(0.084, 0.10, 0.084), &"trail_mix": Vector3(0.125, 0.15, 0.08), &"coffee": Vector3(0.07, 0.11, 0.07)}.get(res.id, Vector3(0.125, 0.07, 0.125)) as Vector3
	var sz := ItemView._bounds(ShopPacks.make(res, one)).size
	var spots := []
	match res.id:
		&"canned_stew":
			for row in 3:
				for k in 3 - row:
					spots.append(Vector3((k - (2 - row) * 0.5) * (sz.x + 0.003), row * sz.y, 0.004 * sin(row * 2.0 + k)))
		&"trail_mix":
			spots = [Vector3(-0.062, 0, -0.045), Vector3(0.064, 0, -0.040), Vector3(0.004, 0, 0.035)]
		&"coffee":   # cups in a row (they don't stack)
			spots = [Vector3(-0.06, 0, -0.02), Vector3(0.06, 0, -0.025), Vector3(0.0, 0, 0.03)]
		_:
			spots = [Vector3(-0.068, 0, -0.01), Vector3(0.068, 0, 0.0), Vector3(0.0, sz.y, -0.004)]
	_pile_top = spots.pop_back()
	for i in spots.size():
		var m := ShopPacks.make(res, one)
		m.position = at + spots[i]
		m.rotation.y = 0.22 * sin(i * 2.3 + 0.6)
		b.add_child(m)
	return ShopPacks.make(res, one)


## Scaled so it fills `room` (width, height), up to half as big again as it's built.
func _sized(m: Node3D, room: Vector2) -> Node3D:
	var b := ItemView._bounds(m)
	var root := Node3D.new()
	root.add_child(m)
	m.scale = Vector3.ONE * minf(1.5, minf(room.x / b.size.x, room.y / b.size.y))
	return root


## One thing on show at `at` (its bottom middle), with its price at height `tag_y`, in the
## row (hook or shelf) at `row_y`. Small things come up bigger when they're picked out.
func _put(b: Node3D, e: Dictionary, m: Node3D, at: Vector3, turn: float, tag_y: float, row_y: float) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = turn
	holder.add_child(m)
	b.add_child(holder)
	var card := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.074, 0.032, 0.002)
	card.mesh = bm
	card.material_override = ItemView._mat(Color("e9e0c8"), 0.9)
	var z := 0.204 if is_equal_approx(tag_y, row_y - 0.008) else 0.085    # on the shelf's lip, or the board
	if e.res is RodData:
		z = 0.112
	var mid := at.x - (_pile_top.x if e.res is FoodData else 0.0)
	card.position = Vector3(mid, tag_y + (0.0 if z > 0.2 else 0.004), z)
	b.add_child(card)
	var l := _print(String(e.tag), 0.030, Color("3a2c22"))
	l.position.z = 0.0016
	card.add_child(l)
	var b_sz := ItemView._bounds(holder).size
	var zoom := clampf(0.21 / maxf(b_sz.x, b_sz.y), 1.10, 2.0)
	_shelf_items[e.key] = {"holder": holder, "at": at, "spot": Vector2(mid, row_y), "zoom": zoom, "lift": 0.0, "bay": _bays.size() - 1, "res": e.res, "tag": l,
		"boxes": holder.find_children("*", "BaitBox", true, false)}


## Rewrites a price on the wall ("Owned").
func retag(key: String, s: String) -> void:
	if _shelf_items.has(key):
		(_shelf_items[key].tag as Label3D).text = s


func wall_keys(of_bay: int) -> Array:
	return _shelf_items.keys().filter(func(k): return _shelf_items[k].bay == of_bay)


## Where a thing is for moving between them: across its bay, and the height of the row it's
## in (the hook or shelf, however far down it hangs).
func place_of(key: String) -> Vector2:
	return _shelf_items[key].spot


## A point along the counter, measured across the bay behind it.
func wall_x(x: float) -> float:
	return (x - WALL_AT.x) / WALL_SIZE


# ------------------------------------------------------------ the counter

func free_spot() -> int:
	for i in SPOT_X.size():
		if not _counter.values().any(func(c): return c.spot == i and not c.rod):
			return i
	return -1


## Takes `n` (the new count) of a thing to the counter; `tag` goes on its price tag.
func take(key: String, n: int, tag: String) -> void:
	var it: Dictionary = _shelf_items[key]
	var from: Transform3D = _global(it.holder)
	var c: Dictionary
	if _counter.has(key):
		c = _counter[key]
	else:
		var rod: bool = it.res is RodData
		var spot := _counter.values().filter(func(o): return o.rod).size() if rod else free_spot()
		c = {"spot": spot, "rod": rod, "packs": [], "tag": null, "node": Node3D.new(), "lift": 0.0, "x": SPOT_X[maxi(spot, 0)]}
		_vp.add_child(c.node)
		c.node.position = _spot_at(c, 0.0)
		var tg := ShopPacks.part("SH_Tag")
		var l := _print("", 0.026, Color("3a2c22"))
		l.rotation.x = -PI / 2.0
		l.position = Vector3(0.006, 0.0032, 0.0)
		tg.add_child(l)
		c.node.add_child(tg)
		c.tag = tg
		_counter[key] = c
	var res: Resource = it.res
	var m: Node3D
	if c.rod:
		m = Node3D.new()
		m.add_child(ItemView.model_for(res))
		m = PackView.fitted(m, Vector3(0.95, 0.2, 0.2))
	else:
		m = ShopPacks.make(res, Vector3(0.11, 0.10, 0.11) if res is FoodData else Vector3(0.155, 0.15, 0.15))
	var holder := Node3D.new()
	holder.add_child(m)
	c.node.add_child(holder)
	var boxes := holder.find_children("*", "BaitBox", true, false)     # (the lid tucks shut on the way)
	if boxes:
		m.scale *= 0.80                    # (so it keeps to its own place on the counter)
	var i: int = c.packs.size()
	var lies := _lies(res)
	var rest := Transform3D()
	var b := ItemView._bounds(holder)
	var deep := b.size.z
	if lies:          # on its back, its print to you
		rest.basis = Basis(Vector3.UP, 0.10 * sin(i * 2.0 + c.spot * 1.7)) * Basis(Vector3.RIGHT, -PI / 2.0)
		rest.origin = Vector3(0.004 * sin(i * 3.0), -b.position.z + 0.002, b.size.y * 0.5)
		rest.origin.y += i * deep * 0.92
	else:
		rest.basis = Basis(Vector3.UP, 0.12 * sin(c.spot * 2.1))
		rest.origin = Vector3(0, 0.001 + i * b.size.y * 0.97, 0)
		if i > 0 and _tall(b.size):        # tall things stand in front of one another
			rest.origin = Vector3(0.014 * i, 0.001, 0.05 * i)
	c.packs.append({"holder": holder, "rest": rest, "from": (c.node as Node3D).transform.affine_inverse() * from, "t": 0.0, "boxes": boxes, "lid": it.boxes[0].open if it.boxes else 0.0})
	(c.tag.get_child(0) as Label3D).text = tag
	var front := b.size.y * 0.5 if lies else b.end.z
	c.tag.position = Vector3(0.0, 0.0, front + 0.028 + (0.05 * i if not lies and _tall(b.size) else 0.0))
	if c.rod:
		c.tag.position = Vector3(-0.38, 0.0, 0.05)
	c.tag.rotation.y = 0.08


func _tall(sz: Vector3) -> bool:
	return sz.y > 0.095


func _lies(res: Resource) -> bool:
	return ShopPacks.hangs(ShopPacks.kind_for(res)) or ShopPacks.kind_for(res) == "linebox" or (res is GearData and res.category == "clothing")


## Puts one back on the wall (`n` is how many are left on the counter).
func put_back(key: String, n: int, tag: String) -> void:
	if not _counter.has(key):
		return
	var c: Dictionary = _counter[key]
	var p: Dictionary = c.packs.pop_back()
	var h: Node3D = p.holder
	var at := _global(h)
	h.get_parent().remove_child(h)
	_vp.add_child(h)
	h.transform = at
	_gone.append({"node": h, "from": at, "to": _global(_shelf_items[key].holder), "t": 0.0, "arc": 0.12})
	if n <= 0:
		c.node.queue_free()
		_counter.erase(key)
	else:
		(c.tag.get_child(0) as Label3D).text = tag


## Everything on the counter goes over the register to the shopkeep, and the till opens.
func ring_up() -> void:
	_drawer_out = 1.0
	var k := 0
	for key in _counter:
		var c: Dictionary = _counter[key]
		var node: Node3D = c.node
		_gone.append({"node": node, "from": node.transform, "to": Transform3D(Basis.from_scale(Vector3.ONE * 0.6), Vector3(0.80, 0.02, -0.04)), "t": -0.08 * k, "arc": 0.14})
		c.tag.visible = false
		k += 1
	_counter.clear()


func shut_till() -> void:
	_drawer_out = 0.0


## Your fish, laid on the counter and handed over.
func show_fish(species: Array) -> void:
	for i in mini(species.size(), 5):
		var side := Node3D.new()
		var m := ItemView.model_for(species[i])
		m.rotation.x = -PI / 2.0
		side.add_child(m)
		var f := PackView.fitted(side, Vector3(0.30, 0.1, 0.2))
		_vp.add_child(f)
		var from := Transform3D(Basis(), Vector3(-0.2 + i * 0.06, 0.02, 0.62))
		_gone.append({"node": f, "from": from, "to": Transform3D(Basis.from_scale(Vector3.ONE * 0.7), Vector3(0.80, 0.02, -0.04)), "t": -0.12 * i, "arc": 0.10, "slow": 2.0})
		f.transform = from


func set_total(s: String) -> void:
	_total.text = s


func counter_keys() -> Array:
	var keys := _counter.keys()
	keys.sort_custom(func(a, b): return _counter[a].node.position.x < _counter[b].node.position.x)
	return keys


func counter_x(key: String) -> float:
	return _counter[key].node.position.x


# ------------------------------------------------------------ moving

static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _global(n: Node3D) -> Transform3D:
	return n.global_transform


func _spot_at(c: Dictionary, p: float) -> Vector3:
	if c.rod:
		return Vector3(-0.28 + 0.42 * p, 0.0, ROD_Z + 0.055 * c.spot)
	var x: float = c.x
	return Vector3(lerpf(x, 0.41 + (x - 0.355) * 0.74, p), 0.0, SPOT_Z - 0.16)


## Skips to where everything's going (tests).
func settle() -> void:
	_slide = bay
	_p = 1.0 if paying else 0.0
	for c in _counter.values():
		for p in c.packs:
			p.t = 1.0


## The menu closed: stop drawing.
func stop() -> void:
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)
	keep.process_mode = Node.PROCESS_MODE_DISABLED


func _process(dt: float) -> void:
	_t += dt
	_p = move_toward(_p, 1.0 if paying else 0.0, dt * 1.7)
	_apply(dt)


func _apply(dt: float) -> void:
	var k := 1.0 - exp(-dt * 8.0)
	_slide = lerpf(_slide, bay, 1.0 - exp(-dt * 7.0))
	_wall.position.x = WALL_AT.x - _slide * BAY * WALL_SIZE
	for i in _bays.size():
		(_bays[i] as Node3D).visible = absf(i - _slide) < 2.1
	for key in _shelf_items:
		var it: Dictionary = _shelf_items[key]
		var on: bool = key == selected and not paying and not on_counter
		it.lift = lerpf(it.lift, 1.0 if on else 0.0, k)
		var h: Node3D = it.holder
		h.position = it.at + (Vector3(0, 0.035, 0.03) if it.bay == ON_COUNTER else Vector3(0, -0.015, 0.15)) * it.lift
		h.rotation.y = sin(_t * 1.5) * 0.22 * it.lift
		h.scale = Vector3.ONE * lerpf(1.0, it.zoom, it.lift)
		for bx in it.boxes:              # (opens up to show you what's in it)
			bx.open = it.lift
	var e := _ease(_p)
	for key in _counter:
		var c: Dictionary = _counter[key]
		c.lift = lerpf(c.lift, 1.0 if key == selected and on_counter and not paying else 0.0, k)
		c.node.position = _spot_at(c, e) + Vector3(0, 0.035, 0.0) * c.lift
		for p in c.packs:
			p.t = minf(p.t + dt / FLY, 1.0)
			var f := _ease(p.t)
			var tr: Transform3D = (p.from as Transform3D).interpolate_with(p.rest, f)
			tr.origin += Vector3(0, 0.16 * sin(f * PI), 0)
			p.holder.transform = tr
			for bx in p.boxes:
				bx.open = float(p.lid) * (1.0 - f)
		c.tag.visible = c.packs.is_empty() or c.packs[0].t > 0.8
	for g in _gone.duplicate():
		g.t += dt / (FLY * float(g.get("slow", 1.0)))
		var f := _ease(g.t)
		var tr: Transform3D = (g.from as Transform3D).interpolate_with(g.to, f)
		tr.origin += Vector3(0, float(g.arc) * sin(f * PI), 0)
		g.node.transform = tr
		if g.t >= 1.0:
			g.node.queue_free()
			_gone.erase(g)
	for s in get_tree().get_nodes_in_group("shop_swim") if is_inside_tree() else []:
		s.rotation.y += dt * float(s.get_meta("pace", 0.5))
	_drawer.position.z = lerpf(_drawer.position.z, 0.13 * _drawer_out, k)
	# the shopkeep keeps half an eye on what you're looking at
	var look := 0.0
	if not paying and not on_counter and _shelf_items.has(selected):
		look = -0.30
	keep.rotation.y = lerp_angle(keep.rotation.y, -0.25 + look, 1.0 - exp(-dt * 2.5))
	_cam.look_at_from_position((CAM_WALL[0] as Vector3).lerp(CAM_PAY[0], e), (CAM_WALL[1] as Vector3).lerp(CAM_PAY[1], e))
