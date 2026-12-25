class_name CookView
extends StageView
## The cooking menu's 3D scene: down low by your fire ring, in the real world (StageView),
## looking past the fire from where you stood. The ring of stones and the fire in it are
## in the middle (a grate over it once you have a cook kit). Your kept fish lie on a flat
## rock to the left, your cooked fish at its front edge, your bread and fish sandwiches
## beside it; your logs and sticks are stacked on the right. Picking something lifts it
## and rings it in pencil, as in the Pack view. Cooking moves a fish onto the grate,
## where it sizzles and browns, then back onto the rock, cooked. A cooked fish is eaten
## (it lifts away toward you) or laid in bread for a fish sandwich.
##
## Stage metres: X across, Z toward the camera, the ground at y 0. The pack's stones,
## logs and sticks are reused from assets/models/pack/pack.glb.

const RING_R := 0.30
const GRATE_Y := 0.2
const ROCK_AT := Vector3(-0.70, 0.0, 0.14)
const ROCK_TOP := 0.06
const ROCK_R := Vector2(0.36, 0.29)
## Low, looking over the fire: the far side of the clearing, trees and water show behind.
const CAM := [Vector3(-0.05, 0.78, 1.35), Vector3(-0.08, 0.04, -0.1)]
const FOV := 44.0
## Seconds: onto the grate, cooking, back to the rock; eaten; into bread.
const T_ON := 0.45
const T_COOK := 1.5
const T_OFF := 0.6
const T_EAT := 0.6
const T_SANDWICH := 0.8
const BROWN := Color(0.35, 0.2, 0.08)
const BROWN_A := 0.55
## Where a sandwich is put together, by the loaf.
const BREAD_AT := Vector3(-0.16, 0.0, 0.56)
## The coffee pot (its mug in front of it) and the bag of grounds (x, z).
const COFFEE_AT := Vector2(0.05, 0.50)
const GROUNDS_AT := Vector2(0.215, 0.53)
const MUG_AT := Vector3(-0.115, 0.0, 0.055)   # from the pot
## Seconds: onto the fire, perking, off it, poured, drunk.
const T_BREW := [0.5, 2.4, 0.5, 1.1, 0.7]

const Campfire := preload("res://scripts/iso/campfire.gd")

var _fire_root: Node3D
var _light: OmniLight3D
var _dirt_light: OmniLight3D   # the same, for the ground patches
var _grate_root: Node3D       # (no shadows from the grate: by the fire they'd cover the ground)
var _lit := false
var _rock_y := ROCK_TOP
var _job := {}               # {node, segs: [[seconds, Callable(k)]], i, t, done, extra}


## `at`: the ring on the map; `from`: where you stand (the camera's side of it).
func setup(px: Vector2, at := Vector2.ZERO, from := Vector2.ZERO) -> void:
	var d := from - at
	var yaw := atan2(d.x, d.y) if d.length() > 0.05 else 0.0
	open_stage(px, at, yaw, CAM, FOV, 0.6)
	_ground()
	_stone_ring()
	_rock()
	_fire_root = Node3D.new()
	stage.add_child(_fire_root)
	if GameState.has_gear(&"cook_kit"):
		_grate()
	keep_clear(Vector3(0, 0.3, 0), Vector2(0.36, 0.5))
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.62, 0.3)
	_light.shadow_enabled = true
	add_light(_light, Vector3(0, 0.32, 0), 2.6)
	# the bare dirt gets its firelight from a twin that casts no shadows (see PATCH_LAYER)
	_dirt_light = OmniLight3D.new()
	_dirt_light.light_color = _light.light_color
	add_light(_dirt_light, Vector3(0, 0.4, 0), 2.6)
	_dirt_light.light_cull_mask = PATCH_LAYER


# ------------------------------------------------------------ the campsite

func _ground() -> void:
	var dirt := pal_col("path").darkened(0.15)
	if snow() > 0.5:
		dirt = Color(0.45, 0.4, 0.36)   # trodden slush round the fire
	ground_patch(Vector2(-0.15, 0.1), Vector2(1.35, 1.0), dirt, dirt.lerp(pal_col("grass"), 0.5))
	ground_patch(Vector2.ZERO, Vector2(RING_R + 0.02, RING_R + 0.02), Color(0.16, 0.15, 0.14), Color(0.22, 0.2, 0.18), 0.01)   # ash
	# a few bits of charcoal kicked out of the ring
	for i in 6:
		var a := _rng.randf() * TAU
		var p := Vector2(cos(a), sin(a)) * _rng.randf_range(RING_R + 0.08, RING_R + 0.3)
		var b := BoxMesh.new()
		b.size = Vector3(0.025, 0.012, 0.018) * _rng.randf_range(0.8, 1.5)
		var mi := _mesh(b, Vector3(p.x, gy(p.x, p.y) + 0.006, p.y), Color(0.08, 0.07, 0.07))
		mi.rotation.y = _rng.randf() * TAU
	scatter(Vector2(-2.6, -2.6), Vector2(2.6, 1.1), [
		[Vector2.ZERO, RING_R + 0.25], [Vector2(ROCK_AT.x, ROCK_AT.z), 0.5], [Vector2(-0.42, 0.55), 0.22],
		[Vector2(BREAD_AT.x, BREAD_AT.z), 0.15], [COFFEE_AT, 0.17], [GROUNDS_AT, 0.1], [Vector2(0.64, -0.06), 0.25], [Vector2(0.62, 0.4), 0.2],
		[Vector2(0.36, 0.58), 0.15], [Vector2(0.0, 1.3), 0.75]])


func _stone_ring() -> void:
	for i in 11:
		var a := TAU * i / 11.0 + 0.2
		var s := part("PK_Stone_%d" % (i % 3))
		s.scale = Vector3.ONE * 1.9
		var p := Vector2(cos(a), sin(a)) * RING_R
		s.position = Vector3(p.x, gy(p.x, p.y), p.y)
		s.rotation = Vector3(0.1 * sin(i * 2.1), i * 2.4, 0.1 * cos(i * 1.3))
		stage.add_child(s)


## The flat rock the fish are laid out on: a slab with a level top and rough broken sides
## that go down into the real ground all the way round, in the ring stones' own rock.
func _rock() -> void:
	const SEGS := 40
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 1.0
	# its outline at the top, and the highest ground it covers (the top clears that)
	var rim: Array[Vector2] = []
	var high := gy(ROCK_AT.x, ROCK_AT.z)
	for i in SEGS:
		var a := TAU * i / SEGS
		var d := Vector2(cos(a), sin(a))
		var k := 1.0 + 0.13 * noise.get_noise_2d(d.x * 1.3, d.y * 1.3) + 0.05 * noise.get_noise_2d(d.x * 5.0 + 9.0, d.y * 5.0)
		rim.append(d * ROCK_R * k)
		high = maxf(high, gy(ROCK_AT.x + rim[i].x, ROCK_AT.z + rim[i].y))
	_rock_y = high + ROCK_TOP
	# rings of points from the middle of the top out over the edge and down: [how far out, how
	# far under the top], the last one into the ground
	var rows := [[0.35, 0.0], [0.7, 0.0], [0.9, 0.002], [0.97, 0.009], [1.02, 0.026], [1.05, 0.045], [1.08, -1.0]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var mid := Vector3(ROCK_AT.x, _rock_y, ROCK_AT.z)
	var prev: Array[Vector3] = []
	for r in rows.size():
		var row: Array[Vector3] = []
		for i in SEGS:
			var rough := 1.0 + (0.03 * noise.get_noise_2d(rim[i].x * 30.0, rim[i].y * 30.0 + r * 4.0) if r > 2 else 0.0)
			var x: float = ROCK_AT.x + rim[i].x * float(rows[r][0]) * rough
			var z: float = ROCK_AT.z + rim[i].y * float(rows[r][0]) * rough
			var y: float = _rock_y - float(rows[r][1])
			if float(rows[r][1]) < 0.0:
				y = minf(gy(x, z), _rock_y - 0.05) - 0.04
			row.append(Vector3(x, y, z))
		for i in SEGS:
			var j := (i + 1) % SEGS
			var tris := [mid, row[i], row[j]] if r == 0 else [prev[i], row[i], row[j], prev[i], row[j], prev[j]]
			for v: Vector3 in tris:
				st.add_vertex(v)
		prev = row
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	var stone := (_parts["PK_Stone_0"] as Mesh).surface_get_material(0) as BaseMaterial3D if _parts.has("PK_Stone_0") else null
	if stone:
		m = stone.duplicate()
	m.uv1_triplanar = true   # (the ring stones' texture, projected: the slab has no UVs)
	m.uv1_scale = Vector3.ONE * 3.0
	m.albedo_color = m.albedo_color.lightened(snow() * 0.15)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	stage.add_child(mi)


## The rock's top, where things on it sit.
func rock_top() -> float:
	return _rock_y


func _grate() -> void:
	_grate_root = Node3D.new()
	stage.add_child(_grate_root)
	_grate_root.position.y = gy(0, 0)
	var metal := Color(0.16, 0.16, 0.17)
	var bits: Array[MeshInstance3D] = []
	for i in 7:
		var b := BoxMesh.new()
		b.size = Vector3(0.5, 0.008, 0.008)
		bits.append(_mesh(b, Vector3(0, GRATE_Y, (i - 3) * 0.045), metal, _grate_root))
	for x in [-0.25, 0.25]:
		var b := BoxMesh.new()
		b.size = Vector3(0.01, 0.01, 0.3)
		bits.append(_mesh(b, Vector3(x, GRATE_Y, 0), metal, _grate_root))
		var leg := BoxMesh.new()
		leg.size = Vector3(0.01, GRATE_Y, 0.01)
		for z in [-0.14, 0.14]:
			bits.append(_mesh(leg, Vector3(x, GRATE_Y * 0.5, z), metal, _grate_root))
	for mi in bits:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The fire: logs in the ring, burning or burnt out.
func set_fire(lit: bool, logs: int) -> void:
	_lit = lit
	for c in _fire_root.get_children():
		c.queue_free()
	_fire_root.position.y = gy(0, 0)
	var n := clampi(logs, 2, 4)
	for i in n:
		var lg := part("PK_Log")
		lg.scale = Vector3.ONE * 0.75
		lg.position = Vector3(0, 0.03 + 0.03 * (i / 2), 0)
		lg.rotation = Vector3(0, TAU * i / float(n) + 0.3, 0.25)
		if not lit:
			lg.material_override = _mat(Color(0.12, 0.1, 0.09))
		_fire_root.add_child(lg)
	if lit:
		var fire := Campfire.new()
		_fire_root.add_child(fire)
		fire.build(0.6 if _grate_root else 0.8, 0.5, false)   # (lower under the grate)
		for lg in _fire_root.get_children():
			if lg is MeshInstance3D and not lg.is_queued_for_deletion():
				fire.burn(lg)
	if _light:
		_light.visible = lit
		_dirt_light.visible = lit


# ------------------------------------------------------------ things to pick

## `at` is (x, z) on the ground; `y` lifts it above the ground there.
func lay(key: String, thing: Node3D, at: Vector2, r: Vector2, y := 0.0) -> void:
	lay_thing(key, thing, Vector3(at.x, gy(at.x, at.y) + y, at.y), r)


## Lays something on the rock's top.
func lay_on_rock(key: String, thing: Node3D, at: Vector2, r: Vector2) -> void:
	lay_thing(key, thing, Vector3(at.x, rock_top(), at.y), r)


## Fish on their sides, for the rock.
static func fish_model(sp: FishSpecies, long: float) -> Node3D:
	var m := ItemView.model_for(sp)
	var side := Node3D.new()
	side.add_child(m)
	m.rotation.x = -PI / 2.0
	return PackView.fitted(side, Vector3(long, 0.06, long * 0.5))


## A cooked fish: the fish, browned (the same brown it ends on over the fire).
static func cooked_model(sp: FishSpecies, long: float) -> Node3D:
	if sp == null:
		return PackView.fitted(ItemView.model_for(DB.food[&"cooked_fish"]), Vector3(long, 0.05, long * 0.45))
	var m := fish_model(sp, long)
	_brown(m, BROWN_A)
	grill_marks(m)
	return m


## Dark grill bars burnt across the top of something cooked (laid flat, its bottom at y 0).
static func grill_marks(m: Node3D, n := 3) -> void:
	var b := ItemView._bounds(m)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.09, 0.05, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for k in n:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(b.size.x * 0.045, b.size.y * 0.12, b.size.z * 0.62)
		bar.mesh = bm
		bar.material_override = mat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var x := b.get_center().x + (k - (n - 1) * 0.5) * b.size.x * 0.22
		bar.position = Vector3(x, b.end.y - b.size.y * 0.08, b.get_center().z)
		bar.rotation.y = 0.35
		m.add_child(bar)


## The cooked fish in your pack, stacked (up to four), the biggest at the bottom.
static func cooked_stack() -> Node3D:
	var root := Node3D.new()
	var list: Array = Camp.cooked.duplicate()
	list.sort_custom(func(a, b): return float(a.get("weight", 0.0)) > float(b.get("weight", 0.0)))
	var y := 0.0
	for i in mini(list.size(), 4):
		var sp: FishSpecies = DB.species.get(StringName(list[i].get("species", "")))
		var long := clampf(0.22 + float(list[i].get("weight", 0.6)) * 0.05, 0.22, 0.32) * (1.0 - i * 0.06)
		var f := cooked_model(sp, long)
		f.position = Vector3(0.01 * sin(i * 2.3), y, 0.008 * cos(i * 1.7))
		f.rotation.y = 0.25 * sin(i * 2.9)
		root.add_child(f)
		y += ItemView._bounds(f).size.y * 0.8
	return root



static func _brown(n: Node, a: float) -> StandardMaterial3D:
	var brown := StandardMaterial3D.new()
	brown.albedo_color = Color(BROWN.r, BROWN.g, BROWN.b, a)
	brown.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = brown
	return brown


func logs(n: int) -> Node3D:
	var root := Node3D.new()
	for i in mini(n, 5):
		var s := part("PK_Log")
		var top := i >= 3
		s.position = Vector3(0.01 * sin(i * 2.3), 0.083 if top else 0.0, ((i - 3 if top else i) - (1.0 if not top else 0.5)) * 0.102)
		s.rotation.y = (PI if i % 2 == 0 else 0.0) + 0.05 * sin(i * 1.9)
		root.add_child(s)
	return root


func sticks(n: int) -> Node3D:
	var root := Node3D.new()
	for i in mini(n, 12):
		var s := part("PK_Stick_%d" % (i % 3))
		var r := i / 5
		s.position = Vector3(0.018 * sin(i * 2.7), 0.010 + r * 0.017, (i % 5 - 2) * 0.024)
		s.rotation = Vector3(i * 1.9, 0.09 * sin(i * 3.3) + (PI if i % 2 else 0.0), 0.0)
		root.add_child(s)
	return root


## A slice of bread (for the sandwich).
func _slice(col: Color) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = Vector3(0.11, 0.014, 0.1)
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = _mat(col)
	return mi


# ------------------------------------------------------------ cooking

func busy() -> bool:
	return not _job.is_empty()


## Moves a raw fish (by key) onto the grate, cooks it, and lays it back on the rock at
## `back` (x, z). `done` is called once it's finished.
func cook(key: String, back: Vector2, done: Callable) -> void:
	if not _things.has(key) or busy():
		return
	var node: Node3D = _things[key].base
	_things.erase(key)
	var brown := _brown(node, 0.0)
	var from := node.position
	var on := Vector3(0, gy(0, 0) + GRATE_Y + 0.012, 0)
	var to := Vector3(back.x, rock_top(), back.y)
	var onto := func(k: float) -> void:
		node.position = from.lerp(on, k) + Vector3(0, 0.18 * sin(k * PI), 0)
	var sizzle := func(k: float) -> void:
		node.position = on
		brown.albedo_color = Color(BROWN.r, BROWN.g, BROWN.b, BROWN_A * k)
		node.rotation.z = 0.02 * sin(k * 45.0)
	var off := func(k: float) -> void:
		node.rotation.z = 0.0
		node.position = on.lerp(to, k) + Vector3(0, 0.16 * sin(k * PI), 0)
	_start(node, [[T_ON, onto], [T_COOK, sizzle], [T_OFF, off]], done)


## A cooked fish (by key) lifts up toward you and is gone.
func eat(key: String, done: Callable) -> void:
	if not _things.has(key) or busy():
		return
	var node: Node3D = _things[key].base
	_things.erase(key)
	var from := node.position
	var up: Vector3 = (CAM[0] as Vector3).lerp(from, 0.5)
	var lift := func(k: float) -> void:
		node.position = from.lerp(up, k)
		node.scale = Vector3.ONE * lerpf(1.0, 0.3, k)
	_start(node, [[T_EAT, lift]], done)


## A cooked fish (by key) goes between two slices of bread by the loaf.
func sandwich(key: String, done: Callable) -> void:
	if not _things.has(key) or busy():
		return
	var node: Node3D = _things[key].base
	_things.erase(key)
	var at := BREAD_AT + Vector3(0, gy(BREAD_AT.x, BREAD_AT.z) + 0.007, 0)
	var bot := _slice(Color(0.93, 0.86, 0.66))
	var top := _slice(Color(0.85, 0.66, 0.38))
	bot.position = at
	top.position = at + Vector3(0, 0.25, 0)
	top.visible = false
	stage.add_child(bot)
	stage.add_child(top)
	var from := node.position
	var into := func(k: float) -> void:
		var j := clampf(k * 1.6, 0.0, 1.0)
		node.position = from.lerp(at + Vector3(0, 0.02, 0), j) + Vector3(0, 0.2 * sin(j * PI), 0)
		node.scale = Vector3.ONE * lerpf(1.0, 0.8, j)
		top.visible = k > 0.6
		top.position = at + Vector3(0, lerpf(0.25, 0.045, PackView._ease(clampf((k - 0.6) / 0.4, 0.0, 1.0))), 0)
	_start(node, [[T_SANDWICH, into]], done, [bot, top])


## The pot with its mug by it.
static func coffee_things() -> Node3D:
	var root := Node3D.new()
	var pot := CoffeeKit.pot()
	pot.name = "Pot"
	root.add_child(pot)
	var mug := CoffeeKit.mug()
	mug.name = "Mug"
	mug.position = MUG_AT
	mug.rotation.y = 0.9
	root.add_child(mug)
	return root


## Coffee: the pot goes on the fire (on the grate, or down in the logs without one) and
## perks, then it's poured, and the mug lifts away toward you.
func brew(key: String, done: Callable) -> void:
	if not _things.has(key) or busy():
		return
	var node: Node3D = _things[key].base
	(_things[key].holder as Node3D).transform = Transform3D.IDENTITY
	_things.erase(key)
	var pot := node.find_child("Pot", true, false) as Node3D
	var mug := node.find_child("Mug", true, false) as Node3D
	var coffee := mug.get_node("Coffee") as Node3D
	var on := Vector3(0.12, gy(0, 0) + (GRATE_Y + 0.006 if _grate_root else 0.10), 0.08) - node.position
	var tipped := MUG_AT + Vector3(0.158, 0.075, 0.0)
	var steam := _steam()
	pot.add_child(steam)
	steam.position = Vector3(-0.106, 0.145, 0)      # (out of the spout)
	var thread := CylinderMesh.new()
	thread.top_radius = 0.0035
	thread.bottom_radius = 0.0025
	thread.height = 0.085
	var stream := _mesh(thread, MUG_AT + Vector3(-0.011, 0.085, 0.0), CoffeeKit.BREW, node)
	stream.visible = false
	var onto := func(k: float) -> void:
		pot.position = Vector3.ZERO.lerp(on, k) + Vector3(0, 0.14 * sin(k * PI), 0)
	var perk := func(k: float) -> void:
		steam.emitting = k > 0.35
		var boil := smoothstep(0.35, 0.8, k)
		pot.position = on + Vector3(0, 0.0015 * boil * absf(sin(k * 90.0)), 0)
		pot.rotation.z = 0.010 * boil * sin(k * 70.0)
	var off := func(k: float) -> void:
		pot.rotation.z = 0.0
		pot.position = on.lerp(tipped, k) + Vector3(0, 0.10 * sin(k * PI), 0)
	var pour := func(k: float) -> void:
		steam.emitting = false
		var tip := smoothstep(0.0, 0.25, k) * (1.0 - smoothstep(0.75, 1.0, k))
		pot.rotation.z = 0.62 * tip
		pot.position = tipped.lerp(Vector3.ZERO, smoothstep(0.8, 1.0, k))
		stream.visible = k > 0.25 and k < 0.72
		coffee.visible = k > 0.25
		coffee.position.y = lerpf(-0.045, 0.0, smoothstep(0.25, 0.75, k))
		coffee.scale = Vector3.ONE * lerpf(0.90, 1.0, smoothstep(0.25, 0.75, k))
	var from := MUG_AT
	var up: Vector3 = (CAM[0] as Vector3).lerp(node.position, 0.45) - node.position
	var drink := func(k: float) -> void:
		pot.position = Vector3.ZERO
		pot.rotation.z = 0.0
		mug.position = from.lerp(up, k)
	_start(node, [[T_BREW[0], onto], [T_BREW[1], perk], [T_BREW[2], off], [T_BREW[3], pour], [T_BREW[4], drink]], done)


## A few soft wisps, for the spout.
func _steam() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 14
	p.lifetime = 1.0
	p.local_coords = false
	p.direction = Vector3(-0.3, 1, 0)
	p.spread = 14.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.10
	p.initial_velocity_max = 0.17
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.2, Color(1, 1, 1, 0.30))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	p.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(0.075, 0.075)
	p.mesh = quad
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.gradient = Gradient.new()
	soft.gradient.set_color(0, Color(1, 1, 1, 1))
	soft.gradient.set_color(1, Color(1, 1, 1, 0))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.92, 0.92, 0.92).lerp(Color(0.42, 0.45, 0.52), 1.0 - WorldClock.daylight())
	m.albedo_texture = soft
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	p.material_override = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _start(node: Node3D, segs: Array, done: Callable, extra := []) -> void:
	_job = {"node": node, "segs": segs, "i": 0, "t": 0.0, "done": done, "extra": extra}


func _tick_job(dt: float) -> void:
	_job.t = float(_job.t) + dt
	var segs: Array = _job.segs
	while int(_job.i) < segs.size() and float(_job.t) >= float(segs[_job.i][0]):
		(segs[_job.i][1] as Callable).call(1.0)
		_job.t = float(_job.t) - float(segs[_job.i][0])
		_job.i = int(_job.i) + 1
	if int(_job.i) < segs.size():
		(segs[_job.i][1] as Callable).call(PackView._ease(float(_job.t) / float(segs[_job.i][0])))
		return
	var done: Callable = _job.done
	(_job.node as Node3D).queue_free()
	for b in _job.extra:
		if is_instance_valid(b):
			(b as Node3D).queue_free()
	_job = {}
	done.call()


func _process(dt: float) -> void:
	_t += dt
	if _light and _light.visible:
		var night := 1.0 - WorldClock.daylight()
		_light.light_energy = (0.1 + night * 1.05) * light_k() * Campfire.flicker(_t) * Campfire.strength()
		_dirt_light.light_energy = _light.light_energy
	if busy():
		_tick_job(dt)
	_tick_things(dt, 0.02, not busy())
