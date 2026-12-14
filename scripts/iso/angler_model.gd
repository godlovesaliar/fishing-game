class_name AnglerModel
extends RefCounted
## The angler's body and clothes: the meshes in assets/models/angler/angler.glb
## (built by tools/blender/build_angler.py), hung on a Mixamo skeleton.
##
## Every mesh is named <Slot>_<Variant> (Top_Flannel, Hat_CapBack, Bottom_Waders ...).
## One variant per slot shows at a time. apply() dresses the whole angler from a look
## (see AnglerLook); wear() swaps a single slot:
##     model.apply(AnglerLook.current())
##     model.wear("Hat", "")          # no hat
## Body types are blend shapes on every mesh (m_thin, f_normal, ...; m_normal is the
## mesh itself), so the clothes always fit. Colours tint the textures where their alpha
## says so (shaders angler_cloth / angler_cut; the face uses angler_skin, stubble angler_soft).
## The meshes are re-bound to the skeleton they are given (the Y Bot's, which all
## the Mixamo animations drive), so no animation needs retargeting.

const MODEL := "res://assets/models/angler/angler.glb"
const ROD := "res://assets/models/angler/rod.glb"
const CLOTH_SHADER := "res://assets/shaders/angler_cloth.gdshader"
const CUT_SHADER := "res://assets/shaders/angler_cut.gdshader"
const SKIN_SHADER := "res://assets/shaders/angler_skin.gdshader"
const SOFT_SHADER := "res://assets/shaders/angler_soft.gdshader"
## look key -> mesh slot
const SLOTS := {"hair": "Hair", "beard": "Beard", "hat": "Hat", "top": "Top", "vest": "Vest", "jacket": "Jacket", "bottom": "Bottom"}

var skeleton: Skeleton3D
var parts := {}      # "Top_Flannel" -> MeshInstance3D
var outfit := {}     # slot -> variant now worn
var look := {}       # the look last applied
var _mats := {}      # part -> ShaderMaterial


static func available() -> bool:
	return ResourceLoader.exists(MODEL)


func _init(skel: Skeleton3D, wearing: Dictionary = {}) -> void:
	skeleton = skel
	var src: Node = (load(MODEL) as PackedScene).instantiate()
	var skins := {}
	var cloth: Shader = load(CLOTH_SHADER)
	var cut: Shader = load(CUT_SHADER)
	var skin_sh: Shader = load(SKIN_SHADER)
	var soft: Shader = load(SOFT_SHADER)
	for n in src.find_children("*", "MeshInstance3D", true, false):
		var from := n as MeshInstance3D
		var mi := MeshInstance3D.new()
		mi.name = from.name
		mi.mesh = from.mesh
		if from.skin:
			if not skins.has(from.skin):
				skins[from.skin] = _rebind(from.skin)
			mi.skin = skins[from.skin]
		skeleton.add_child(mi)
		mi.skeleton = mi.get_path_to(skeleton)
		var key := String(from.name)
		parts[key] = mi
		# the texture as painted, through a shader that can tint it
		var src_mat := from.mesh.surface_get_material(0) as BaseMaterial3D
		if src_mat and cloth:
			var sm := ShaderMaterial.new()
			var mname := src_mat.resource_name
			sm.shader = cloth
			if mname.ends_with("_cut"):
				sm.shader = cut
			elif mname.ends_with("_soft"):
				sm.shader = soft
			elif mname.ends_with("_lin"):
				sm.shader = skin_sh
			sm.set_shader_parameter("tex", src_mat.albedo_texture)
			mi.material_override = sm
			_mats[key] = sm
	src.free()
	for key in parts:
		outfit[slot_of(key)] = ""
	apply(AnglerLook.current() if wearing.is_empty() else wearing)


## The model's vertices sit in the same space as the skeleton's rest pose (meters,
## T-pose), so each bone's bind is simply the inverse of its rest.
func _rebind(skin: Skin) -> Skin:
	var out := Skin.new()
	for i in skin.get_bind_count():
		var bone := String(skin.get_bind_name(i))
		var idx := skeleton.find_bone(bone)
		var pose := skin.get_bind_pose(i)
		if idx >= 0:
			pose = skeleton.get_bone_global_rest(idx).affine_inverse()
		out.add_named_bind(bone, pose)
	return out


static func slot_of(part: String) -> String:
	return part.get_slice("_", 0)


## Dresses the angler: body shape, skin, hair and every piece of clothing.
func apply(new_look: Dictionary) -> void:
	look = AnglerLook.complete(new_look)
	wear("Head", ("Female" if look.body == "f" else "Male") + look.face)
	for k in SLOTS:
		wear(SLOTS[k], look[k])
	wear("Feet", "Boots")
	# bare skin shows only where nothing covers it
	var no_jacket: bool = look.jacket == ""
	_show("Body_Hands", true)
	_show("Body_Torso", look.top == "Tank" and no_jacket)
	_show("Body_Arms", look.top in ["Tank", "Tee"] and no_jacket)
	_show("Body_Legs", look.bottom == "Shorts")
	# body type
	var shape: String = "%s_%s" % [look.body, look.build]
	for key in parts:
		var mi: MeshInstance3D = parts[key]
		var mesh := mi.mesh as ArrayMesh
		if mesh == null:
			continue
		for i in mesh.get_blend_shape_count():
			mi.set_blend_shape_value(i, 1.0 if String(mesh.get_blend_shape_name(i)) == shape else 0.0)
	# colours
	var skin := AnglerLook.skin_color(look)
	var hair := AnglerLook.color_of("hair_color", look)
	for key in _mats:
		var slot := slot_of(key)
		var c := Color.WHITE
		match slot:
			"Head", "Body":
				c = skin
			"Hair", "Beard":
				c = hair
			"Hat", "Top", "Vest", "Jacket", "Bottom":
				var k: String = SLOTS.find_key(slot)
				c = AnglerLook.color_of(k + "_color", look)
		(_mats[key] as ShaderMaterial).set_shader_parameter("tint", c)


func _show(part: String, on: bool) -> void:
	if parts.has(part):
		(parts[part] as MeshInstance3D).visible = on


## Shows `variant` in `slot` and hides the slot's other meshes. "" takes it off.
func wear(slot: String, variant: String) -> void:
	outfit[slot] = variant
	for key in parts:
		if slot_of(key) == slot:
			(parts[key] as MeshInstance3D).visible = variant == "*" or key == slot + "_" + variant


func slots() -> Array:
	return outfit.keys()


func variants(slot: String) -> Array:
	var out := []
	for key in parts:
		if slot_of(key) == slot:
			out.append(String(key).trim_prefix(slot + "_"))
	return out


## The spinning rod: grip at the origin, running up +Y to the tip at 2.0, reel on -Z.
static func make_rod() -> Node3D:
	if not ResourceLoader.exists(ROD):
		return null
	return (load(ROD) as PackedScene).instantiate() as Node3D
