class_name BaitBox
extends Node3D
## The little cardboard box mumpers are sold in: like a donut box for two, with a lid
## hinged along the back whose flaps tuck in, and the fish laid on wet seaweed. `open`
## swings the lid (0 tucked shut .. 1 standing open). It sits on the origin with its
## front toward +Z.

const SIZE := Vector3(0.170, 0.044, 0.104)
const BACK := 0.030          # how far forward its back is, leaving room for the open lid
const CARD := 0.0016
const LID_OPEN := 104.0      # degrees the lid swings back
const FLAP := 0.034
const WEED := [Color("4c5220"), Color("5f5a22"), Color("3a4a22"), Color("6b5426"), Color("2f3d1e")]
## Where the fish lie: x and z as a share of the box, height, degrees round, which side is up.
const FISH := [[-0.31, 0.24, 0.0285, 12, 1], [0.02, 0.17, 0.0290, -8, -1], [0.31, 0.25, 0.0285, 172, 1],
	[-0.17, 0.46, 0.0325, 196, -1], [0.16, 0.45, 0.0330, 14, 1], [-0.33, 0.70, 0.0290, -16, -1],
	[0.01, 0.73, 0.0315, 168, 1], [0.32, 0.70, 0.0290, 10, -1]]

static var _card_mat: StandardMaterial3D
static var _weed_mat: StandardMaterial3D
static var _weed_under: ArrayMesh
static var _weed_over: ArrayMesh

var open := 0.0: set = set_open
var _lid: Node3D
var _front: Node3D
var _ears: Array = []        # the lid's side flaps, left then right


## `fish` makes one mumper, about as long as it should be, centred, nose along X.
static func make(fish: Callable, label: Material) -> BaitBox:
	var b := BaitBox.new()
	b._build(fish, label)
	return b


func set_open(v: float) -> void:
	open = clampf(v, 0.0, 1.0)
	if _lid == null:
		return
	# the lid comes most of the way over before its flaps fold down and tuck in
	_lid.rotation.x = -deg_to_rad(LID_OPEN) * open
	var fold := deg_to_rad(lerpf(90.0, 32.0, smoothstep(0.0, 0.7, open)))
	_front.rotation.x = fold
	_ears[0].rotation.z = fold
	_ears[1].rotation.z = -fold


func _build(fish: Callable, label: Material) -> void:
	var w := SIZE.x
	var h := SIZE.y
	var d := SIZE.z
	var tray := Node3D.new()
	tray.position.z = BACK
	add_child(tray)
	var side := PackedVector2Array([Vector2(0, 0), Vector2(d, 0), Vector2(d, h), Vector2(0, h)])
	var long := PackedVector2Array([Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), Vector2(w * 0.5, h), Vector2(-w * 0.5, h)])
	_panel(tray, PackedVector2Array([Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), Vector2(w * 0.5, d), Vector2(-w * 0.5, d)]), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, CARD * 0.5, 0)))
	_panel(tray, long, Transform3D(Basis.IDENTITY, Vector3(0, 0, CARD * 0.5)))
	_panel(tray, long, Transform3D(Basis.IDENTITY, Vector3(0, 0, d - CARD * 0.5)))
	for s in [-1, 1]:
		_panel(tray, side, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(s * (w - CARD) * 0.5, 0, 0)))
	# the lid, drawn flat over the tray: its hinge is the top of the back wall
	_lid = Node3D.new()
	_lid.position = Vector3(0, h + CARD * 0.5, 0)
	tray.add_child(_lid)
	var flat := Basis(Vector3.RIGHT, PI * 0.5)
	_panel(_lid, PackedVector2Array([Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), Vector2(w * 0.5, d), Vector2(-w * 0.5, d)]), Transform3D(flat, Vector3.ZERO))
	_front = Node3D.new()
	_front.position = Vector3(0, 0, d - CARD * 2.0)
	_lid.add_child(_front)
	var fw := w * 0.5 - 0.004
	_panel(_front, PackedVector2Array([Vector2(-fw, 0), Vector2(fw, 0), Vector2(fw, FLAP * 0.55), Vector2(fw - 0.012, FLAP), Vector2(-fw + 0.012, FLAP), Vector2(-fw, FLAP * 0.55)]), Transform3D(flat, Vector3.ZERO))
	for s in [-1, 1]:
		var ear := Node3D.new()
		ear.position = Vector3(s * (w * 0.5 - CARD * 2.0), 0, 0)
		_lid.add_child(ear)
		var e: float = FLAP * 0.8 * s
		_panel(ear, PackedVector2Array([Vector2(0, 0.006), Vector2(e, 0.014), Vector2(e, d - 0.026), Vector2(0, d - 0.010)]), Transform3D(flat, Vector3.ZERO))
		_ears.append(ear)
	# the label, stamped on the lid by hand, so not quite straight
	var stamp := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.136, 0.072)
	stamp.mesh = q
	stamp.material_override = label
	stamp.transform = Transform3D(Basis(Vector3.UP, 0.05) * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.002, CARD * 0.5 + 0.0004, d * 0.5))
	_lid.add_child(stamp)
	# what's in it
	if _weed_under == null:
		_weed_under = _weed(74, 0.010, 0.027, 11)
		_weed_over = _weed(11, 0.033, 0.036, 21)
	for m in [_weed_under, _weed_over]:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = _weed_material()
		tray.add_child(mi)
	var bed := MeshInstance3D.new()      # (dark underneath, so no cardboard shows between the strands)
	var bm := BoxMesh.new()
	bm.size = Vector3(w - 0.005, 0.014, d - 0.005)
	bed.mesh = bm
	bed.position = Vector3(0, 0.009, d * 0.5)
	bed.material_override = ItemView._mat(Color("262c15"), 0.6)
	tray.add_child(bed)
	for f in FISH:
		var one: Node3D = fish.call()
		var lie := Node3D.new()
		lie.add_child(one)
		lie.basis = Basis(Vector3.UP, deg_to_rad(f[3])) * Basis(Vector3.RIGHT, PI * 0.5 * f[4])
		lie.position = Vector3(f[0] * w, f[2], f[1] * d)
		tray.add_child(lie)
	set_open(open)


## A flat piece of card cut to `pts`, its cut edges a shade darker.
func _panel(parent: Node3D, pts: PackedVector2Array, at: Transform3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := Geometry2D.triangulate_polygon(pts)
	for f in [1, -1]:
		for i in range(0, tris.size(), 3):
			var t := [pts[tris[i]], pts[tris[i + 1]], pts[tris[i + 2]]]
			var ccw: bool = (t[1] - t[0]).cross(t[2] - t[0]) > 0.0
			if ccw == (f == 1):          # (clockwise faces the camera)
				t.reverse()
			for p in t:
				st.set_color(Color.WHITE)
				st.set_normal(Vector3(0, 0, f))
				st.set_uv(p * 9.0)
				st.add_vertex(Vector3(p.x, p.y, f * CARD * 0.5))
	var turn := 1.0 if not Geometry2D.is_polygon_clockwise(pts) else -1.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var n := Vector3((b - a).y, -(b - a).x, 0).normalized() * turn
		var q := [Vector3(a.x, a.y, -CARD * 0.5), Vector3(b.x, b.y, -CARD * 0.5), Vector3(b.x, b.y, CARD * 0.5), Vector3(a.x, a.y, CARD * 0.5)]
		for k in ([0, 2, 1, 0, 3, 2] if turn > 0.0 else [0, 1, 2, 0, 2, 3]):
			st.set_color(Color(0.72, 0.68, 0.62))
			st.set_normal(n)
			st.set_uv(Vector2(q[k].x, q[k].y) * 9.0)
			st.add_vertex(q[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _card()
	mi.transform = at
	parent.add_child(mi)


static func _card() -> StandardMaterial3D:
	if _card_mat == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var img := Image.create(128, 128, true, Image.FORMAT_RGB8)
		for y in 128:
			var band := 0.975 if y % 8 < 2 else 1.0      # (the ridges inside the card, just showing)
			for x in 128:
				var v := band * rng.randf_range(0.95, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		for i in 150:                                     # flecks and fibres
			var at := Vector2i(rng.randi_range(0, 122), rng.randi_range(0, 127))
			var c := rng.randf_range(0.80, 0.92)
			for k in rng.randi_range(1, 5):
				img.set_pixel(at.x + k, at.y, Color(c, c, c))
		img.generate_mipmaps()
		_card_mat = StandardMaterial3D.new()
		_card_mat.albedo_color = Color("9c7347")
		_card_mat.albedo_texture = ImageTexture.create_from_image(img)
		_card_mat.vertex_color_use_as_albedo = true
		_card_mat.roughness = 0.95
		_card_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return _card_mat


static func _weed_material() -> StandardMaterial3D:
	if _weed_mat == null:
		_weed_mat = StandardMaterial3D.new()
		_weed_mat.vertex_color_use_as_albedo = true
		_weed_mat.vertex_color_is_srgb = true
		_weed_mat.roughness = 0.32          # wet
		_weed_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _weed_mat


## `n` ruffled strands of kelp lying every which way between two heights, inside the tray.
static func _weed(n: int, low: float, high: float, seed_n: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lim := Vector2(SIZE.x * 0.5 - 0.006, SIZE.z - 0.006)
	var row := 0
	for s in n:
		var p := Vector2(rng.randf_range(-lim.x, lim.x), rng.randf_range(0.006, lim.y))
		var dir := rng.randf_range(0, TAU)
		var bend := rng.randf_range(-0.22, 0.22)
		var y := lerpf(low, high, float(s) / n)
		var wide := rng.randf_range(0.0030, 0.0062)
		var col: Color = (WEED[rng.randi() % WEED.size()] as Color).lightened(0.10 * float(s) / n)
		var ph := rng.randf_range(0, TAU)
		var steps := 14
		for i in steps + 1:
			var t := float(i) / steps
			var across := Vector2(-sin(dir), cos(dir))
			var half := wide * (0.35 + 0.65 * sin(PI * clampf(t * 0.94 + 0.06, 0, 1)))
			for k in 3:                     # left edge, rib, right edge
				var o := p + across * half * (k - 1)
				var ruffle := 0.0 if k == 1 else 0.0016 * sin(i * 1.9 + ph + k)
				st.set_color(col.darkened(0.22) if k == 1 else col.lightened(0.06 * sin(i * 1.3 + ph)))
				st.add_vertex(Vector3(clampf(o.x, -lim.x, lim.x), y + 0.0022 * sin(t * 5.0 + ph) + ruffle, clampf(o.y, 0.005, lim.y)))
			if i > 0:
				for k in 2:
					for v in [row - 3 + k, row - 2 + k, row + k, row - 2 + k, row + 1 + k, row + k]:
						st.add_index(v)
			row += 3
			dir += bend
			var next := p + Vector2(cos(dir), sin(dir)) * 0.0058
			if absf(next.x) > lim.x or next.y < 0.005 or next.y > lim.y:
				dir += 0.9                   # (curls back from the side of the box)
				next = p + Vector2(cos(dir), sin(dir)) * 0.0058
			p = next
	st.generate_normals()
	return st.commit()
