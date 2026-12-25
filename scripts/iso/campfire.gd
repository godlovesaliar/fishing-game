extends Node3D
## A burning campfire: flames, sparks, smoke and a bed of coals, all moved by their
## shaders (assets/shaders/fire_*.gdshader). Used by the world (HomeProps) and, up close,
## by the cooking scene (CookView). Built in real metres round its own origin on the
## ground; scale the node to fit. The light is the caller's (lights don't scale), with
## `flicker()` for how bright it is this moment.
##
## Load with preload(), then: add to the tree, place it, `build()`.

const FLAME := preload("res://assets/shaders/fire_flame.gdshader")
const SMOKE := preload("res://assets/shaders/fire_smoke.gdshader")
const SPARKS := preload("res://assets/shaders/fire_sparks.gdshader")
const COALS := preload("res://assets/shaders/fire_coals.gdshader")
const BARK := Color(0.3, 0.22, 0.15)
## Where each sheet of flame stands (x, z) and its size: see-through, so they pile up
## into a fire, brightest where they overlap.
const SHEETS := [Vector3(0.0, -0.05, 0.9), Vector3(-0.075, 0.0, 0.72), Vector3(0.08, -0.01, 0.76), Vector3(0.0, 0.01, 1.0),
	Vector3(-0.04, 0.05, 0.62), Vector3(0.05, 0.06, 0.56), Vector3(0.0, 0.085, 0.46)]
## Hours of wood left below which it burns lower.
const LOW_HOURS := 1.5

var _flame_mat: ShaderMaterial
var _smoke_mat: ShaderMaterial
var _bed_mat: ShaderMaterial
var _char_mat: ShaderMaterial


## `tall` scales the flames, `smoke` how thick it is. `wood` stands a tepee of split
## logs in it (the cooking scene lays its own, see `burn`).
func build(tall := 1.0, smoke := 0.34, wood := true) -> void:
	_flame_mat = _shader(FLAME)
	_flame_mat.set_shader_parameter("sheet", Vector2(0.44, 0.3 + 0.4 * tall))
	_flame_mat.render_priority = 1
	_smoke_mat = _shader(SMOKE)
	_smoke_mat.set_shader_parameter("amount", smoke)
	_smoke_mat.render_priority = 2
	_bed_mat = _coals(0.24)
	_bed_mat.set_shader_parameter("bed", true)
	_char_mat = _coals(0.3)
	var disc := PlaneMesh.new()
	disc.size = Vector2(0.56, 0.56)
	_show(disc, _bed_mat).position.y = 0.02
	if wood:
		_tepee()
	var feet: Array[Vector3] = []
	var tags: Array[Vector2] = []
	for i in SHEETS.size():
		feet.append(Vector3(SHEETS[i].x, 0.02, SHEETS[i].y))
		tags.append(Vector2(i * 1.37 + 0.4, SHEETS[i].z))
	LookMask.tag(_show(_quads(feet, tags), _flame_mat))
	_show(_puffs(12), _smoke_mat)
	_show(_puffs(6), _shader(SPARKS))
	_tick()


## Lays charring and embers over something burning in it (a log).
func burn(n: Node) -> void:
	var all: Array[Node] = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		all.append(n)
	for m in all:
		(m as MeshInstance3D).material_overlay = _char_mat


## How bright the fire is just now, around 1: quick and uneven, never a steady pulse.
static func flicker(t: float) -> float:
	return 1.0 + 0.07 * sin(t * 9.1) * sin(t * 5.3 + 1.0) + 0.06 * sin(t * 14.7 + 2.0 * sin(t * 2.9)) + 0.05 * sin(t * 2.1)


## 0.5 (burning low) to 1, by the wood left.
static func strength() -> float:
	return lerpf(0.5, 1.0, clampf(HomeBase.fire_hours_left() / LOW_HOURS, 0.0, 1.0))


func _process(_dt: float) -> void:
	if _flame_mat:
		_tick()


func _tick() -> void:
	var day := WorldClock.daylight()
	_flame_mat.set_shader_parameter("strength", strength())
	_flame_mat.set_shader_parameter("day", day)
	_smoke_mat.set_shader_parameter("tint", Color(0.09, 0.09, 0.11).lerp(Color(0.46, 0.47, 0.5), day))
	_bed_mat.set_shader_parameter("day", day)


func _tepee() -> void:
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		var c := CylinderMesh.new()
		c.top_radius = 0.022
		c.bottom_radius = 0.032
		c.height = 0.34 + 0.05 * sin(k * 2.7)
		c.radial_segments = 7
		c.rings = 1
		var m := StandardMaterial3D.new()
		m.albedo_color = BARK.lightened(0.06 * (k % 3))
		m.roughness = 1.0
		var foot := Vector3(cos(a), 0, sin(a)) * 0.22
		var tip := Vector3(-cos(a) * 0.05, 0.2, -sin(a) * 0.05)
		var up := (tip - foot).normalized()
		var side := up.cross(Vector3(-sin(a), 0, cos(a))).normalized()
		var mi := _show(c, m)
		mi.transform = Transform3D(Basis(side.cross(up), up, side).orthonormalized(), foot.lerp(tip, 0.45))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		burn(mi)


func _shader(s: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	return m


func _coals(reach: float) -> ShaderMaterial:
	var m := _shader(COALS)
	m.set_shader_parameter("center", global_position)
	m.set_shader_parameter("unit", global_basis.get_scale().y)
	m.set_shader_parameter("reach", reach)
	return m


func _show(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _puffs(n: int) -> ArrayMesh:
	var feet: Array[Vector3] = []
	var tags: Array[Vector2] = []
	for i in n:
		feet.append(Vector3.ZERO)
		tags.append(Vector2(fmod(i * 0.618, 1.0), float(i) / n))
	return _quads(feet, tags)


## Quads the shaders spread out from one point each (UV says which corner is which).
func _quads(feet: Array[Vector3], tags: Array[Vector2]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in feet.size():
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_uv(c)
			st.set_uv2(tags[i])
			st.add_vertex(feet[i])
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-1, 0, -1), Vector3(2, 2.6, 2))
	return mesh
