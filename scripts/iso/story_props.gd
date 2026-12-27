class_name StoryProps
extends Node3D
## Story mode's things in the 3D world (Story has the state): the jam in the dam's
## spillway (a fallen tree, junk, the wedged log), and the SynergyCo barrel leaking into
## the inlet, from half buried to dug out, wrapped, riding in the canoe, and waiting at
## the bait shop lot for the hazmat pickup. Rebuilt whenever the story moves. (On the
## hand cart CartProps draws it; in the truck bed, TruckProps.)

const RUST := Color(0.45, 0.24, 0.12)
const LINER := Color(0.92, 0.78, 0.18)
const BARK := Color(0.33, 0.26, 0.19)

var w: IsoWorld
var _in_canoe: Node3D    # the barrel lying in the canoe (a child of the boat's model)
var _foam: MeshInstance3D
var _frogs_back := false   # (PondContent keeps its frogs: put them out once)


func build(world: IsoWorld) -> void:
	w = world
	Story.changed.connect(refresh)
	HomeBase.world_changed.connect(refresh)
	Camp.camp_moved.connect(refresh)
	refresh()


func refresh() -> void:
	for ch in get_children():
		ch.queue_free()
	if _in_canoe and is_instance_valid(_in_canoe):
		_in_canoe.queue_free()
	_in_canoe = null
	_foam = null
	if not GameState.at_home():
		if GameState.map_id == Story.GWAM:
			_herring_ladder()
			_plant_patches()
		elif GameState.map_id == Story.LONG_POND and Story.active():
			_rock_buoys()
		elif GameState.map_id == Story.ONOTA:
			if Story.ice_map:
				_ice()
			if Story.active():
				_dam_gate()
				if Story.lake_now == "down":
					_looks()
		return   # (Bruce's shop, the dam, the barrel: all Turner Pond)
	_shop(Story.shop_level())
	if not Story.active():
		return
	_dam()
	_barrel()
	_trophy_wall()
	_looks()
	_plant_beds()
	_shell_beds()
	if Story.barrel == "gone" and not _frogs_back and w.content:
		_frogs_back = true
		for k in 3:
			w.content._frog(Story.INLET_FROGS, 1.8 + k * 0.3)


func _process(_dt: float) -> void:
	if _in_canoe and is_instance_valid(_in_canoe) and w.canoe_node() and _in_canoe.get_parent() != w.canoe_node():
		_in_canoe.reparent(w.canoe_node(), false)   # (the boat's model was rebuilt)
	if _foam:
		var m := _foam.material_override as StandardMaterial3D
		m.uv1_offset.x = fmod(Time.get_ticks_msec() * 0.0004, 1.0)


func _at(p: Vector2, lift := 0.0) -> Vector3:
	return Vector3(p.x, w.ground_h(p.x, p.y) + lift, p.y)


## On the ground, or floating at the surface where that's under water (the jam).
func _float(p: Vector2, lift := 0.0) -> Vector3:
	return Vector3(p.x, maxf(w.ground_h(p.x, p.y), 0.0) + lift, p.y)


func _mat(c: Color, rough := 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _mesh(mesh: Mesh, at: Vector3, rot: Vector3, c: Color, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.rotation = rot
	mi.material_override = _mat(c)
	parent.add_child(mi)
	return mi


func _cyl(r: float, h: float, segs := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


# ------------------------------------------------------------ the dam jam

func _dam() -> void:
	if Story.flag("dam_flowing"):
		# the spillway running: a strip of moving white water out of the box
		_foam = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.9, 0.5)
		_foam.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.92, 0.95, 0.96, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var noise := NoiseTexture2D.new()
		noise.width = 64
		noise.height = 32
		noise.seamless = true
		noise.noise = FastNoiseLite.new()
		m.albedo_texture = noise
		_foam.material_override = m
		_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_foam.position = _float(Story.DAM_AT, 0.05)
		_foam.rotation = Vector3(-PI / 2, 0, 0)
		add_child(_foam)
		return
	if not Story.flag("dam_tree"):
		# the fallen tree across the intake, its crown in the water
		var t := Story.DAM_TREE
		var trunk := _mesh(_cyl(0.07, 1.6), _float(t, 0.07), Vector3(0, 0.5, PI / 2), BARK)
		trunk.rotation = Vector3(0.0, 0.45, PI / 2 - 0.08)
		for k in 4:
			var br := _mesh(_cyl(0.025, 0.45, 5), _float(t + Vector2(0.5 + k * 0.15, -0.2 + k * 0.1), 0.15), Vector3(0.4 * k, 0, 0.9 - 0.3 * k), BARK)
			br.scale = Vector3.ONE
	for j in Story.DAM_JUNK:
		if j[0] in Story.dam_junk_taken:
			continue
		var n := PondContent.junk_model(String(j[1]))
		n.position = _float(j[2], 0.05)
		n.rotation.y = float(hash(j[0]) % 100) * 0.06
		add_child(n)
	# the log wedged in the spillway box
	_mesh(_cyl(0.09, 1.1), _float(Story.DAM_LOG, 0.05), Vector3(0.15, 0.2, PI / 2), BARK.lightened(0.08))


# ------------------------------------------------------------ the barrel

func barrel_model() -> Node3D:
	return make_barrel(false)


## The SynergyCo drum (and the yellow liner pulled up over it once it's contained), base
## on the ground at the origin. Static so the cart and the truck bed can draw it too.
static func make_barrel(wrapped: bool) -> Node3D:
	var root := Node3D.new()
	var cyl := func(r: float, h: float) -> CylinderMesh:
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = h
		c.radial_segments = 10
		c.rings = 1
		return c
	var add := func(mesh: Mesh, y: float, col: Color, rough: float) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = Vector3(0, y, 0)
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		mi.material_override = m
		root.add_child(mi)
	add.call(cyl.call(0.16, 0.5), 0.25, RUST, 0.8)
	for y in [0.12, 0.38]:
		add.call(cyl.call(0.168, 0.025), y, RUST.darkened(0.25), 0.95)
	if wrapped:
		add.call(cyl.call(0.18, 0.44), 0.22, LINER, 0.95)
	var stencil := Label3D.new()
	stencil.text = "SYNERGYCO"
	stencil.font = UiTheme.stamp_font()
	stencil.font_size = 40
	stencil.pixel_size = 0.0028
	stencil.modulate = Color(0.85, 0.82, 0.7, 0.85)
	stencil.outline_size = 0
	stencil.position = Vector3(0, 0.26, 0.163)
	root.add_child(stencil)
	return root


func _barrel() -> void:
	var state := Story.barrel
	if state == "gone":
		return
	if state in ["buried", "dug"]:
		# the sheen it leaks onto the inlet
		var sheen := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(3.0, 2.0)
		sheen.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.55, 0.45, 0.7, 0.28)
		m.metallic = 0.6
		m.roughness = 0.1
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sheen.material_override = m
		sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheen.position = Vector3(Story.BARREL_AT.x + 1.2, 0.045, Story.BARREL_AT.y - 1.6)
		sheen.rotation = Vector3(-PI / 2, 0, 0.4)
		add_child(sheen)
	var b := barrel_model()
	match state:
		"buried":
			b.position = _at(Story.BARREL_AT, -0.14)
			b.rotation = Vector3(0.5, 0.3, 0.2)   # tipped, half in the bank
			add_child(b)
		"dug":
			b.position = _at(Story.BARREL_AT)
			b.rotation = Vector3(0, 0.3, 0)
			add_child(b)
		"wrapped", "down", "lot":
			_wrap(b)
			b.position = _at(Story.barrel_pos())
			add_child(b)
		"canoe":
			# lying along the keel ahead of the stern seat, so it rides wherever the canoe goes
			b.free()
			_in_canoe = Node3D.new()
			var lying := make_barrel(true)
			lying.position = Vector3(0.0, -0.25, 0.0)
			_in_canoe.add_child(lying)
			_in_canoe.position = Vector3(0.12, 0.23, 0.0)
			_in_canoe.rotation = Vector3(0, 0, PI / 2.0)
			if w.canoe_node():
				w.canoe_node().add_child(_in_canoe)
			else:
				add_child(_in_canoe)
		_:
			b.free()   # ("carried": on the hand cart, CartProps; "bed": in the truck, TruckProps)


## The yellow drum liner pulled up over it.
func _wrap(b: Node3D) -> void:
	_mesh(_cyl(0.18, 0.44, 10), Vector3(0, 0.22, 0), Vector3.ZERO, LINER, b)


# ------------------------------------------------------------ the bait shop's wear

const WALL_BY_LEVEL := [Color(0.55, 0.52, 0.46), Color(0.66, 0.63, 0.55), Color(0.82, 0.78, 0.66), Color(0.88, 0.84, 0.72)]
const ROOF_BY_LEVEL := [Color(0.34, 0.27, 0.24), Color(0.42, 0.26, 0.22), Color(0.52, 0.24, 0.2), Color(0.56, 0.22, 0.18)]

## 0: run down (gray weathered boards, a tarp on the roof, a boarded window, junk by the
## wall), 1: patched (tarp gone, window still boarded), 2: as it's always looked,
## 3: kept nice (fresh paint, flower boxes, a bench).
func _shop(level: int) -> void:
	if w.shop_wall_mat == null:
		return
	level = clampi(level, 0, 3)
	w.shop_wall_mat.albedo_color = WALL_BY_LEVEL[level]
	w.shop_roof_mat.albedo_color = ROOF_BY_LEVEL[level]
	var r := w.shop_rect
	var fz := w.shop_front_z + 0.035
	var gh := w.ground_h(r.get_center().x, fz)
	var plank := Color(0.48, 0.42, 0.34)
	if level <= 1:
		# boards nailed over the left window
		var wx := r.position.x + 0.8
		for k in 3:
			var b := BoxMesh.new()
			b.size = Vector3(0.66, 0.07, 0.03)
			_mesh(b, Vector3(wx, gh + 0.62 + k * 0.13, fz), Vector3(0, 0, (k - 1) * 0.12), plank.darkened(0.1 * k))
		# a stack of old crates and a tire by the corner
		var crate := BoxMesh.new()
		crate.size = Vector3(0.3, 0.26, 0.3)
		var cx := r.end.x + 0.25
		_mesh(crate, Vector3(cx, gh + 0.13, fz - 0.3), Vector3(0, 0.3, 0), plank)
		_mesh(crate, Vector3(cx + 0.05, gh + 0.39, fz - 0.32), Vector3(0, -0.2, 0), plank.darkened(0.15))
		var tire := PondContent.junk_model("tire")
		tire.position = Vector3(cx + 0.1, gh, fz + 0.35)
		add_child(tire)
	if level == 0:
		# a blue tarp over half the roof, weighted with a tire
		var tarp := BoxMesh.new()
		tarp.size = Vector3(r.size.x * 0.55, 0.02, r.size.y * 0.5 + 0.2)
		var tz := r.position.y + r.size.y * 0.72
		var ty := 1.55
		var tilt := 0.52
		var rl: Vector4 = w.shop_roof
		if rl != Vector4.ZERO:   # (lying on the roof's front slope)
			var slope := (rl.w - rl.y) / maxf(rl.x - rl.z, 0.01)
			tz = lerpf(rl.z, rl.x, 0.5)
			ty = rl.y + (rl.x - tz) * slope + 0.03
			tilt = atan(slope)
		var t := _mesh(tarp, Vector3(r.position.x + r.size.x * 0.32, gh + ty, tz), Vector3(tilt, 0, 0), Color(0.2, 0.36, 0.62))
		t.material_override = _mat(Color(0.2, 0.36, 0.62), 0.6)
		# weeds along the front wall
		for k in 7:
			var g := BoxMesh.new()
			g.size = Vector3(0.05, 0.22 + 0.06 * (k % 3), 0.05)
			_mesh(g, Vector3(r.position.x + 0.3 + k * r.size.x / 7.0, gh + 0.12, fz + 0.06), Vector3(0, 0, (k % 3 - 1) * 0.25), Color(0.36, 0.42, 0.2))
	if level >= 3:
		# flower boxes under the windows and a bench by the door
		for wx in [r.position.x + 0.8, r.end.x - 0.8]:
			var box := BoxMesh.new()
			box.size = Vector3(0.6, 0.12, 0.14)
			_mesh(box, Vector3(wx, gh + 0.48, fz + 0.08), Vector3.ZERO, Color(0.4, 0.28, 0.18))
			for k in 5:
				var f := SphereMesh.new()
				f.radius = 0.045
				f.height = 0.09
				_mesh(f, Vector3(wx - 0.22 + k * 0.11, gh + 0.57, fz + 0.08), Vector3.ZERO, [Color(0.9, 0.3, 0.35), Color(0.95, 0.8, 0.3), Color(0.8, 0.45, 0.85)][k % 3])
		var seat := BoxMesh.new()
		seat.size = Vector3(0.8, 0.05, 0.22)
		_mesh(seat, Vector3(w.shop_door_x - 0.9, gh + 0.28, fz + 0.2), Vector3.ZERO, Color(0.45, 0.32, 0.2))


# ------------------------------------------------------------ the trophy wall

const PLASTIC := Color(0.36, 0.66, 0.16)

## A board on two posts by your home (or tent; or on the bait shop wall until you've
## a camp), with Bampy on it: the real fish varnished, or the replica in shiny plastic.
func _trophy_wall() -> void:
	if not Story.trophies.has("bampy"):
		return
	var at: Vector2
	var yaw := PI / 4.0   # (facing the camera's usual corner)
	if HomeBase.has_home():
		at = HomeBase.home_at() + Vector2(1.5, -0.7)
	elif Camp.has_camp():
		at = Camp.tent_spot() + Vector2(1.4, -0.7)
	else:
		at = Vector2(w.shop_rect.end.x - 0.9, w.shop_front_z + 0.05)
		yaw = 0.0   # (flat on the shop's front wall)
	var wall := Node3D.new()
	wall.position = _at(at)
	wall.rotation.y = yaw
	add_child(wall)
	var wood := Color(0.42, 0.3, 0.19)
	if HomeBase.has_home() or Camp.has_camp():
		for s in [-1.0, 1.0]:
			var post := BoxMesh.new()
			post.size = Vector3(0.06, 0.9, 0.06)
			_mesh(post, Vector3(s * 0.47, 0.45, -0.03), Vector3.ZERO, wood.darkened(0.2), wall)
	else:
		wall.position.y += 0.2
	var board := BoxMesh.new()
	board.size = Vector3(1.1, 0.46, 0.04)
	_mesh(board, Vector3(0, 0.62, 0), Vector3.ZERO, wood, wall)
	var plaque := BoxMesh.new()
	plaque.size = Vector3(0.8, 0.32, 0.03)
	_mesh(plaque, Vector3(0, 0.62, 0.03), Vector3.ZERO, wood.lightened(0.15), wall)
	var path := ItemView.MODEL_DIR + "species/bampy.glb"
	if not ResourceLoader.exists(path):
		return
	var fish := (load(path) as PackedScene).instantiate() as Node3D
	var box := AABB()
	for mi in fish.find_children("*", "MeshInstance3D", true, false):
		box = box.merge(mi.transform * (mi as MeshInstance3D).get_aabb())
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	if longest > 0.0:
		fish.scale = Vector3.ONE * (0.72 / longest)
	fish.position = Vector3(0, 0.62, 0.08) - box.get_center() * fish.scale.x
	wall.add_child(fish)
	if Story.trophies.bampy == "replica":
		var m := StandardMaterial3D.new()
		m.albedo_color = PLASTIC
		m.roughness = 0.08
		m.metallic_specular = 1.0
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		for mi in fish.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = m


# ------------------------------------------------------------ things to find (Story.LOOKS)

const PLATE := Color(0.9, 0.88, 0.8)
const BOTTLE_COLS := [Color(0.24, 0.45, 0.22), Color(0.45, 0.28, 0.12), Color(0.35, 0.55, 0.6)]

## The small things you search or pick up: gone once taken. (Notices, mailboxes and the
## research sign are Landmarks; they stay.)
func _looks() -> void:
	for id in Story.LOOKS:
		var lk: Dictionary = Story.LOOKS[id]
		if not lk.get("once", false) or id in Story.taken or lk.get("map", GameState.HOME_MAP) != GameState.map_id:
			continue
		var n := Node3D.new()
		w.rest(n, lk.pos, float(hash(id) % 628) / 100.0, Vector2(0.16, 0.12))
		add_child(n)
		if lk.has("lure"):   # (snagged and left: the lure itself, on a bit of old line)
			var lm := ItemView.model_for(DB.lure(lk.lure))
			var box := ItemView._bounds(lm)
			lm.scale = Vector3.ONE * (0.26 / maxf(0.01, box.get_longest_axis_size()))
			lm.position = -box.get_center() * lm.scale.x + Vector3(0, 0.05, 0)
			n.add_child(lm)
			_mesh(_cyl(0.004, 0.4, 4), Vector3(0.2, 0.03, 0.06), Vector3(0.0, 0.5, PI / 2), Color(0.85, 0.87, 0.85), n)
			continue
		match String(lk.get("sell", id)):
			"ox_shoe":   # half an ox shoe: a flat iron comma with nail holes
				for k in 7:
					var a := -0.4 + k * 0.42
					var seg := BoxMesh.new()
					seg.size = Vector3(0.05, 0.018, 0.045 - k * 0.003)
					_mesh(seg, Vector3(cos(a) * 0.1, 0.02, sin(a) * 0.1), Vector3(0, -a + PI / 2, 0), Color(0.36, 0.2, 0.12), n)
			"ice_saw":   # a long toothed blade with a cross handle, rusted
				var blade := BoxMesh.new()
				blade.size = Vector3(0.62, 0.012, 0.09)
				_mesh(blade, Vector3(0, 0.03, 0), Vector3(0.1, 0, 0), Color(0.42, 0.24, 0.14), n)
				for k in 12:
					var tooth := PrismMesh.new()
					tooth.size = Vector3(0.045, 0.035, 0.01)
					_mesh(tooth, Vector3(-0.28 + k * 0.05, 0.03, 0.06), Vector3(PI / 2, 0, 0), Color(0.36, 0.2, 0.12), n)
				_mesh(_cyl(0.018, 0.26, 7), Vector3(-0.34, 0.045, 0), Vector3(PI / 2, 0, 0), BARK, n)
			"plate":   # half sunk in the dirt, tipped
				var d := _cyl(0.13, 0.02, 12)
				_mesh(d, Vector3(0, 0.03, 0), Vector3(0.5, 0, 0.2), PLATE, n)
				var rim := _cyl(0.09, 0.025, 12)
				_mesh(rim, Vector3(0, 0.04, 0.01), Vector3(0.5, 0, 0.2), Color(0.45, 0.55, 0.75), n)
			"bottle":   # lying on its side
				var c: Color = BOTTLE_COLS[hash(id) % BOTTLE_COLS.size()]
				var b := _mesh(_cyl(0.05, 0.2), Vector3(0, 0.05, 0), Vector3(0, 0, PI / 2), c, n)
				(b.material_override as StandardMaterial3D).roughness = 0.15
				var neck := _mesh(_cyl(0.022, 0.09), Vector3(0.14, 0.05, 0), Vector3(0, 0, PI / 2), c, n)
				(neck.material_override as StandardMaterial3D).roughness = 0.15
			"photos":   # a rusty tin poking out of the cellar rubble
				var box := BoxMesh.new()
				box.size = Vector3(0.26, 0.1, 0.18)
				_mesh(box, Vector3(0, 0.05, 0), Vector3(0.15, 0, 0), Color(0.55, 0.38, 0.22), n)
			"antique_lure":   # an old wooden tackle box, lid cracked
				var box := BoxMesh.new()
				box.size = Vector3(0.34, 0.14, 0.18)
				_mesh(box, Vector3(0, 0.07, 0), Vector3.ZERO, Color(0.4, 0.3, 0.2), n)
				var lid := BoxMesh.new()
				lid.size = Vector3(0.34, 0.02, 0.18)
				_mesh(lid, Vector3(0, 0.16, -0.05), Vector3(-0.5, 0, 0), Color(0.36, 0.27, 0.18), n)
			"filing_box":   # a cardboard banker's box by the trailer steps
				var box := BoxMesh.new()
				box.size = Vector3(0.36, 0.26, 0.28)
				_mesh(box, Vector3(0, 0.13, 0), Vector3.ZERO, Color(0.72, 0.62, 0.44), n)
				var lbl := BoxMesh.new()
				lbl.size = Vector3(0.14, 0.08, 0.005)
				_mesh(lbl, Vector3(0, 0.15, 0.142), Vector3.ZERO, Color(0.92, 0.92, 0.88), n)
			"hoax_proof":   # a plastic tub with the lid off
				var tub := BoxMesh.new()
				tub.size = Vector3(0.42, 0.22, 0.3)
				_mesh(tub, Vector3(0, 0.11, 0), Vector3.ZERO, Color(0.25, 0.42, 0.62), n)
				var lid := BoxMesh.new()
				lid.size = Vector3(0.44, 0.03, 0.32)
				_mesh(lid, Vector3(0.38, 0.02, 0.05), Vector3(0, 0.4, 0), Color(0.25, 0.42, 0.62), n)


# ------------------------------------------------------------ the 'Gwam's herring ladder

## The 'Gwam's quest in the world (Story's herring run): junk choking the ladder's pools,
## the broken baffle (or the new board once it's in), the boatyard's scrap pile with the
## board, the clogged grate at the tunnel's tidal end, and the ramp lot's trash barrel.
func _herring_ladder() -> void:
	_trash_barrel(Story.BIN_AT)
	if not Story.active():
		return
	for j in Story.LADDER_JUNK:
		if j[0] in Story.ladder_taken:
			continue
		var at: Vector2 = j[2]
		var n := Node3D.new()
		n.position = Vector3(at.x, _pool_h(at.y) + 0.01, at.y)
		n.rotation.y = float(hash(j[0]) % 100) * 0.06
		add_child(n)
		if String(j[1]) == "branch":
			_branch(n)
		else:
			var m := PondContent.junk_model(String(j[1]))
			m.scale = Vector3.ONE * 0.8
			n.add_child(m)
	# the baffle between the 3rd and 4th pools (Landmarks._fish_ladder): split, or new wood
	var b := Story.BAFFLE_AT
	var y := _pool_h(b.y - 0.24) + 0.04
	if Story.plank == "fit":
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.07, 0.05)
		_mesh(bm, Vector3(b.x, y, b.y), Vector3.ZERO, Color(0.74, 0.62, 0.42))
	else:
		var half := BoxMesh.new()
		half.size = Vector3(0.24, 0.06, 0.04)
		_mesh(half, Vector3(b.x - 0.13, y - 0.02, b.y), Vector3(0, 0.2, -0.35), BARK.darkened(0.2))
		_mesh(half, Vector3(b.x + 0.14, y - 0.05, b.y + 0.03), Vector3(0.3, -0.3, 0.6), BARK.darkened(0.25))
	if Story.plank == "":
		# the scrap pile: a few weathered boards, one still good
		for k in 4:
			var pm := BoxMesh.new()
			pm.size = Vector3(0.62 - k * 0.06, 0.035, 0.1)
			_mesh(pm, _at(Story.PLANK_AT, 0.02 + k * 0.035), Vector3(0, 0.4 * k - 0.5, 0), BARK.lerp(Color(0.6, 0.55, 0.45), 0.25 * k))
	if not Story.flag("grate_clear"):
		# the tunnel's grate on the tidal side, packed with sticks and leaves
		var g := Story.GRATE_AT
		var wall := BoxMesh.new()
		wall.size = Vector3(0.7, 0.4, 0.12)
		_mesh(wall, _float(g, 0.2), Vector3.ZERO, Color(0.62, 0.62, 0.6))
		var bars := BoxMesh.new()
		bars.size = Vector3(0.44, 0.26, 0.02)
		_mesh(bars, _float(g + Vector2(0, 0.07), 0.16), Vector3.ZERO, Color(0.16, 0.16, 0.17))
		for k in 5:
			var st := _mesh(_cyl(0.015, 0.34, 5), _float(g + Vector2(-0.18 + k * 0.09, 0.1), 0.08 + (k % 2) * 0.06), Vector3(0.2, 0, 1.2 - k * 0.5), BARK)
			st.scale = Vector3.ONE
		var leaves := BoxMesh.new()
		leaves.size = Vector3(0.46, 0.08, 0.1)
		_mesh(leaves, _float(g + Vector2(0, 0.11), 0.05), Vector3.ZERO, Color(0.36, 0.3, 0.16))


## The water level in the ladder pool at map row y (Landmarks._fish_ladder: six pools
## stepping down from the pond side, 0.48 apart, each 0.06 lower).
func _pool_h(map_y: float) -> float:
	var k := clampi(int(round((map_y - Story.LADDER_AT.y + 1.2) / 0.48)), 0, 5)
	return 0.34 - k * 0.06 - 0.02


## Out on the ice: the holes you've drilled, each with its ring of slush, and Wayne's shack.
func _ice() -> void:
	for h in Story.ice_holes:
		ice_hole(self, h)
	for n in w.anglers.npcs:
		if n.get("ice", false):
			ice_hole(self, n.lure)
	var s := Node3D.new()
	s.position = Vector3(Story.SHACK_AT.x, LakeMap.ICE_H, Story.SHACK_AT.y)
	s.rotation.y = 0.18
	add_child(s)
	var box := func(size: Vector3, at: Vector3, c: Color, rot := Vector3.ZERO) -> void:
		var b := BoxMesh.new()
		b.size = size
		_mesh(b, at, rot, c, s)
	var wood := Color(0.42, 0.2, 0.15)
	var trim := Color(0.78, 0.74, 0.66)
	for sx in [-0.36, 0.36]:   # the runners it's towed out on
		box.call(Vector3(0.08, 0.08, 1.35), Vector3(sx, 0.04, 0), Color(0.36, 0.28, 0.2))
	box.call(Vector3(1.0, 0.92, 1.1), Vector3(0, 0.54, 0), wood)
	for k in 6:   # board battens
		box.call(Vector3(0.02, 0.92, 0.015), Vector3(-0.4 + k * 0.16, 0.54, 0.557), wood.darkened(0.25))
		box.call(Vector3(0.015, 0.92, 0.02), Vector3(0.507, 0.54, -0.42 + k * 0.17), wood.darkened(0.25))
	box.call(Vector3(0.4, 0.72, 0.03), Vector3(-0.16, 0.46, 0.565), trim.darkened(0.25))
	box.call(Vector3(0.34, 0.66, 0.035), Vector3(-0.16, 0.46, 0.57), Color(0.3, 0.36, 0.33))
	box.call(Vector3(0.03, 0.05, 0.03), Vector3(-0.03, 0.46, 0.6), Color(0.75, 0.68, 0.4))
	box.call(Vector3(0.26, 0.24, 0.03), Vector3(0.27, 0.62, 0.565), trim)
	box.call(Vector3(0.2, 0.18, 0.035), Vector3(0.27, 0.62, 0.57), Color(0.95, 0.76, 0.4))
	for side in [-1.0, 1.0]:   # a low gable with snow on it
		box.call(Vector3(0.66, 0.04, 1.26), Vector3(side * 0.29, 1.1, 0), Color(0.3, 0.3, 0.32), Vector3(0, 0, -side * 0.42))
		box.call(Vector3(0.62, 0.05, 1.22), Vector3(side * 0.28, 1.14, 0), Color(0.93, 0.95, 0.98), Vector3(0, 0, -side * 0.42))
	var gable := PrismMesh.new()
	gable.size = Vector3(1.0, 0.24, 1.08)
	_mesh(gable, Vector3(0, 1.1, 0), Vector3.ZERO, wood, s)
	_mesh(_cyl(0.045, 0.5), Vector3(0.3, 1.3, -0.3), Vector3.ZERO, Color(0.16, 0.16, 0.17), s)
	_mesh(_cyl(0.07, 0.03), Vector3(0.3, 1.57, -0.3), Vector3.ZERO, Color(0.16, 0.16, 0.17), s)


## A hole in the ice at `h` (tiles).
func ice_hole(parent: Node3D, h: Vector2) -> void:
	var y := LakeMap.ICE_H
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(h * 10.0))
	_mesh(_cyl(0.2, 0.012, 14), Vector3(h.x, y + 0.004, h.y), Vector3.ZERO, Color(0.6, 0.7, 0.76), parent)
	_mesh(_cyl(0.12, 0.012, 14), Vector3(h.x, y + 0.009, h.y), Vector3.ZERO, Color(0.05, 0.1, 0.13), parent)
	for k in 13:
		var a := TAU * k / 13.0 + rng.randf() * 0.3
		var b := SphereMesh.new()
		b.radius = rng.randf_range(0.025, 0.055)
		b.height = b.radius * 1.3
		b.radial_segments = 6
		b.rings = 3
		_mesh(b, Vector3(h.x + cos(a) * rng.randf_range(0.17, 0.25), y + 0.012, h.y + sin(a) * rng.randf_range(0.17, 0.25)), Vector3.ZERO, Color(0.88, 0.92, 0.96), parent)


## The hand auger going down through the ice at `at` for `secs`, turned by the angler's hands
## (AnglerPose._crank).
func auger(at: Vector2, secs: float) -> void:
	var who := w.player_model
	var k := who.scale.x * Angler.HEIGHT / Angler.RIG_HEIGHT   # (skeleton units to the world's)
	var a := ItemView.auger_model()
	a.scale = Vector3.ONE * AnglerPose.CRANK_TALL * k
	w.add_child(a)
	LookMask.tag(a)
	var turn := func(_t: float) -> void:
		a.position = Vector3(at.x, LakeMap.ICE_H - who.pose.crank_sink() * k, at.y)
		a.rotation.y = who.rotation.y - who.pose.crank_angle()
	turn.call(0.0)
	var tw := a.create_tween()
	tw.tween_method(turn, 0.0, 1.0, secs)
	tw.tween_callback(a.queue_free)


## The gate in Onota's dam: a concrete stand on the crest with the gate's screw stem and
## iron handwheel, the rack in front of it on the lake side, and what's caught on that.
func _dam_gate() -> void:
	var g := Story.GATE_AT
	var y0 := maxf(w.ground_h(g.x, g.y), IsoWorld.H_PATH)
	var conc := Color(0.66, 0.65, 0.6)
	var iron := Color(0.44, 0.24, 0.14) if not Story.flag("gate_free") else Color(0.3, 0.3, 0.32)
	var stand := BoxMesh.new()
	stand.size = Vector3(0.44, 0.34, 0.44)
	_mesh(stand, Vector3(g.x, y0 + 0.12, g.y), Vector3.ZERO, conc)
	# (the stem stands higher out of the wheel while the gate's open)
	var up := 0.22 if Story.gate_day >= 0 and WorldClock.day <= Story.gate_day + Story.DRAW_DAYS else 0.0
	_mesh(_cyl(0.028, 0.5 + up), Vector3(g.x, y0 + 0.5 + up * 0.5, g.y), Vector3.ZERO, iron.lightened(0.1))
	_mesh(_cyl(0.07, 0.16, 10), Vector3(g.x, y0 + 0.36, g.y), Vector3.ZERO, iron)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.17
	rim.outer_radius = 0.205
	rim.rings = 20
	rim.ring_segments = 6
	_mesh(rim, Vector3(g.x, y0 + 0.52, g.y), Vector3.ZERO, iron)
	for k in 3:
		_mesh(_cyl(0.012, 0.37, 5), Vector3(g.x, y0 + 0.52, g.y), Vector3(PI / 2, k * PI / 3.0, 0), iron)
	# the rack: upright bars in a frame, leaning on the crest
	for k in 9:
		_mesh(_cyl(0.012, 0.44, 5), Vector3(g.x - 0.5, 0.06, g.y - 0.48 + k * 0.12), Vector3(0, 0, -0.3), Color(0.3, 0.24, 0.2))
	for h in [-0.1, 0.24]:
		var bar := BoxMesh.new()
		bar.size = Vector3(0.03, 0.03, 1.08)
		_mesh(bar, Vector3(g.x - 0.5 + h * 0.3, 0.06 + h, g.y), Vector3.ZERO, Color(0.3, 0.24, 0.2))
	for j in Story.GATE_JUNK:
		if j[0] in Story.gate_junk:
			continue
		var n := Node3D.new()
		n.position = _float(j[2], 0.03)
		n.rotation.y = float(hash(j[0]) % 100) * 0.06
		add_child(n)
		if String(j[1]) == "branch":
			_branch(n)
			n.scale = Vector3.ONE * 1.7
		else:
			n.add_child(PondContent.junk_model(String(j[1])))


## A dead branch caught in a pool, a few twigs off it.
func _branch(n: Node3D) -> void:
	var main := MeshInstance3D.new()
	main.mesh = _cyl(0.02, 0.42, 5)
	main.rotation = Vector3(0, 0, PI / 2 - 0.1)
	main.material_override = _mat(BARK)
	n.add_child(main)
	for k in 3:
		var tw := MeshInstance3D.new()
		tw.mesh = _cyl(0.01, 0.16, 4)
		tw.position = Vector3(-0.12 + k * 0.12, 0.04, 0.03 * (k - 1))
		tw.rotation = Vector3(0.6 * (k - 1), 0, 0.7)
		tw.material_override = _mat(BARK.lightened(0.05))
		n.add_child(tw)


## A green steel trash barrel (the ramp lot's, where the ladder junk goes).
func _trash_barrel(p: Vector2) -> void:
	var b := _mesh(_cyl(0.13, 0.36, 10), _at(p, 0.18), Vector3.ZERO, Color(0.2, 0.32, 0.22))
	(b.material_override as StandardMaterial3D).roughness = 0.6
	_mesh(_cyl(0.14, 0.03, 10), _at(p, 0.37), Vector3.ZERO, Color(0.16, 0.25, 0.18))


# ------------------------------------------------------------ water plants (treatment 1)

## The 'Gwam's pickerelweed patches in the shallows, till you dig them up (story mode).
## The quest's are a white-flowered kind, taller and fuller than the purple scenery clumps
## (PondContent), so a white spike always means "dig this" (Booker 2026-12-23).
func _plant_patches() -> void:
	if not Story.active():
		return
	for id in Story.PLANT_PATCHES:
		if id in Story.plants_dug:
			continue
		var at: Vector2 = Story.PLANT_PATCHES[id]
		for k in 5:   # a thick stand: one tall clump with a ring of smaller ones round it
			var off := Vector2(cos(k * 1.6 + 0.4), sin(k * 1.6 + 0.4)) * (0.0 if k == 0 else 0.3 + 0.06 * (k % 2))
			_clump(at + off, 1.6 if k == 0 else 1.15, hash(id) + k)


## Turner's beds: small once planted, filling in over the days, spreading once rooted.
func _plant_beds() -> void:
	for id in Story.PLANT_BEDS:
		if Story.bed_marked(id):
			_bed_marker(Story.PLANT_BEDS[id], hash(id))
	for id in Story.beds:
		var at: Vector2 = Story.PLANT_BEDS.get(id, Vector2.INF)
		if at == Vector2.INF:
			continue
		var g := Story.bed_growth(id)
		_clump(at, 0.4 + 0.6 * g, hash(id))
		if Story.plants_rooted:
			for k in 3:
				var off := Vector2(cos(k * 2.3 + 1.0), sin(k * 2.3 + 1.0)) * 0.34
				_clump(at + off, 0.65, hash(id) + k + 1)


## A bed waiting for its plant: a dark patch of muck at the waterline with a faint white
## outline of the plant over it, so you can tell from the shore where they go.
func _bed_marker(p: Vector2, seed_n: int) -> void:
	var muck := _mesh(_cyl(0.42, 0.02, 14), _float(p, 0.012), Vector3.ZERO, Color(0.16, 0.11, 0.07))
	muck.scale = Vector3(1.0, 1.0, 0.8)
	var ring := _mesh(_cyl(0.46, 0.012, 14), _float(p, 0.006), Vector3.ZERO, Color(0.27, 0.2, 0.12))
	ring.scale = Vector3(1.0, 1.0, 0.8)
	var before := get_child_count()
	_clump(p, 0.75, seed_n)
	for i in range(before, get_child_count()):
		_ghost(get_child(i))


## Makes a built model a faint see-through white (the bed marker's outline).
func _ghost(n: Node) -> void:
	if n is MeshInstance3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.97, 0.95, 0.3)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		(n as MeshInstance3D).material_override = m
	for ch in n.get_children():
		_ghost(ch)


## Long Pond's marked rocks: a white can buoy with the orange bands and diamond of a state
## hazard marker, floating just off each one on the chart (rocks close together share one).
func _rock_buoys() -> void:
	var put: Array = []
	for i in Story.rocks_marked:
		if i >= Story.lake_rocks.size():
			continue
		var rock: Vector2 = Story.lake_rocks[i][0]
		if put.any(func(p): return p.distance_to(rock) < 2.6):
			continue
		put.append(rock)
		var at := rock + Vector2(0.75, 0.65).normalized() * (float(Story.lake_rocks[i][1]) + 0.35)
		var n := Node3D.new()
		n.position = Vector3(at.x, 0.0, at.y)
		n.rotation = Vector3(0.07, i * 1.3, -0.05)
		add_child(n)
		var orange := Color(0.95, 0.34, 0.04)
		var white := Color(0.78, 0.78, 0.75)   # (brighter burns out in the sun)
		_mesh(_cyl(0.1, 0.56, 12), Vector3(0, 0.2, 0), Vector3.ZERO, white, n)
		for y in [0.04, 0.45]:
			_mesh(_cyl(0.106, 0.075, 12), Vector3(0, y, 0), Vector3.ZERO, orange, n)
		for k in 4:
			var side := Node3D.new()
			side.rotation.y = k * PI / 2.0
			n.add_child(side)
			for d in [[0.125, orange, 0.102], [0.07, white, 0.106]]:   # (the diamond, hollow)
				var b := BoxMesh.new()
				b.size = Vector3(d[0], d[0], 0.006)
				_mesh(b, Vector3(0, 0.26, d[2]), Vector3(0, 0, PI / 4.0), d[1], side)


## The clam shells spread along Turner's northeast shore, pale at the waterline.
func _shell_beds() -> void:
	for id in Story.shell_beds:
		var at: Vector2 = Story.SHELL_BEDS.get(id, Vector2.INF)
		if at == Vector2.INF:
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(id)
		var laid := 0
		for k in 700:
			var p := at + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 1.9
			var gh := w.ground_h(p.x, p.y)
			if gh < -0.06 or gh > 0.12:
				continue
			laid += 1
			if laid > 70:
				break
			var b := BoxMesh.new()
			b.size = Vector3(0.075, 0.025, 0.06)
			_mesh(b, Vector3(p.x, maxf(gh, -0.01) + 0.015, p.y), Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, 0),
				Color(0.86, 0.8, 0.66).lerp(Color(0.97, 0.96, 0.92), rng.randf()))


## A clump of white pickerelweed standing out of the water (the quest's kind, here and in
## Turner's beds): stalks with long heart-ish leaves and upright white flower spikes well
## above them, short and green-white in spring, full in summer, cream in fall, dry pale
## tips on brown flattened stalks in winter.
func _clump(p: Vector2, size: float, seed_n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var season := WorldClock.season
	var green: Color = [Color(0.42, 0.62, 0.26), Color(0.3, 0.52, 0.2), Color(0.55, 0.5, 0.26), Color(0.45, 0.36, 0.24)][season]
	var n := Node3D.new()
	n.position = _float(p, -0.04)
	n.rotation.y = rng.randf() * TAU
	n.scale = Vector3.ONE * size
	add_child(n)
	var leaf := SphereMesh.new()
	leaf.radius = 0.06
	leaf.height = 0.02
	leaf.radial_segments = 6
	leaf.rings = 2
	for k in 7:
		var a := float(k) / 7.0 * TAU + rng.randf_range(-0.3, 0.3)
		var lean := rng.randf_range(0.15, 0.4) if season != 3 else rng.randf_range(0.8, 1.2)
		var hgt := rng.randf_range(0.22, 0.34) * (0.6 if season == 3 else 1.0)
		var stalk := _mesh(_cyl(0.008, hgt, 4), Vector3(sin(a) * lean * hgt * 0.5, hgt * 0.5, cos(a) * lean * hgt * 0.5),
			Vector3(cos(a) * lean, 0, -sin(a) * lean), green.darkened(0.1), n)
		stalk.rotation = Vector3(cos(a) * lean, 0, -sin(a) * lean)
		var tip := Vector3(sin(a) * lean * hgt, hgt, cos(a) * lean * hgt)
		var lf := _mesh(leaf, tip + Vector3(0, 0.02, 0), Vector3(0.9 + rng.randf() * 0.3, a, 0), green.lightened(rng.randf() * 0.12), n)
		lf.scale = Vector3(1.0, 1.0, 1.9)
	var white: Color = [Color(0.86, 0.92, 0.8), Color(0.97, 0.97, 0.95), Color(0.92, 0.88, 0.74), Color(0.72, 0.66, 0.55)][season]
	var spike_h: float = [0.12, 0.2, 0.17, 0.1][season]
	for k in 4:
		var sp := CylinderMesh.new()
		sp.top_radius = 0.01
		sp.bottom_radius = 0.026
		sp.height = spike_h
		sp.radial_segments = 6
		sp.rings = 1
		var base := Vector3(rng.randf_range(-0.07, 0.07), 0.0, rng.randf_range(-0.07, 0.07))
		var top := 0.44 + rng.randf() * 0.08 if season != 3 else 0.24
		_mesh(_cyl(0.007, top, 4), base + Vector3(0, top * 0.5, 0), Vector3.ZERO, green.darkened(0.15), n)   # (the flower stalk, up past the leaves)
		var fl := _mesh(sp, base + Vector3(0, top + spike_h * 0.5, 0), Vector3.ZERO, white, n)
		if season != 3:
			var fm := fl.material_override as StandardMaterial3D
			fm.emission_enabled = true   # (a touch of glow so the white carries at a distance)
			fm.emission = white
			fm.emission_energy_multiplier = 0.2
