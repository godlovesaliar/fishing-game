class_name ToteBag
extends RefCounted
## The old canvas tote you carry things in until you buy the Big Pack (Pack view and the
## camp scene). Stands open at the origin, front toward +Z, about as big as the pack's bag.

const CANVAS := Color(0.60, 0.53, 0.39)
const STRAP := Color(0.34, 0.41, 0.34)
const W := 0.17        # half its width, depth and its height
const D := 0.085
const H := 0.34
const AROUND := 40


static func make() -> Node3D:
	var root := Node3D.new()
	var cloth := _cloth(CANVAS)
	# up the outside (bulging low down), over the hem, and down the inside to the floor
	var outside := []
	for k in 9:
		outside.append(_ring(k / 8.0, 0.0))
	root.add_child(_skin(outside, cloth))
	var inside := []
	for k in 7:
		inside.append(_ring(1.0 - k / 6.0 * 0.95, 0.006))
	root.add_child(_skin(inside, _cloth(CANVAS.darkened(0.45))))
	root.add_child(_skin([_ring(0.05, 0.006), _ring(0.05, 0.4)], _cloth(CANVAS.darkened(0.6))))
	# the coloured hem and base
	root.add_child(_skin([_ring(0.92, -0.003), _ring(1.0, -0.003)], _cloth(STRAP)))
	root.add_child(_skin([_ring(0.0, -0.002), _ring(0.16, -0.003)], _cloth(STRAP)))
	# two handles: the front one flopped forward, the back one still up
	for s in [-1.0, 1.0]:
		var pts: Array[Vector3] = []
		for k in 15:
			var f := k / 14.0
			var x: float = lerpf(-0.075, 0.075, f)
			var up := sin(PI * f)
			var z: float = s * (D * 0.93 + 0.006)
			pts.append(Vector3(x * (1.0 + 0.25 * up), H - 0.035 + up * (0.13 if s < 0.0 else 0.05), z + up * (0.02 if s < 0.0 else 0.055)))
		root.add_child(_band(pts, 0.022, Vector3(0, 0, s)))
	return root


## A ring round the bag `h` (0..1) of the way up, drawn in by `inset`.
static func _ring(h: float, inset: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var fat := 1.0 + 0.10 * sin(PI * minf(h * 1.25, 1.0))
	for i in AROUND:
		var a := TAU * i / AROUND
		var c := cos(a)
		var s := sin(a)
		# a rounded box, with soft creases in the sides, the mouth slumping in the middle
		var x: float = signf(c) * pow(absf(c), 0.45) * maxf(W * fat - inset, 0.0)
		var z: float = signf(s) * pow(absf(s), 0.55) * maxf(D * fat * lerpf(1.0, 0.9, h) - inset, 0.0)
		z *= 1.0 + 0.05 * sin(x * 40.0 + h * 5.0) * h
		var y := H * h - 0.022 * h * h * (1.0 - absf(c)) + 0.004 * sin(a * 5.0) * h
		out.append(Vector3(x, y, z))
	return out


static func _skin(rings: Array, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for k in rings.size() - 1:
		for i in AROUND:
			var j := (i + 1) % AROUND
			var quad := [[rings[k][i], i, k], [rings[k + 1][i], i, k + 1], [rings[k + 1][j], i + 1, k + 1], [rings[k][j], i + 1, k]]
			for q in [0, 1, 2, 0, 2, 3]:
				st.set_uv(Vector2(float(quad[q][1]) / AROUND * 3.0, (quad[q][0] as Vector3).y * 3.0))
				st.add_vertex(quad[q][0])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


static func _band(pts: Array[Vector3], width: float, face: Vector3) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size() - 1:
		var q := []
		for k in [i, i + 1]:
			var d := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var side := d.cross(face).normalized() * width * 0.5
			q.append(pts[k] - side)
			q.append(pts[k] + side)
		for v in [0, 1, 3, 0, 3, 2]:
			st.set_normal(face)
			st.add_vertex(q[v])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _cloth(STRAP)
	return mi


static func _cloth(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
