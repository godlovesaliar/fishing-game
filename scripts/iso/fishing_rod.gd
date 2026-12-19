class_name FishingRod
extends Node3D
## A rod and reel built from the equipped gear: cork (or foam) grips, reel seat, a
## tapered blank with its guides, and the reel from assets/models/reels/ (the same
## models as the reel in the corner of the fishing view) clipped into the seat.
##
## Frame (metres): the origin is the middle of the rod hand's grip, +Y runs up the
## blank to the tip, +Z is the top of the rod and +X its right side. A spinning reel
## hangs under the rod (-Z) with its guides; a baitcaster sits on top (+Z) and its
## guides run along the top. Both reels crank with the left hand (handle on -X).
##
## The blank is a chain of joints, so it bends: bend(axis_dir, angle) curves it toward
## a direction, loaded more toward the tip on fast-action rods. The line runs from the
## spool through every guide to the tip.

## rod id -> [length m, blank colour, wrap colour, grip]   (colours match build_items.py)
const RODS := {
	"ultralight_spinning": [1.68, Color(0.55, 0.68, 0.78), Color(0.20, 0.30, 0.50), "cork"],
	"ml_spinning": [1.98, Color(0.20, 0.36, 0.22), Color(0.80, 0.66, 0.26), "cork"],
	"medium_spinning": [2.03, Color(0.12, 0.12, 0.13), Color(0.72, 0.16, 0.13), "cork"],
	"mh_baitcaster": [2.13, Color(0.22, 0.22, 0.25), Color(0.82, 0.64, 0.24), "foam"],
	"heavy_baitcaster": [2.18, Color(0.38, 0.10, 0.10), Color(0.10, 0.10, 0.10), "foam"],
	# the kids' push-button combo story mode starts with: a short pink stick, a moulded
	# plastic pistol grip with stars and hearts on it, and a spincast reel (SpincastReel)
	"princess_rod": [1.15, Color(0.97, 0.56, 0.76), Color(0.62, 0.26, 0.62), "kids"],
}
const REEL_DIR := "res://assets/models/reels/"
const LINE_COLORS := {"mono": Color("d8dcc8"), "fluorocarbon": Color("c9d6d4"), "braid": Color("56704a")}
const C_CORK := Color(0.76, 0.60, 0.42)
const C_FOAM := Color(0.10, 0.10, 0.11)
const C_SEAT := Color(0.09, 0.09, 0.10)
const C_STEEL := Color(0.70, 0.70, 0.68)
const SEGMENTS := 12
## Where the reel's handle axis and knob sit, in the reel model's own frame (see
## tools/blender/build_fight_reels.py; Blender (x, y, z) -> Godot (x, z, -y)).
const SPIN_KNOB := Vector3(0.0, 0.046, 0.013)      # from the Handle node's origin
const CAST_KNOB := Vector3(0.030, 0.0, -0.010)
const SPIN_DROP := 0.113     # rod axis above the spinning reel's origin
const CAST_LIFT := 0.047     # rod axis below the baitcaster's origin

var spinning := true
var spincast := false        # a push-button reel on top (kids' combo); `spinning` is false then
var button: Node3D           # spincast: the thumb button (pressed through the cast)
var button_press := 0.0      # 0 up .. 1 held down
var _angler: Node            # who holds this rod (to know when the thumb is on the button)
var length := 2.03
var butt := -0.30            # y of the butt cap
var blank_start := 0.18      # y where the bare blank leaves the fore grip
var joints: Array[Node3D] = []
var blank_color := Color.BLACK
var wrap_color := Color.BLACK    # the guides' thread wraps
var tip: Marker3D
var reel: Node3D             # the reel model (Body, Spool, Handle ... inside)
var handle: Node3D
var rotor: Node3D            # spinning: turns with the handle
var spool: Node3D
var knob: Marker3D           # on the handle: where the cranking hand holds
var guides: Array[Node3D] = []   # ring centres, base to tip
var line_mesh: ImmediateMesh
var line_color := Color("d8dcc8")
var _weights: Array[float] = []
var _handle_rest: Transform3D
var _spool_out := Vector3.ZERO   # where the line leaves the reel (rod frame)
var _mats := {}
var crank := 0.0              # handle angle (radians)
## The bend now: axis (in the rod frame, across the blank) times the angle at the tip.
var bend_vec := Vector3.ZERO


static func make(rod: RodData, reel_d: ReelData, line: LineData) -> FishingRod:
	var r := FishingRod.new()
	r.build(rod, reel_d, line)
	return r


func build(rod: RodData, reel_d: ReelData, line: LineData) -> void:
	var id := String(rod.id) if rod else "medium_spinning"
	spinning = rod == null or rod.rod_type == "spinning"
	spincast = rod != null and rod.rod_type == "spincast"
	var spec: Array = RODS.get(id, RODS["princess_rod" if spincast else ("mh_baitcaster" if not spinning else "medium_spinning")])
	length = spec[0]
	if line:
		line_color = LINE_COLORS.get(line.line_type, line_color)
	var reel_id := String(reel_d.id) if reel_d and (reel_d.reel_type == "spinning") == spinning else ("basic_spinning" if spinning else "basic_baitcast")
	if spincast:
		_build_kids_handle(spec[1], spec[2])
	else:
		_build_handle(spec[3] == "cork", spec[2])
	_build_blank(spec[1], spec[2], rod.power if rod else 0.5)
	if spincast:
		_build_spincast_reel()
	else:
		_build_reel(reel_id)
	line_mesh = ImmediateMesh.new()
	var lm := MeshInstance3D.new()
	lm.mesh = line_mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = line_color
	lm.material_override = mat
	lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lm)
	set_crank(0.0)
	_update_line()


## Tip position in global space.
func tip_position() -> Vector3:
	return tip.global_position


## The blank from the fore grip to the tip, along its bend (global space).
func blank_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	for j in joints:
		out.append(j.global_position)
	out.append(tip.global_position)
	return out


## Curves the blank toward `toward` (a direction in the rod's frame) by `angle` radians
## at the tip. The part of `toward` along the blank is ignored.
func bend(toward: Vector3, angle: float) -> void:
	var perp := toward - Vector3.UP * toward.y
	if perp.length() < 0.0001 or absf(angle) < 0.0001:
		set_bend_vec(Vector3.ZERO)
		return
	set_bend_vec(Vector3.UP.cross(perp.normalized()) * angle)


## The bend as one vector: its direction is the axis the blank curls about, its
## length the total angle at the tip.
func set_bend_vec(v: Vector3) -> void:
	bend_vec = v
	var ang := v.length()
	var axis := v / ang if ang > 0.0001 else Vector3.RIGHT
	for i in joints.size():
		var j := joints[i]
		j.basis = Basis(axis, ang * _weights[i]) if ang > 0.0001 else Basis.IDENTITY
	_update_line()


## Turns the handle (and with it the rotor or spool).
func set_crank(angle: float) -> void:
	crank = angle
	if handle:
		handle.transform = _handle_rest * Transform3D(Basis(Vector3(0, 0, 1), -angle), Vector3.ZERO)
	if rotor:
		rotor.basis = Basis(Vector3.RIGHT, angle * 5.2)
	elif spincast:
		pass   # (the spool is under the cover)
	elif spool:
		spool.basis = Basis(Vector3(0, 0, 1), -angle * 6.3)


## Where the cranking hand holds the knob, in the rod frame.
func knob_position() -> Vector3:
	return reel.transform * handle.transform * knob.position


## The handle's axis in the rod frame, pointing out of the reel toward the knob side.
func handle_axis() -> Vector3:
	return Vector3(-1, 0, 0)


func _process(dt: float) -> void:
	if spincast:
		# the thumb holds the button down from the back cast until the release point, then
		# lets go and the line flies (the angler doesn't know about buttons: we ask it)
		var down := false
		var a := _holder()
		if a and String(a.get("state")) == "cast" and a.has_method("at_release_point"):
			down = not a.call("at_release_point")
		button_press = move_toward(button_press, 1.0 if down else 0.0, dt * (14.0 if down else 9.0))
		if reel:
			SpincastReel.press(reel, button_press)
	_update_line()


func _holder() -> Node:
	if _angler == null or not is_instance_valid(_angler):
		_angler = null
		var p := get_parent()
		while p:
			if p.has_method("at_release_point"):
				_angler = p
				break
			p = p.get_parent()
	return _angler


# ------------------------------------------------------------ building

func _mat(c: Color, rough := 0.6, metal := 0.0) -> StandardMaterial3D:
	var key := [c.to_html(), rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m


## A tapered tube along +Y from y0 to y1 (radii r0, r1), closed at both ends.
func _tube(st: SurfaceTool, y0: float, y1: float, r0: float, r1: float, n := 10, x := 0.0, z := 0.0) -> void:
	for k in n:
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		var c0 := Vector3(cos(a0), 0, sin(a0))
		var c1 := Vector3(cos(a1), 0, sin(a1))
		var o := Vector3(x, 0, z)
		var p00 := o + c0 * r0 + Vector3(0, y0, 0)
		var p01 := o + c1 * r0 + Vector3(0, y0, 0)
		var p10 := o + c0 * r1 + Vector3(0, y1, 0)
		var p11 := o + c1 * r1 + Vector3(0, y1, 0)
		for v in [[p00, c0], [p10, c0], [p11, c1], [p00, c0], [p11, c1], [p01, c1]]:
			st.set_normal(v[1])
			st.add_vertex(v[0])
		# caps
		st.set_normal(Vector3.DOWN)
		st.add_vertex(o + Vector3(0, y0, 0)); st.add_vertex(p00); st.add_vertex(p01)
		st.set_normal(Vector3.UP)
		st.add_vertex(o + Vector3(0, y1, 0)); st.add_vertex(p11); st.add_vertex(p10)


func _mesh_node(parent: Node3D, parts: Array) -> MeshInstance3D:
	## parts: [[color, rough, metal, callable(st)] ...] -> one mesh, a surface per part
	var mesh := ArrayMesh.new()
	for p in parts:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		(p[3] as Callable).call(st)
		st.set_material(_mat(p[0], p[1], p[2]))
		st.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	parent.add_child(mi)
	return mi


func _build_handle(cork: bool, wrap: Color) -> void:
	var grip_c := C_CORK if cork else C_FOAM
	if spinning:
		butt = -0.30
		_mesh_node(self, [
			[C_SEAT, 0.8, 0.0, func(st): _tube(st, butt, butt + 0.018, 0.017, 0.0165, 12)],
			[grip_c, 0.95, 0.0, func(st):
				_tube(st, butt + 0.018, -0.17, 0.0155, 0.016, 12)
				_tube(st, -0.17, -0.06, 0.016, 0.0145, 12)
				_tube(st, 0.06, 0.12, 0.0135, 0.0125, 12)
				_tube(st, 0.12, 0.17, 0.0125, 0.0108, 12)],
			[C_SEAT, 0.5, 0.1, func(st): _tube(st, -0.06, 0.06, 0.0122, 0.0122, 12)],
			[C_STEEL, 0.35, 0.8, func(st):
				_tube(st, -0.058, -0.042, 0.0138, 0.0138, 12)
				_tube(st, 0.042, 0.058, 0.0138, 0.0138, 12)
				_tube(st, 0.17, 0.178, 0.0098, 0.0094, 10)],
		])
		blank_start = 0.178
	else:
		butt = -0.32
		_mesh_node(self, [
			[C_SEAT, 0.8, 0.0, func(st): _tube(st, butt, butt + 0.018, 0.016, 0.0155, 12)],
			[grip_c, 0.9, 0.0, func(st):
				_tube(st, butt + 0.018, -0.15, 0.0145, 0.0155, 12)
				_tube(st, -0.15, -0.07, 0.0155, 0.0138, 12)
				_tube(st, 0.10, 0.16, 0.0128, 0.0105, 12)],
			[C_SEAT, 0.45, 0.15, func(st):
				_tube(st, -0.07, 0.10, 0.0128, 0.0124, 12)
				# the trigger under the seat, for the rod hand's index finger
				_tube(st, -0.028, 0.0, 0.0035, 0.003, 6, 0.0, -0.022)
				_tube(st, -0.02, -0.006, 0.006, 0.004, 6, 0.0, -0.016)],
			[C_STEEL, 0.35, 0.8, func(st): _tube(st, 0.16, 0.168, 0.0094, 0.0090, 10)],
		])
		blank_start = 0.168


func _build_blank(blank_c: Color, wrap_c: Color, power: float) -> void:
	blank_color = blank_c
	wrap_color = wrap_c
	var top := length + butt          # tip y
	var span := top - blank_start
	var seg := span / SEGMENTS
	# Fast-action rods bend mostly in the top third; heavier rods even more so.
	var expo := lerpf(1.6, 2.6, clampf(power, 0.0, 1.0))
	var total := 0.0
	for i in SEGMENTS:
		var w := pow(float(i + 1) / SEGMENTS, expo)
		_weights.append(w)
		total += w
	for i in SEGMENTS:
		_weights[i] /= total
	var r_base := (0.0085 if spincast else 0.0074) + 0.0012 * power
	var r_tip := 0.0026 if spincast else 0.0016
	var parent: Node3D = self
	var start_y := blank_start
	for i in SEGMENTS:
		var j := Node3D.new()
		j.name = "Blank%d" % i
		j.position = Vector3(0, start_y if i == 0 else seg, 0)
		parent.add_child(j)
		joints.append(j)
		var r0 := lerpf(r_base, r_tip, float(i) / SEGMENTS)
		var r1 := lerpf(r_base, r_tip, float(i + 1) / SEGMENTS)
		_mesh_node(j, [[blank_c, 0.35, 0.1, func(st): _tube(st, 0.0, seg + 0.0005, r0, r1, 8)]])
		parent = j
		start_y = 0.0
	tip = Marker3D.new()
	tip.position = Vector3(0, seg, 0)
	parent.add_child(tip)
	# guides: fraction up the blank, ring radius, height of the ring centre off the blank
	var g: Array
	if spincast:
		g = [[0.30, 0.0060, 0.014], [0.62, 0.0050, 0.012], [0.88, 0.0042, 0.010]]
	elif spinning:
		g = [[0.13, 0.017, 0.050], [0.28, 0.011, 0.032], [0.43, 0.0075, 0.021], [0.57, 0.0058, 0.016],
			[0.70, 0.0050, 0.013], [0.82, 0.0044, 0.011], [0.92, 0.0040, 0.009]]
	else:
		g = [[0.10, 0.0062, 0.016], [0.22, 0.0055, 0.014], [0.34, 0.0050, 0.012], [0.46, 0.0046, 0.011],
			[0.57, 0.0043, 0.010], [0.67, 0.0040, 0.009], [0.76, 0.0038, 0.0085], [0.85, 0.0036, 0.008], [0.93, 0.0034, 0.0075]]
	var side := -1.0 if spinning else 1.0
	for spec in g:
		var along: float = spec[0] * span
		var i := mini(int(along / seg), SEGMENTS - 1)
		var y := along - i * seg
		var ring: float = spec[1]
		var h: float = spec[2]
		var r_here := lerpf(r_base, r_tip, along / span)
		_mesh_node(joints[i], [
			[wrap_c, 0.5, 0.0, func(st): _tube(st, y - 0.012, y + 0.012, r_here + 0.0007, r_here + 0.0007, 8)],
			[C_STEEL, 0.3, 0.85, func(st):
				_ring(st, y, side * h, ring, 0.0012)
				_strut(st, Vector3(0, y - h * 0.6, side * r_here), Vector3(0, y, side * (h - ring)), 0.0010)
				_strut(st, Vector3(0, y + h * 0.3, side * r_here), Vector3(0, y, side * (h - ring)), 0.0010)],
		])
		var c := Marker3D.new()
		c.position = Vector3(0, y, side * h)
		joints[i].add_child(c)
		guides.append(c)
	# tip top
	_mesh_node(tip, [[C_STEEL, 0.3, 0.85, func(st): _ring(st, 0.0, 0.0, 0.0028, 0.0009)]])


## A guide ring: a torus round the blank's axis direction, centred off the blank at z.
func _ring(st: SurfaceTool, y: float, z: float, r: float, thick: float) -> void:
	var n := 10
	var m := 4
	for k in n:
		for l in m:
			var quad: Array = []
			for dk in [0, 1]:
				for dl in [0, 1]:
					var a: float = TAU * (k + dk) / n
					var b: float = TAU * (l + dl) / m
					# ring lies in the XZ plane (the blank runs through it along Y)
					var ring_dir := Vector3(cos(a), 0, sin(a))
					var nrm := ring_dir * cos(b) + Vector3.UP * sin(b)
					quad.append([Vector3(0, y, z) + ring_dir * r + nrm * thick, nrm])
			for idx in [0, 2, 3, 0, 3, 1]:
				st.set_normal(quad[idx][1])
				st.add_vertex(quad[idx][0])


func _strut(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var d := b - a
	var ax := d.normalized()
	var u := ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
	var v := ax.cross(u)
	var n := 4
	for k in n:
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		var c0 := u * cos(a0) + v * sin(a0)
		var c1 := u * cos(a1) + v * sin(a1)
		for p in [[a + c0 * r, c0], [b + c0 * r, c0], [b + c1 * r, c1], [a + c0 * r, c0], [b + c1 * r, c1], [a + c1 * r, c1]]:
			st.set_normal(p[1])
			st.add_vertex(p[0])


func _build_reel(reel_id: String) -> void:
	var path := REEL_DIR + reel_id + ".glb"
	if not ResourceLoader.exists(path):
		path = REEL_DIR + ("basic_spinning" if spinning else "basic_baitcast") + ".glb"
	reel = Node3D.new()
	reel.name = "Reel"
	add_child(reel)
	if ResourceLoader.exists(path):
		reel.add_child((load(path) as PackedScene).instantiate())
	# reel model: +X toward the tip, +Y away from the rod (down for spinning), +Z its right
	# rod frame: +Y tip, +Z top, +X right
	if spinning:
		reel.transform = Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3(0, 0.0, -SPIN_DROP))
	else:
		reel.transform = Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3(0, 0.035, CAST_LIFT))
	handle = reel.find_child("Handle", true, false) as Node3D
	rotor = reel.find_child("Rotor", true, false) as Node3D
	spool = reel.find_child("Spool", true, false) as Node3D
	var line_node := reel.find_child("Line", true, false) as Node3D
	if line_node:
		# the wound line is a unit-radius cylinder; show the spool most of the way full
		if spinning:
			line_node.scale = Vector3(1.0, 0.020, 0.020)
		else:
			line_node.scale = Vector3(0.0165, 0.0165, 1.0)
		for mi in line_node.find_children("*", "MeshInstance3D", true, true) + ([line_node] if line_node is MeshInstance3D else []):
			var m := StandardMaterial3D.new()
			m.albedo_color = line_color
			m.roughness = 0.6
			(mi as MeshInstance3D).material_override = m
	if handle == null:
		handle = Node3D.new()
		reel.add_child(handle)
	if spinning:
		# the model's handle is on the right: mirror it to the left for a left-hand crank
		handle.transform = Transform3D(Basis(Vector3.RIGHT, PI), Vector3(handle.position.x, handle.position.y, -handle.position.z))
	_handle_rest = handle.transform
	knob = Marker3D.new()
	knob.position = SPIN_KNOB if spinning else CAST_KNOB
	handle.add_child(knob)
	_spool_out = Vector3(0, 0.066, -SPIN_DROP + 0.021) if spinning else Vector3(0, 0.035 + 0.036, CAST_LIFT - 0.002)


## The kids' grip: one piece of moulded pink plastic, a pistol grip with a finger hook
## under the reel and a fat end knob, with stars and hearts on its sides.
func _build_kids_handle(pink: Color, accent: Color) -> void:
	butt = -0.26
	var deep := pink.darkened(0.18)
	_mesh_node(self, [
		[accent, 0.5, 0.0, func(st):
			_tube(st, butt, butt + 0.022, 0.0175, 0.0185, 14)          # the end knob
			_tube(st, 0.07, 0.085, 0.0150, 0.0120, 12)],               # the collar where the blank goes in
		[pink, 0.55, 0.0, func(st):
			_tube(st, butt + 0.022, -0.17, 0.0170, 0.0160, 14)
			_tube(st, -0.17, -0.05, 0.0160, 0.0150, 14)
			_tube(st, -0.05, 0.07, 0.0150, 0.0145, 14)],               # the reel seat, all one moulding
		[deep, 0.6, 0.0, func(st):
			# the finger hook under the reel, for the rod hand's index finger
			_tube(st, -0.045, -0.012, 0.0055, 0.0050, 8, 0.0, -0.024)
			_tube(st, -0.035, -0.020, 0.0090, 0.0060, 8, 0.0, -0.016)
			# moulded ribs along the grip
			for k in 4:
				var y := butt + 0.045 + k * 0.035
				_tube(st, y, y + 0.006, 0.0172, 0.0168, 14)],
	])
	# stickers along both sides of the grip
	var stickers := [["star", -0.20, Color(0.99, 0.82, 0.30)], ["heart", -0.155, Color(0.52, 0.80, 0.94)],
		["star", -0.11, Color(0.98, 0.98, 0.98)], ["heart", -0.07, Color(0.84, 0.25, 0.53)]]
	for side in [-1.0, 1.0]:
		for s in stickers:
			var r := 0.0165
			SpincastReel._decal(self, s[0], Vector3(side * r, s[1], 0.003 * side), Vector3(side, 0, 0), 0.0062 if s[0] == "star" else 0.0052, s[2])
	blank_start = 0.085


## The push-button reel (SpincastReel) on top of the grip, crank on the left.
func _build_spincast_reel() -> void:
	reel = SpincastReel.make(line_color)
	reel.name = "Reel"
	add_child(reel)
	# reel frame: +X toward the tip, +Y up off the rod, +Z its right (as the reel models)
	var seat_top := 0.0145
	reel.transform = Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3(0, 0.0, seat_top))
	handle = reel.find_child("Handle", true, false) as Node3D
	spool = reel.find_child("Spool", true, false) as Node3D
	button = reel.find_child("Button", true, false) as Node3D
	_handle_rest = handle.transform
	knob = Marker3D.new()
	knob.position = SpincastReel.KNOB
	handle.add_child(knob)
	_spool_out = reel.transform * SpincastReel.EYELET


# ------------------------------------------------------------ line

func _update_line() -> void:
	if line_mesh == null:
		return
	line_mesh.clear_surfaces()
	line_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	line_mesh.surface_add_vertex(_spool_out)
	var inv := global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
	for g in guides:
		line_mesh.surface_add_vertex(inv * g.global_position if is_inside_tree() else _local_of(g))
	line_mesh.surface_add_vertex(inv * tip.global_position if is_inside_tree() else _local_of(tip))
	line_mesh.surface_end()


func _local_of(n: Node3D) -> Vector3:
	var t := n.transform
	var p := n.get_parent() as Node3D
	while p and p != self:
		t = p.transform * t
		p = p.get_parent() as Node3D
	return t.origin
