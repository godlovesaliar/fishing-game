class_name CookedFish
extends RefCounted
## Fish off the grill, for the pack, the cooking scene and in your hand: the same model as
## the fresh fish with a cooked skin (cooked_fish.gdshader), a grilled fillet, and the fish
## sandwich made with it.

const SKIN := preload("res://assets/shaders/cooked_fish.gdshader")
const FLESH := preload("res://assets/shaders/grilled_fillet.gdshader")
## Shown for a cooked fish whose kind wasn't kept (old saves).
const ANY_FISH := &"yellow_perch"

static var _fillet: ArrayMesh
static var _slice: ArrayMesh


## The kind of fish a cooked one was.
static func species(entry: Dictionary) -> FishSpecies:
	var sp: FishSpecies = DB.species.get(StringName(entry.get("species", "")))
	return sp if sp else DB.species.get(ANY_FISH)


## How long a cooked fish is, in inches (worked out from its weight in older saves).
static func length(entry: Dictionary) -> float:
	if entry.has("length"):
		return float(entry.length)
	var sp := species(entry)
	return sp.length_for_weight(float(entry.get("weight", 0.6))) if sp else 10.0


## Gives a fish model its cooked skin, `k` of the way from raw to done. Call it again on the
## same model to cook it further.
static func cook(fish: Node, k := 1.0) -> void:
	for node in fish.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s) as ShaderMaterial
			if m == null or m.shader != SKIN:
				var raw := mi.get_active_material(s) as BaseMaterial3D
				if raw == null:
					continue
				m = ShaderMaterial.new()
				m.shader = SKIN
				m.set_shader_parameter("tex", raw.albedo_texture)
				m.set_shader_parameter("nrm", raw.normal_texture)
				m.set_shader_parameter("fins", 0.0 if raw.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED else 1.0)
				m.set_shader_parameter("seed", float(hash(String(mi.name)) % 97) / 97.0)
				mi.set_surface_override_material(s, m)
			m.set_shader_parameter("cook", k)


## A whole cooked fish, upright like the fresh models.
static func whole(sp: FishSpecies) -> Node3D:
	var m := ItemView.model_for(sp if sp else DB.species[ANY_FISH])
	cook(m)
	return m


## A grilled fillet, 1 long along X with its flat side down.
static func fillet() -> MeshInstance3D:
	if _fillet == null:
		_fillet = _fillet_mesh()
	var mi := MeshInstance3D.new()
	mi.mesh = _fillet
	var m := ShaderMaterial.new()
	m.shader = FLESH
	mi.material_override = m
	return mi


## A slice of the bread loaf laid flat, centred, its bottom at y 0 (about 0.4 across).
static func slice() -> MeshInstance3D:
	if _slice == null:
		var flat := Basis(Vector3.BACK, -PI * 0.5)
		# (the third place, as the first is a heel; the other two have no size)
		var none := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
		_slice = BreadLoaf._slices([none, none, Transform3D(flat, Vector3(-0.2, 0.054, 0))])
	var mi := MeshInstance3D.new()
	mi.mesh = _slice
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.albedo_color = Color(1.12, 1.16, 1.3)      # (soft white bread)
	m.roughness = 0.9
	mi.material_override = m
	return mi


## A grilled fillet between two slices of white bread, sticking out both ends.
static func sandwich() -> Node3D:
	var root := Node3D.new()
	root.add_child(slice())
	var f := fillet()
	f.scale = Vector3(0.60, 0.62, 0.72)
	f.position = Vector3(0.0, 0.048, 0.035)
	f.rotation.y = 0.12
	root.add_child(f)
	var top := slice()
	top.position = Vector3(-0.005, 0.118, -0.035)
	top.rotation = Vector3(0.07, -0.07, 0.0)
	root.add_child(top)
	return root


## Domed on top, flat below, broad at the shoulder and drawn in to the tail. UV.y is how far
## out from the middle a point is.
static func _fillet_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 40
	var nz := 20
	for under in [false, true]:
		for i in nx + 1:
			var u := i / float(nx)      # 0 the tail .. 1 the shoulder
			var half := 0.235 * pow(sin(PI * clampf(0.06 + u * 0.80, 0.0, 1.0)), 0.75) * (0.62 + 0.38 * u)
			half *= sqrt(clampf((1.0 - u) / 0.10, 0.0, 1.0)) * sqrt(clampf(u / 0.05, 0.0, 1.0)) * (1.0 + 0.03 * sin(u * 23.0))
			var thick := (0.055 + 0.075 * smoothstep(0.0, 0.6, u)) * clampf(half / 0.1, 0.0, 1.0)
			for j in nz + 1:
				var v := j / float(nz) * 2.0 - 1.0
				var y := thick * pow(maxf(1.0 - pow(absf(v), 2.6), 0.0), 0.55)
				y *= 1.0 - 0.10 * exp(-v * v * 60.0)
				st.set_smooth_group(1 if under else 0)
				st.set_uv(Vector2(u, absf(v)))
				st.add_vertex(Vector3(u - 0.5, 0.0 if under else y, v * half))
	var w := nz + 1
	for side in 2:
		var o := side * (nx + 1) * w
		for i in nx:
			for j in nz:
				var a := o + i * w + j
				for k in ([a, a + w, a + 1, a + 1, a + w, a + w + 1] if side == 0 else [a, a + 1, a + w, a + 1, a + w + 1, a + w]):
					st.add_index(k)
	st.generate_normals()
	return st.commit()
