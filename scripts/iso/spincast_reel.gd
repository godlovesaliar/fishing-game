class_name SpincastReel
extends RefCounted
## The push-button (spincast) reel on a kids' combo, built from simple shapes: a round
## egg of a cover with the line hole in its nose, a thumb button at the back, and a fat
## crank knob made for small hands. There is no reel model file for it, so the rod in
## hand, the reel in the corner of the fishing view and the item pictures all build it here.
##
## Frame (metres), the same as the reel models in assets/models/reels/: +X toward the
## rod tip, +Y away from the rod (a spincast reel rides on top of it, like a baitcaster),
## +Z the reel's right. The foot sits on the rod at the origin. The crank is on the left
## (-Z), like every reel in this game, and turns about Z.
##
## The parts are MeshInstance3Ds named like the reel models' parts (Body, Cover, Spool,
## Line, Handle, Drag) plus Button, so ReelView and FishingRod can find and move them.
## Line is a unit-radius cylinder along X: scale it (1, r, r) to show r metres of line.

const C_PINK := Color(0.96, 0.47, 0.70)
const C_PINK_DARK := Color(0.84, 0.25, 0.53)
const C_WHITE := Color(0.97, 0.94, 0.96)
const C_PURPLE := Color(0.66, 0.36, 0.74)
const C_SKY := Color(0.52, 0.80, 0.94)
const C_GOLD := Color(0.99, 0.82, 0.30)
const C_STEEL := Color(0.75, 0.75, 0.74)

const AXIS_Y := 0.040        # height of the reel's axis over the rod
const R_BODY := 0.026        # the cover's radius
const COVER_LEN := 1.45      # the cover is a sphere stretched this much along X
const COVER_X := 0.004       # the cover's centre
## Where the line comes out of the cover's nose (the eyelet), in the reel frame.
const EYELET := Vector3(COVER_X + R_BODY * COVER_LEN + 0.001, AXIS_Y, 0.0)
## The crank's axle on the left side, and where the knob sits from it.
const HANDLE_AT := Vector3(-0.012, AXIS_Y, -0.030)
const KNOB := Vector3(0.0, -0.030, -0.016)
## The thumb button's hinge (at its front edge) and how far it tips down when pressed.
const BUTTON_AT := Vector3(-0.024, AXIS_Y + 0.027, 0.0)
const BUTTON_TRAVEL := 0.30  # radians
## Line on the spool, empty to full (radius in m), inside the cover.
const ARBOR := 0.007
const LIP := 0.017


## The whole reel. `see_through` makes the cover glassy, so the line on the spool shows
## (the reel in the corner of the fishing view).
static func make(line_color := Color("d8dcc8"), see_through := false) -> Node3D:
	var root := Node3D.new()
	root.name = "SpincastReel"
	var along_x := Basis(Vector3(0, 0, 1), -PI / 2.0)   # a Y-axis primitive turned onto +X
	var along_z := Basis(Vector3(1, 0, 0), PI / 2.0)
	# the foot on the rod, and a stem up to the reel
	_part(root, "Foot", _box(Vector3(0.034, 0.006, 0.012)), Vector3(0, 0.003, 0), C_PINK_DARK)
	_part(root, "Stem", _box(Vector3(0.012, AXIS_Y - R_BODY + 0.006, 0.010)), Vector3(-0.004, (AXIS_Y - R_BODY + 0.006) / 2.0, 0), C_PINK_DARK)
	# the back half: a short pink drum and a rounded cap
	var body := _part(root, "Body", _cyl(R_BODY, R_BODY * 0.98, 0.026, along_x), Vector3(-0.017, AXIS_Y, 0), C_PINK)
	_part(body, "BackCap", _sphere(R_BODY * 0.98, Basis.from_scale(Vector3(0.42, 1, 1))), Vector3(-0.013, 0, 0), C_PINK)
	# the seam ring between the cover and the body, ridged for grip
	_part(root, "Seam", _torus(R_BODY - 0.0015, R_BODY + 0.0025, along_x), Vector3(-0.003, AXIS_Y, 0), C_PINK_DARK)
	for k in 14:
		var a := TAU * k / 14.0
		_part(root, "Ridge%d" % k, _box(Vector3(0.007, 0.002, 0.0026)), Vector3(-0.003, AXIS_Y + cos(a) * (R_BODY + 0.0028), sin(a) * (R_BODY + 0.0028)), C_PINK_DARK).basis = Basis(Vector3.RIGHT, -a)
	# inside: the spool and the line wound on it
	_part(root, "Spool", _cyl(0.0065, 0.0065, 0.024, along_x), Vector3(0.004, AXIS_Y, 0), C_WHITE)
	var line := _part(root, "Line", _cyl(1.0, 1.0, 0.020, along_x), Vector3(0.004, AXIS_Y, 0), line_color)
	line.scale = Vector3(1.0, LIP, LIP)
	line.visible = see_through
	# the egg of a cover over the front, with a steel eyelet in its nose
	var cover := _part(root, "Cover", _sphere(R_BODY, Basis.from_scale(Vector3(COVER_LEN, 1, 1))), Vector3(COVER_X, AXIS_Y, 0), C_WHITE)
	if see_through:
		var m := cover.material_override as StandardMaterial3D
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.28
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_part(root, "Eyelet", _torus(0.0022, 0.0045, along_x), EYELET - Vector3(0.0008, 0, 0), C_STEEL, 0.3, 0.85)
	# stickers on the cover: a star on each side, hearts over the top
	_decal(cover, "star", Vector3(0.004, 0.004, R_BODY * 0.985), Vector3(0, 0, 1), 0.0085, C_GOLD)
	_decal(cover, "star", Vector3(0.004, 0.004, -R_BODY * 0.985), Vector3(0, 0, -1), 0.0085, C_GOLD)
	_decal(cover, "heart", Vector3(0.014, R_BODY * 0.93, 0.004), Vector3(0.25, 1, 0.15).normalized(), 0.0065, C_PINK_DARK)
	_decal(cover, "heart", Vector3(-0.004, R_BODY * 0.96, -0.009), Vector3(-0.05, 1, -0.3).normalized(), 0.005, C_SKY)
	_decal(body, "star", Vector3(-0.004, R_BODY * 0.99, 0.008), Vector3(0, 1, 0.3).normalized(), 0.005, C_WHITE)
	# the thumb button: a fat paddle over the back, hinged at its front edge
	var button := MeshInstance3D.new()
	button.name = "Button"
	button.position = BUTTON_AT
	root.add_child(button)
	var slope := Basis(Vector3(0, 0, 1), 0.62)    # sloping back and down behind the cap, toward the thumb
	var pad := _part(button, "Pad", _box(Vector3(0.032, 0.008, 0.026)), slope * Vector3(-0.016, 0.0, 0), C_PURPLE)
	pad.basis = slope
	for g in 3:
		_part(pad, "Grip%d" % g, _box(Vector3(0.0024, 0.0018, 0.020)), Vector3(-0.006 - g * 0.006, 0.0045, 0), C_PURPLE.darkened(0.25))
	# the crank on the left: boss, star drag, arm and a big round knob
	_part(root, "Boss", _cyl(0.008, 0.008, 0.006, along_z), HANDLE_AT + Vector3(0, 0, 0.004), C_PINK_DARK)
	var drag := _part(root, "Drag", _star_wheel(0.010, 0.004), HANDLE_AT + Vector3(0, 0, 0.0005), C_PURPLE)
	drag.basis = Basis.IDENTITY
	var handle := MeshInstance3D.new()
	handle.name = "Handle"
	handle.position = HANDLE_AT + Vector3(0, 0, -0.003)
	root.add_child(handle)
	_part(handle, "Arm", _box(Vector3(0.008, 0.034, 0.005)), Vector3(0, -0.015, -0.002), C_PINK_DARK)
	var knob := _part(handle, "Knob", _cyl(0.0105, 0.0095, 0.013, along_z), KNOB + Vector3(0, 0, 0.002), C_PINK)
	_part(knob, "KnobCap", _cyl(0.0075, 0.0075, 0.0025, along_z), Vector3(0, 0, -0.0075), C_SKY)
	return root


## Tips the button down: 0 up, 1 pressed all the way.
static func press(reel: Node3D, amount: float) -> void:
	var b := reel.find_child("Button", true, false) as Node3D
	if b:
		b.basis = Basis(Vector3(0, 0, 1), BUTTON_TRAVEL * clampf(amount, 0.0, 1.0))   # (the back end down toward the rod)


# ------------------------------------------------------------ shapes

static func _part(parent: Node3D, n: String, mesh: Mesh, at: Vector3, c: Color, rough := 0.45, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.position = at
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	mi.material_override = m
	parent.add_child(mi)
	return mi


## A primitive's surface with a rotation or squash baked into it (so the node itself can
## be turned and scaled freely).
static func _baked(p: PrimitiveMesh, b: Basis) -> ArrayMesh:
	var arr := p.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var nb := b.inverse().transposed()
	for i in v.size():
		v[i] = b * v[i]
		nrm[i] = (nb * nrm[i]).normalized()
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TANGENT] = null
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func _cyl(r0: float, r1: float, h: float, b := Basis.IDENTITY) -> ArrayMesh:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r0
	c.height = h
	c.radial_segments = 20
	c.rings = 1
	return _baked(c, b)


static func _sphere(r: float, b := Basis.IDENTITY) -> ArrayMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 24
	s.rings = 12
	return _baked(s, b)


static func _box(size: Vector3) -> ArrayMesh:
	var bx := BoxMesh.new()
	bx.size = size
	return _baked(bx, Basis.IDENTITY)


static func _torus(inner: float, outer: float, b := Basis.IDENTITY) -> ArrayMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 24
	t.ring_segments = 8
	return _baked(t, b)


## The star drag wheel: a flat star in the XY plane, thick along Z.
static func _star_wheel(r: float, thick: float) -> ArrayMesh:
	var pts := PackedVector2Array()
	for k in 12:
		var a := TAU * k / 12.0
		pts.append(Vector2(cos(a), sin(a)) * (r if k % 2 == 0 else r * 0.6))
	return _prism(pts, thick)


## A flat shape (outline in its own XY plane) extruded `thick` along Z, centred.
static func _prism(outline: PackedVector2Array, thick: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Vector2.ZERO
	for p in outline:
		c += p
	c /= outline.size()
	var n := outline.size()
	var h := thick / 2.0
	for i in n:
		var a := outline[i]
		var b := outline[(i + 1) % n]
		# faces
		st.set_normal(Vector3(0, 0, 1))
		st.add_vertex(Vector3(c.x, c.y, h)); st.add_vertex(Vector3(a.x, a.y, h)); st.add_vertex(Vector3(b.x, b.y, h))
		st.set_normal(Vector3(0, 0, -1))
		st.add_vertex(Vector3(c.x, c.y, -h)); st.add_vertex(Vector3(b.x, b.y, -h)); st.add_vertex(Vector3(a.x, a.y, -h))
		# rim
		var e := (b - a).normalized()
		var out := Vector3(e.y, -e.x, 0)
		st.set_normal(out)
		for v in [Vector3(a.x, a.y, h), Vector3(a.x, a.y, -h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, h), Vector3(b.x, b.y, -h), Vector3(b.x, b.y, h)]:
			st.add_vertex(v)
	return st.commit()


static func star_outline(r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 10:
		var a := PI / 2.0 + TAU * k / 10.0
		pts.append(Vector2(cos(a), sin(a)) * (r if k % 2 == 0 else r * 0.45))
	pts.reverse()   # (clockwise, so the faces point the right way)
	return pts


static func heart_outline(r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 28:
		var t := TAU * k / 28.0
		var x := 16.0 * pow(sin(t), 3)
		var y := 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
		pts.append(Vector2(x, y) * (r / 16.0))
	pts.reverse()
	return pts


## A little sticker: a flat star or heart lying on a surface at `at` facing `normal`.
static func _decal(parent: Node3D, shape: String, at: Vector3, normal: Vector3, r: float, c: Color) -> MeshInstance3D:
	var outline := star_outline(r) if shape == "star" else heart_outline(r)
	var mi := _part(parent, shape.capitalize(), _prism(outline, 0.0008), at, c, 0.5)
	var z := normal.normalized()
	var up := Vector3.RIGHT if absf(z.dot(Vector3.RIGHT)) < 0.9 else Vector3.UP
	var x := up.cross(z).normalized()
	mi.basis = Basis(x, z.cross(x), z)
	return mi
