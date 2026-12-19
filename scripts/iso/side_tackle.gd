extends RefCounted
## Built tackle for the side view: the push-button bobber and the worms.

const WORM_SHADER := preload("res://assets/shaders/worm.gdshader")
const RED := Color(0.86, 0.07, 0.05)
const WHITE := Color(0.84, 0.84, 0.85)
const BOBBER_R := 0.056    # (bigger than life, but no longer the size of the angler's head)


## A classic push-button bobber: white dome with the red button on top, red bottom half
## and the raised red seam between them. The origin is the seam, the button points +Y.
static func bobber() -> Node3D:
	var n := Node3D.new()
	var r := BOBBER_R
	var dome := PackedVector2Array()
	for i in 9:
		var a := i / 8.0 * PI * 0.5
		dome.append(Vector2(cos(a), sin(a) * 0.98) * r)
	_turned(n, dome, WHITE)
	var bottom := PackedVector2Array()
	for i in 9:
		var a := i / 8.0 * PI * 0.5
		bottom.append(Vector2(sin(a), -cos(a) * 0.92) * r)
	_turned(n, bottom, RED)
	_turned(n, PackedVector2Array([Vector2(0.98, -0.13) * r, Vector2(1.1, -0.09) * r, Vector2(1.1, 0.05) * r, Vector2(0.98, 0.08) * r]), RED)
	_turned(n, PackedVector2Array([Vector2(0.33, 0.85) * r, Vector2(0.33, 1.32) * r, Vector2(0.38, 1.35) * r,
			Vector2(0.38, 1.5) * r, Vector2(0.26, 1.5) * r, Vector2(0.24, 1.4) * r, Vector2(0.0, 1.4) * r]), RED)
	return n


## A worm. Hanging ones drape over the hook of a bobber rig; the others trail from the
## nose (at the origin) toward -X.
static func worm(hanging: bool, length: float, radius: float, a: Color, b: Color, curl := 0.0, saddle := 0.0) -> MeshInstance3D:
	const ALONG := 72
	const ROUND := 10
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ALONG + 1:
		for j in ROUND + 1:
			var ang := float(j) / ROUND * TAU
			st.set_uv(Vector2(float(j) / ROUND, float(i) / ALONG))
			st.set_normal(Vector3(0, cos(ang), sin(ang)))
			st.add_vertex(Vector3(-length * i / ALONG, cos(ang) * radius, sin(ang) * radius))
	_grid(st, ALONG, ROUND, true)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.custom_aabb = AABB(Vector3.ONE * -length * 1.3, Vector3.ONE * length * 2.6)   # the shader moves it about
	var mat := ShaderMaterial.new()
	mat.shader = WORM_SHADER
	mat.set_shader_parameter("hanging", hanging)
	mat.set_shader_parameter("len", length)
	mat.set_shader_parameter("radius", radius)
	mat.set_shader_parameter("curl", curl)
	mat.set_shader_parameter("saddle", saddle)
	mat.set_shader_parameter("col", a)
	mat.set_shader_parameter("col_b", b)
	mi.material_override = mat
	return mi


## Spins a (radius, height) outline round the Y axis.
static func _turned(parent: Node3D, outline: PackedVector2Array, col: Color) -> void:
	const ROUND := 24
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in outline.size():
		var t := (outline[mini(i + 1, outline.size() - 1)] - outline[maxi(i - 1, 0)]).normalized()
		for j in ROUND + 1:
			var ang := float(j) / ROUND * TAU
			st.set_normal(Vector3(cos(ang) * t.y, -t.x, sin(ang) * t.y))
			st.add_vertex(Vector3(cos(ang) * outline[i].x, outline[i].y, sin(ang) * outline[i].x))
	_grid(st, outline.size() - 1, ROUND)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.35
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	parent.add_child(mi)


static func _grid(st: SurfaceTool, rows: int, cols: int, flip := false) -> void:
	for i in rows:
		for j in cols:
			var k := i * (cols + 1) + j
			var a := k + cols + 1
			for v in ([k, a, k + 1, k + 1, a, a + 1] if flip else [k, k + 1, a, k + 1, a + 1, a]):
				st.add_index(v)
