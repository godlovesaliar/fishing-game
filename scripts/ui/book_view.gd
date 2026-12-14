class_name BookView
extends TextureRect
## A journal in 3D (assets/models/book/fish_log.glb, built by tools/blender/build_book.py)
## that opens when shown: the front cover swings over to the left and the pages show
## whatever is drawn in `pages` (a 452 x 240 spread, laid out like Paper.journal: left
## page at (8, 6), right at (228, 6), each 216 x 228).

const MODEL := "res://assets/models/book/fish_log.glb"
## In step with build_book.py.
const PAGE := Vector2(0.150, 0.158)
const TOP := 0.0145
const HINGE := 0.0149
const SPREAD := Vector2(452, 240)
const LEFT_PAGE := Rect2(8, 6, 216, 228)
const RIGHT_PAGE := Rect2(228, 6, 216, 228)

var open_t := 0.0            # 0 shut, 1 open
var target := 1.0
var _vp: SubViewport
var _cam: Camera3D
var _front: Node3D


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


## Sets up the 3D scene at `px` canvas size, with `pages` (a texture of the spread).
func setup(px: Vector2, pages: Texture2D) -> void:
	custom_minimum_size = px
	size = px
	_vp = SubViewport.new()
	_vp.size = Vector2i(px * 3.0)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.9, 0.87, 0.8)
	env.environment.ambient_light_energy = 0.55
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, -24, 0)
	sun.light_energy = 0.8
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 2.0
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_cam.near = 0.02
	_cam.far = 5.0
	_vp.add_child(_cam)
	var scn := (load(MODEL) as PackedScene).instantiate()
	var parts := {}
	for n in scn.find_children("*", "MeshInstance3D", true, false):
		parts[String(n.name)] = n
	for n in parts.values():
		n.get_parent().remove_child(n)
	scn.free()
	if parts.has("Book_Back"):
		parts["Book_Back"].transform = Transform3D.IDENTITY
		_vp.add_child(parts["Book_Back"])
	_front = Node3D.new()
	_front.position = Vector3(0, HINGE, 0)
	_vp.add_child(_front)
	if parts.has("Book_Front"):
		parts["Book_Front"].transform = Transform3D.IDENTITY
		_front.add_child(parts["Book_Front"])
	# the written pages, laid on the two blocks
	_vp.add_child(_page(pages, RIGHT_PAGE, Vector3(0.004 + PAGE.x * 0.5, TOP + 0.0002, 0)))
	_front.add_child(_page(pages, LEFT_PAGE, Vector3(-0.004 - PAGE.x * 0.5, TOP + 0.0002 - HINGE, 0)))
	_apply()


func _page(tex: Texture2D, r: Rect2, at: Vector3) -> MeshInstance3D:
	var pm := PlaneMesh.new()
	pm.size = PAGE
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # (the page shows its own toned colours, not lit up white)
	mat.uv1_scale = Vector3(r.size.x / SPREAD.x, r.size.y / SPREAD.y, 1)
	mat.uv1_offset = Vector3(r.position.x / SPREAD.x, r.position.y / SPREAD.y, 0)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = mat
	mi.position = at
	return mi


func _process(dt: float) -> void:
	if not is_equal_approx(open_t, target):
		open_t = move_toward(open_t, target, dt * 1.7)
		_apply()


func _apply() -> void:
	if _front == null:
		return
	var t := open_t * open_t * (3.0 - 2.0 * open_t)
	_front.rotation.z = -PI * (1.0 - t)
	# seen at a slant while it opens, then straight down on the open spread, so it sits
	# square on the screen
	var from := Vector3(0, 0.36, 0.14).lerp(Vector3(0, 0.40, 0.0), t)
	var up := Vector3.UP.lerp(Vector3(0, 0, -1), t).normalized()
	_cam.look_at_from_position(from, Vector3(0, TOP, 0.0), up)
