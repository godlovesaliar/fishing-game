class_name BreadLoaf
extends RefCounted
## A sliced white loaf in a clear bag printed with red, yellow and blue dots, gathered at
## one end with a twist tie, or (at camp) half out of its open bag with a few slices lying
## flat beside it. Lies along X, tie at +X; about 1 long.

const SLICES := 12
const HALF := 0.37              # half the loaf's length
const NECK := 0.485             # where the tie is
const CRUST := Color("a8733f")
const CRUST_TOP := Color("84532c")
const CRUMB := Color("dccba4")
## Half a slice, from the bottom middle round to the top middle (z, y).
const EDGE := [[0.0, 0.0], [0.15, 0.0], [0.180, 0.018], [0.182, 0.12], [0.178, 0.215], [0.200, 0.250],
	[0.205, 0.295], [0.180, 0.345], [0.125, 0.385], [0.060, 0.402], [0.0, 0.406]]
const MID_Y := 0.20
const ROUND := 52               # points round the bag

static var _loaf: ArrayMesh
static var _bag: ArrayMesh
static var _loaf_open: ArrayMesh
static var _bag_open: ArrayMesh
static var _mats: Array = []


static func make() -> Node3D:
	if _loaf == null:
		_loaf = _slices(range(SLICES).map(func(s): return Transform3D(Basis.IDENTITY, Vector3(_slice_x(s), 0, 0))))
		_bag = _film(_closed_rings())
	var root := _wrapped(_loaf, _bag, 1)
	# the twist tie: a couple of turns round the neck, its ends twisted together
	var red := Color("c8262b")
	for k in 2:
		var turn := TorusMesh.new()
		turn.inner_radius = 0.026
		turn.outer_radius = 0.042
		turn.rings = 14
		turn.ring_segments = 6
		ItemView._add(root, turn, Vector3(NECK - 0.007 + k * 0.014, MID_Y, 0), red, Vector3.ONE, Vector3(0, 0, PI * 0.5 + 0.12 * (k * 2 - 1)))
	for s in [-1, 1]:
		ItemView._add(root, ItemView._box(Vector3(0.014, 0.085, 0.006)), Vector3(NECK + s * 0.018, MID_Y + 0.062, 0.030), red, Vector3.ONE, Vector3(0.5, 0.4 * s, -0.45 * s))
	return root


## The bag pushed back off half the loaf, the last slice leaning and three more laid flat.
static func make_open() -> Node3D:
	if _loaf_open == null:
		var at := []
		for s in 7:
			at.append(Transform3D(Basis.IDENTITY, Vector3(_slice_x(s), 0, 0)))
		at.append(Transform3D(Basis(Vector3.BACK, -0.24), Vector3(_slice_x(7) + 0.004, 0.0, 0)))
		var flat := Basis(Vector3.BACK, -PI * 0.5)
		at.append(Transform3D(Basis(Vector3.UP, 0.10) * flat, Vector3(0.245, 0.056, -0.03)))
		at.append(Transform3D(Basis(Vector3.UP, -0.28) * flat, Vector3(0.330, 0.112, 0.02)))
		at.append(Transform3D(Basis(Vector3.UP, 0.55) * flat, Vector3(0.080, 0.056, 0.440)))
		_loaf_open = _slices(at)
		_bag_open = _film(_open_rings())
	return _wrapped(_loaf_open, _bag_open, 2)


## Bread and bag together; `ink` is which print (1 tied, 2 open).
static func _wrapped(loaf: Mesh, bag: Mesh, ink_n: int) -> Node3D:
	if _mats.is_empty():
		var bread := StandardMaterial3D.new()
		bread.vertex_color_use_as_albedo = true
		bread.vertex_color_is_srgb = true
		bread.roughness = 0.9
		var ink := ShaderMaterial.new()
		ink.shader = preload("res://assets/shaders/bread_print.gdshader")
		var ink_open := ink.duplicate() as ShaderMaterial      # (its white end is bunched up at the mouth)
		ink_open.set_shader_parameter("clear_from", Vector2(-0.30, -0.075))
		var film := ShaderMaterial.new()
		film.shader = preload("res://assets/shaders/bread_film.gdshader")
		_mats = [bread, ink, ink_open, film]
	var root := Node3D.new()
	for k in 3:
		var mi := MeshInstance3D.new()
		mi.mesh = loaf if k == 0 else bag
		mi.material_override = _mats[[0, ink_n, 3][k]]
		if k == 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


static func _slice_x(s: int) -> float:
	return -HALF + s * HALF * 2.0 / SLICES + 0.004


## A slice's whole outline, closed, as (z, y), with the corners in EDGE rounded off.
static func _outline() -> PackedVector2Array:
	var side := []
	for p in EDGE:
		side.append(Vector2(p[0], p[1]))
	for i in range(EDGE.size() - 2, 0, -1):
		side.append(Vector2(-EDGE[i][0], EDGE[i][1]))
	var out := PackedVector2Array()
	var n := side.size()
	for i in n:
		out.append(side[i])
		if side[i].y > 0.1 or side[(i + 1) % n].y > 0.1:       # (the bottom stays flat)
			for t in [0.33, 0.67]:
				out.append(side[i].cubic_interpolate(side[(i + 1) % n], side[i - 1], side[(i + 2) % n], t))
	return out


## Slices standing at the places given (the first and the twelfth are heels).
static func _slices(places: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := _outline()
	var n := pts.size()
	var mid := Vector2(0, MID_Y)
	var x0 := 0.0
	var x1 := HALF * 2.0 / SLICES - 0.008
	for s in places.size():
		var at: Transform3D = places[s]
		var k := 0.93 if s == 0 or s == SLICES - 1 else 1.0 - 0.012 * absf(sin(s * 2.3))      # (the heels are smaller)
		var ring := []
		for p in pts:
			ring.append(Vector2(p.x * k + 0.004 * sin(s * 1.7), p.y * k))
		for i in n:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i + 1) % n]
			var out := Vector2((b - a).y, -(b - a).x).normalized()      # (z, y)
			var ca := CRUST.lerp(CRUST_TOP, smoothstep(0.2, 0.38, a.y))
			var cb := CRUST.lerp(CRUST_TOP, smoothstep(0.2, 0.38, b.y))
			_quad(st, at, [Vector3(x0, a.y, a.x), Vector3(x1, a.y, a.x), Vector3(x1, b.y, b.x), Vector3(x0, b.y, b.x)], [ca, ca, cb, cb], Vector3(0, out.y, out.x))
			for side in [-1, 1]:
				var x: float = x0 if side < 0 else x1
				var heel: bool = (s == 0 and side < 0) or (s == SLICES - 1 and side > 0)
				var ai := mid + (a - mid) * 0.93
				var bi := mid + (b - mid) * 0.93
				var inside := CRUST if heel else CRUMB
				var nrm := Vector3(side, 0, 0)
				_quad(st, at, [Vector3(x, a.y, a.x), Vector3(x, b.y, b.x), Vector3(x, bi.y, bi.x), Vector3(x, ai.y, ai.x)], [ca, cb, inside, inside], nrm)
				_quad(st, at, [Vector3(x, ai.y, ai.x), Vector3(x, bi.y, bi.x), Vector3(x, mid.y, mid.x)], [inside, inside, inside], nrm)
	return st.commit()


## A flat piece (3 or 4 corners in order), wound to face along `nrm`.
static func _quad(st: SurfaceTool, at: Transform3D, p: Array, c: Array, nrm: Vector3) -> void:
	var front: bool = (p[1] - p[0]).cross(p[2] - p[0]).dot(nrm) < 0.0      # (clockwise faces you)
	for t in ([[0, 1, 2], [0, 2, 3]] if p.size() == 4 else [[0, 1, 2]]):
		for i in (t if front else [t[0], t[2], t[1]]):
			st.set_color(c[i])
			st.set_normal(at.basis * nrm)
			st.add_vertex(at * (p[i] as Vector3))


## The bag tied shut. Each ring is x, how full it is (1 = round the loaf), how round (0 the
## loaf's shape .. 1 a circle), and how deep its pleats are.
static func _closed_rings() -> Array:
	var rings := [[-0.392, 0.03, 0.0, 0.0], [-0.394, 0.55, 0.0, 0.0], [-0.390, 0.94, 0.0, 0.003], [-0.374, 1.06, 0.0, 0.004]]
	for i in 9:
		rings.append([lerpf(-0.31, 0.33, i / 8.0), 1.06, 0.0, 0.0045])
	rings.append_array([[0.374, 1.07, 0.0, 0.007], [0.392, 0.90, 0.1, 0.018], [0.415, 0.66, 0.35, 0.026], [0.440, 0.38, 0.7, 0.022],
		[0.464, 0.19, 1.0, 0.010], [NECK, 0.145, 1.0, 0.005], [0.508, 0.19, 1.0, 0.012], [0.540, 0.34, 1.0, 0.030], [0.580, 0.47, 1.0, 0.046], [0.612, 0.52, 1.0, 0.052]])
	return rings


static func _open_rings() -> Array:
	return [[-0.392, 0.03, 0.0, 0.0], [-0.394, 0.55, 0.0, 0.0], [-0.390, 0.94, 0.0, 0.003], [-0.374, 1.06, 0.0, 0.004],
		[-0.30, 1.06, 0.0, 0.005], [-0.22, 1.06, 0.0, 0.006], [-0.15, 1.08, 0.0, 0.008], [-0.11, 1.12, 0.0, 0.012],
		[-0.085, 1.09, 0.0, 0.010], [-0.060, 1.16, 0.0, 0.016], [-0.038, 1.12, 0.0, 0.014], [-0.012, 1.18, 0.05, 0.024], [0.012, 1.22, 0.1, 0.034]]


## The bag: rings along the loaf, a little loose on it, drawn in to the tie and flaring
## out past it in pleats.
static func _film(rings: Array) -> ArrayMesh:
	var line := _outline()
	line.append(line[0])
	var total := 0.0
	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])
	var shape := []                 # ROUND + 1 points evenly spaced round a slice
	for j in ROUND + 1:
		var want := total * j / ROUND
		var i := 0
		while i < line.size() - 2 and want > line[i].distance_to(line[i + 1]):
			want -= line[i].distance_to(line[i + 1])
			i += 1
		shape.append(line[i].move_toward(line[i + 1], want))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings.size():
		var x: float = rings[r][0]
		for j in ROUND + 1:
			var p: Vector2 = shape[j]
			var ang := (p - Vector2(0, MID_Y)).angle()
			var from := (p - Vector2(0, MID_Y)).lerp(Vector2.from_angle(ang) * 0.2, rings[r][2])
			var q := from * float(rings[r][1])
			var a := TAU * j / ROUND
			q += q.normalized() * float(rings[r][3]) * (sin(a * 9.0 + 0.6) + 0.5 * sin(a * 5.0 + x * 9.0))
			q.y = maxf(q.y + MID_Y, -0.004)
			st.set_uv(Vector2(x if r > 2 else [-0.60, -0.50, -0.41][r], 1.625 * j / ROUND))
			st.add_vertex(Vector3(x + (0.012 * sin(a * 7.0) if r == rings.size() - 1 else 0.0), q.y, q.x))
	var w := ROUND + 1
	for r in rings.size() - 1:
		for j in ROUND:
			var i := r * w + j
			for v in [i, i + 1, i + w, i + 1, i + w + 1, i + w]:
				st.add_index(v)
	st.generate_normals()
	return st.commit()
