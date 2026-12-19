class_name StoryProps
extends Node3D
## Story mode's things in the 3D world (Story has the state): the jam in the dam's
## spillway (a fallen tree, junk, the wedged log), and the SynergyCo barrel leaking into
## the inlet, from half buried to dug out, wrapped, on the hand cart and waiting at the
## bait shop lot for the hazmat pickup. Rebuilt whenever the story moves.

const RUST := Color(0.45, 0.24, 0.12)
const LINER := Color(0.92, 0.78, 0.18)
const BARK := Color(0.33, 0.26, 0.19)

var w: IsoWorld
var _cart: Node3D        # the barrel on the hand cart, ahead of the angler while carried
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
	_cart = null
	_foam = null
	if not GameState.at_home():
		return   # (Bruce's shop, the dam, the barrel: all Turner Pond)
	_shop(Story.shop_level())
	if not Story.active():
		return
	_dam()
	_barrel()
	_trophy_wall()
	_looks()
	if Story.barrel == "gone" and not _frogs_back and w.content:
		_frogs_back = true
		for k in 3:
			w.content._frog(Story.INLET_FROGS, 1.8 + k * 0.3)


func _process(_dt: float) -> void:
	if _cart and w and w.player_model:
		var p := w.ow.player
		var ahead := Vector3(p.facing.x, 0, p.facing.y) * 0.45
		var at := w.player_model.position + ahead
		_cart.position = Vector3(at.x, w.ground_h(at.x, at.z), at.z)
		_cart.rotation.y = -p.facing.angle()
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
	var root := Node3D.new()
	var body := _mesh(_cyl(0.16, 0.5, 10), Vector3(0, 0.25, 0), Vector3.ZERO, RUST, root)
	body.material_override = _mat(RUST, 0.8)
	for y in [0.12, 0.38]:
		_mesh(_cyl(0.168, 0.025, 10), Vector3(0, y, 0), Vector3.ZERO, RUST.darkened(0.25), root)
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
		"carried":
			_wrap(b)
			_cart = _hand_cart()
			b.position = Vector3(0, 0.14, 0)
			_cart.add_child(b)
			add_child(_cart)


## The yellow drum liner pulled up over it.
func _wrap(b: Node3D) -> void:
	_mesh(_cyl(0.18, 0.44, 10), Vector3(0, 0.22, 0), Vector3.ZERO, LINER, b)


func _hand_cart() -> Node3D:
	var c := Node3D.new()
	var bed := BoxMesh.new()
	bed.size = Vector3(0.42, 0.04, 0.42)
	_mesh(bed, Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.3, 0.45, 0.3), c)
	for side in [-1.0, 1.0]:
		_mesh(_cyl(0.09, 0.04, 10), Vector3(0, 0.09, side * 0.24), Vector3(PI / 2, 0, 0), Color(0.12, 0.12, 0.12), c)
	_mesh(_cyl(0.015, 0.5, 5), Vector3(-0.32, 0.3, 0), Vector3(0, 0, -0.9), Color(0.3, 0.3, 0.3), c)
	return c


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
		var t := _mesh(tarp, Vector3(r.position.x + r.size.x * 0.32, gh + 1.55, r.position.y + r.size.y * 0.72), Vector3(0.52, 0, 0), Color(0.2, 0.36, 0.62))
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
		if not lk.get("once", false) or id in Story.taken:
			continue
		var n := Node3D.new()
		n.position = _at(lk.pos)
		n.rotation.y = float(hash(id) % 628) / 100.0
		add_child(n)
		match String(lk.get("sell", id)):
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
