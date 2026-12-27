class_name ShopPacks
extends RefCounted
## Puts an item in its shop packaging: hard baits in clear boxes, spinners and spoons on
## blister cards, soft plastics in zip pouches, jigs and leaders in bags under a header
## card, mono in boxes, braid and fluoro on bulk spools, worms in a cup, live shiners
## in a bag of water, mumpers on seaweed in a cardboard box (BaitBox, built in code).
## The other packaging is assets/models/shop/shop.glb (tools/blender/build_shop.py), what's
## inside is the item's own model, and the printing is ShopLabel.

const MODEL := "res://assets/models/shop/shop.glb"
const KINDS := {
	&"chug_popper": "clam", &"squarebill_crank": "clam", &"jerkbait": "clam", &"hollow_frog": "clam",
	&"spinnerbait": "blister", &"inline_spinner": "blister", &"weedless_spoon": "blister",
	&"casting_spoon": "blister", &"bucktail_spinner": "blister",
	&"stick_worm": "pouch", &"texas_worm": "pouch", &"tube_jig": "pouch",
	&"crappie_jig": "jigbag", &"wire_leader": "jigbag", &"heavy_leader": "jigbag", &"nightcrawlers": "cup", &"trout_dough": "cup", &"mumpers": "box",
	&"bread": "",   # (a bagged loaf: BreadLoaf)
}
const NODES := {"clam": "SH_Clam", "blister": "SH_Blister", "pouch": "SH_Pouch", "jigbag": "SH_JigBag",
	"linebox": "SH_LineBox", "spool": "SH_Spool", "cup": "SH_Cup", "waterbag": "SH_WaterBag"}

static var _meshes := {}         # node name -> Mesh
static var _labels := {}         # item id -> StandardMaterial3D
static var _waiting: Array = []  # [item, kind] whose labels haven't been drawn yet
static var _mats := {}


## How an item is packed ("" for things sold loose: rods, reels, camp gear, food).
static func kind_for(res: Resource) -> String:
	var id: StringName = res.get("id")
	if KINDS.has(id):
		return KINDS[id]
	if res is LineData:
		return "linebox" if res.line_type == "mono" else "spool"
	if res is LureData:
		if res.is_live_bait:
			return "waterbag"
		return "pouch" if res.pack_count > 1 else "clam"
	return ""


## Packs that hang on a hook (the rest stand on a shelf).
static func hangs(kind: String) -> bool:
	return kind in ["clam", "blister", "pouch", "jigbag"]


static func mesh(n: String) -> Mesh:
	if _meshes.is_empty():
		var scn := (load(MODEL) as PackedScene).instantiate()
		for mi in scn.find_children("*", "MeshInstance3D", true, false):
			_meshes[String(mi.name)] = (mi as MeshInstance3D).mesh
		scn.free()
	return _meshes.get(n)


static func part(n: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(n)
	_dress(mi, null)
	return mi


static func _clear(key: String) -> Material:
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/shop_clear.gdshader")
		if key == "water":
			m.set_shader_parameter("tint", Color("9fc0bd"))
			m.set_shader_parameter("base", 0.28)
			m.set_shader_parameter("glint", 0.10)
			m.render_priority = -1       # (the water is inside the bag)
		_mats[key] = m
	return _mats[key]


## Puts the clear plastic, line colour and printed label on a pack's surfaces.
static func _dress(mi: MeshInstance3D, res: Resource) -> void:
	if mi.mesh == null:
		return
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		match m.resource_name if m else "":
			"SH_clear":
				mi.set_surface_override_material(s, _clear("clear"))
			"SH_water":
				mi.set_surface_override_material(s, _clear("water"))
			"SH_line":
				if res is LineData:
					mi.set_surface_override_material(s, ItemView._mat(ItemView._line_color(res), 0.35))
			"SH_label":
				if res:
					mi.set_surface_override_material(s, label_material(res))


static func label_material(res: Resource) -> StandardMaterial3D:
	var id: StringName = res.get("id")
	if not _labels.has(id):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(String(ShopBrands.of(res).get("paper", "c9b68c")))
		m.roughness = 0.6
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if kind_for(res) == "box":       # (ink stamped straight on the cardboard, nothing until it's drawn)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.0
			m.roughness = 0.95
		_labels[id] = m
		_waiting.append([res, kind_for(res)])
	return _labels[id]


## Draws the labels asked for since the last call (under `host`, which must be in the
## tree). They stay for the rest of the session.
static func bake(host: Node) -> void:
	if _waiting.is_empty() or DisplayServer.get_name() == "headless":
		return
	var todo := _waiting
	_waiting = []
	var vps := []
	for w in todo:
		var vp := SubViewport.new()
		vp.size = ShopLabel.SIZES[w[1]] * 2          # (drawn double size; the mipmaps smooth it)
		vp.disable_3d = true
		vp.transparent_bg = w[1] == "box"
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var label := ShopLabel.make(w[0], w[1])
		label.scale = Vector2(2, 2)
		vp.add_child(label)
		host.get_tree().root.add_child(vp)     # (not `host`: it may be closed before this is done)
		vps.append(vp)
	await RenderingServer.frame_post_draw
	for i in vps.size():
		var img: Image = vps[i].get_texture().get_image()
		if todo[i][1] == "box":
			_wear(img)
		img.generate_mipmaps()
		var m: StandardMaterial3D = _labels[todo[i][0].get("id")]
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.albedo_color = Color.WHITE
		vps[i].queue_free()


## Specks where a rubber stamp's ink didn't take.
static func _wear(img: Image) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 2600:
		var sz := rng.randi_range(1, 3)
		img.fill_rect(Rect2i(rng.randi_range(0, img.get_width() - 4), rng.randi_range(0, img.get_height() - 4), sz, sz), Color(0, 0, 0, 0))


## An item's model scaled to fit `room` and centred on the origin after turning.
static func _inside(res: Resource, room: Vector3, turn := Basis.IDENTITY) -> Node3D:
	var root := Node3D.new()
	var spin := Node3D.new()
	spin.basis = turn
	root.add_child(spin)
	var m := ItemView.model_for(res)
	spin.add_child(m)
	var b := ItemView._bounds(root)
	var k := minf(room.x / maxf(b.size.x, 0.001), minf(room.y / maxf(b.size.y, 0.001), room.z / maxf(b.size.z, 0.001)))
	spin.basis = turn.scaled(Vector3.ONE * k)
	spin.position = -b.get_center() * k
	return root


## Lures stand nose up in their boxes, side on; flat ones (frogs, spoons) show their backs.
static func _up(res: Resource) -> Basis:
	if res.get("id") in [&"hollow_frog", &"weedless_spoon", &"casting_spoon"]:
		return Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT)
	return Basis(Vector3.BACK, PI / 2.0)


## The pack, standing at the origin with its front toward +Z. Loose things are just
## their model, fitted to `room`. `full` false leaves out what's inside (packs behind).
static func make(res: Resource, room := Vector3(0.17, 0.17, 0.15), full := true) -> Node3D:
	var kind := kind_for(res)
	if kind == "":
		var m := Node3D.new()
		var inner := ItemView.model_for(res)
		if res.get("id") in [&"trail_mix", &"depth_finder", &"canned_stew"]:
			inner.rotation.y = -PI / 2.0      # (built with their faces to the side)
		if res is ReelData:                       # handle toward you
			inner.rotation.y = -0.45 if res.reel_type == "spinning" else PI - 0.75
		m.add_child(inner)
		return PackView.fitted(m, room)
	if kind == "box":
		return BaitBox.make(func(): return _inside(res, Vector3(0.056, 0.05, 0.05)), label_material(res))
	var root := Node3D.new()
	var shell := MeshInstance3D.new()
	shell.mesh = mesh(NODES[kind])
	_dress(shell, res)
	root.add_child(shell)
	if not full:
		return root
	var n := mini(int(res.get("pack_count")) if res.get("pack_count") != null else 1, 5)
	match kind:
		"clam":
			var m := _inside(res, Vector3(0.094, 0.166, 0.040), _up(res))
			m.position = Vector3(0, 0.135, 0.027)
			root.add_child(m)
		"blister":
			var m := _inside(res, Vector3(0.100, 0.130, 0.030), _up(res))
			m.position = Vector3(0, 0.087, 0.016)
			root.add_child(m)
		"pouch":
			for i in n:
				var m := _inside(res, Vector3(0.158, 0.026, 0.02), Basis(Vector3.UP, PI if i % 2 else 0.0))
				m.position = Vector3(0.006 * sin(i * 2.3), 0.062 + (i - (n - 1) * 0.5) * 0.074 / maxf(n, 4), 0.023 + 0.002 * (i % 2))
				m.rotation.z = 0.05 * sin(i * 3.7)
				root.add_child(m)
			var film := MeshInstance3D.new()
			film.mesh = mesh("SH_PouchFilm")
			_dress(film, res)
			root.add_child(film)
		"jigbag":
			var one := res is GearData
			for i in (1 if one else n):
				var m := _inside(res, Vector3(0.104, 0.09, 0.016) if one else Vector3(0.086, 0.086, 0.015), Basis(Vector3.RIGHT, PI / 2.0 if one else 0.0))
				m.position = Vector3(0, 0.062, 0.007) if one else Vector3([0.004, -0.012, 0.016][i % 3], 0.026 + i * 0.030, 0.007 + 0.002 * (i % 2))
				m.rotation.z = 0.0 if one else [0.25, 2.9, -0.35][i % 3]
				root.add_child(m)
		"cup":
			var m := _inside(res, Vector3(0.094, 0.03, 0.080))
			m.position = Vector3(0, 0.087, 0.062)
			root.add_child(m)
			if res.get("prey") == "dough":       # (packed with dough where the worms have dirt)
				var top := MeshInstance3D.new()
				var disc := CylinderMesh.new()
				disc.top_radius = 0.043
				disc.bottom_radius = 0.040
				disc.height = 0.012
				top.mesh = disc
				top.material_override = ItemView._mat(res.color_a, 0.55)
				top.position = Vector3(0, 0.076, 0.062)
				root.add_child(top)
		"waterbag":
			for i in mini(n, 4):
				var swim := Node3D.new()      # (ShopView turns these: the fish go round)
				swim.position = Vector3(0, 0.026 + i * 0.019, 0.072)
				swim.rotation.y = i * 1.9
				swim.set_meta("pace", [0.55, -0.4, 0.75, -0.6][i])
				swim.add_to_group("shop_swim")
				var m := _inside(res, Vector3(0.066, 0.03, 0.03))
				m.position = Vector3(0, 0, 0.028)
				swim.add_child(m)
				root.add_child(swim)
	return root
