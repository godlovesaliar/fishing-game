class_name AnglerModel
extends RefCounted
## The angler's body and clothes: the meshes in assets/models/angler/angler_<body>.glb
## (built by tools/blender/build_angler.py), hung on a Mixamo skeleton.
##
## There is one file per body type (m_normal, f_heavy, ...), each holding the body and
## every piece of clothing fitted to it. Every mesh is named <Slot>_<Variant>
## (Top_Flannel, Hat_CapBack, Bottom_Waders ...). One variant per slot shows at a time.
## apply() dresses the whole angler from a look (see AnglerLook); wear() swaps one slot:
##     model.apply(AnglerLook.current())
##     model.wear("Hat", "")          # no hat
## The files carry no pictures: a material named angler_<texture>[_suffix] gets
## tex/<texture>.png, through a shader that tints it where its alpha says so (0.6 takes
## the colour picked in the editor, 1 keeps the paint's own, 0 is cut away). The suffix
## picks the shader: none angler_cloth, _lin angler_skin, _cut angler_cut (hair, beards),
## _soft angler_soft (stubble, eyebrows).
## The meshes are re-bound to the skeleton they are given (the Y Bot's, which all
## the Mixamo animations drive), so no animation needs retargeting.

const DIR := "res://assets/models/angler/"
const ROD := "res://assets/models/angler/rod.glb"
const CLOTH_SHADER := "res://assets/shaders/angler_cloth.gdshader"
const CUT_SHADER := "res://assets/shaders/angler_cut.gdshader"
const SKIN_SHADER := "res://assets/shaders/angler_skin.gdshader"
const EYE_SHADER := "res://assets/shaders/angler_eye.gdshader"
const SOFT_SHADER := "res://assets/shaders/angler_soft.gdshader"
## look key -> mesh slot
const SLOTS := {"hair": "Hair", "beard": "Beard", "hat": "Hat", "top": "Top", "vest": "Vest", "jacket": "Jacket", "bottom": "Bottom"}

var skeleton: Skeleton3D
var parts := {}      # "Top_Flannel" -> MeshInstance3D
var outfit := {}     # slot -> variant now worn
var look := {}       # the look last applied
var shape := ""      # the body type now loaded, e.g. "m_normal"
var face := ""       # whose head is on it ("" the body's own)
var _mats := {}      # part -> ShaderMaterial
var _ybot: Array[Transform3D] = []   # the Y Bot's own rest, before any body was fitted
var _life := {}      # bone -> its joint in the frame the meshes were built in (life-like proportions)
## Middle of the two shoulder joints as built, and on the storybook body (AnglerPose
## carries its hand positions over from one to the other).
var shoulders_life := Vector3.ZERO
var shoulders := Vector3.ZERO


static func path_of(body_shape: String) -> String:
	return DIR + "angler_%s.glb" % body_shape


static func available() -> bool:
	return ResourceLoader.exists(path_of("m_normal"))


func _init(skel: Skeleton3D, wearing: Dictionary = {}) -> void:
	skeleton = skel
	apply(AnglerLook.current() if wearing.is_empty() else wearing)


## Swaps in the meshes of one body type (the old ones are freed).
## `with_face`: a head of its own to go on it (AnglerLook.FACES), with its own hair and hat.
func _load_shape(body_shape: String, with_face := "") -> void:
	if not ResourceLoader.exists(path_of(body_shape)):
		body_shape = "m_normal"
	if with_face != "" and not ResourceLoader.exists(DIR + "face_%s.glb" % with_face):
		with_face = ""
	if body_shape == shape and with_face == face:
		return
	shape = body_shape
	face = with_face
	var layers := 1          # (the angler puts its meshes on its own render layer; keep them there)
	for key in parts:
		layers = (parts[key] as MeshInstance3D).layers
		(parts[key] as Node).queue_free()
	parts.clear()
	_mats.clear()
	outfit.clear()
	_fit_skeleton()
	var made := {}     # material name -> the material, shared by the meshes that use it
	_hang(path_of(shape), layers, made)
	if face != "":
		_hang(DIR + "face_%s.glb" % face, layers, made)
	for key in parts:
		outfit[slot_of(key)] = ""


## Hangs a file's meshes on the skeleton, in place of any of the same name already there.
func _hang(path: String, layers: int, made: Dictionary) -> void:
	var src: Node = (load(path) as PackedScene).instantiate()
	var skins := {}
	var shaders := {"": load(CLOTH_SHADER), "_cut": load(CUT_SHADER), "_lin": load(SKIN_SHADER), "_soft": load(SOFT_SHADER)}
	for n in src.find_children("*", "MeshInstance3D", true, false):
		var from := n as MeshInstance3D
		var key := String(from.name)
		if parts.has(key):
			(parts[key] as Node).queue_free()
			_mats.erase(key)
		var mi := MeshInstance3D.new()
		mi.name = from.name
		mi.mesh = from.mesh
		mi.visible = false
		mi.layers = layers
		if from.skin:
			if not skins.has(from.skin):
				skins[from.skin] = _rebind(from.skin)
			mi.skin = skins[from.skin]
		skeleton.add_child(mi)
		mi.skeleton = mi.get_path_to(skeleton)
		parts[key] = mi
		var src_mat := from.mesh.surface_get_material(0) as BaseMaterial3D
		if src_mat == null:
			continue
		var mname := src_mat.resource_name
		if not made.has(mname):
			made[mname] = _material(mname, src_mat.roughness, shaders)
		mi.material_override = made[mname]
		if made[mname] is ShaderMaterial:
			_mats[key] = made[mname]
	src.free()


## Moves the skeleton's joints to this body's (joints.json, written by the model's
## build script): the Mixamo skeleton slouches and has its own proportions, and a
## body bent to fit it came out hollow-chested with a long forward neck. Each bone
## keeps the way it points at rest and the animations only turn bones (the hips alone
## are moved), so every clip plays as before, on a skeleton that fits the body. Then
## the bones take the storybook proportions (AnglerStyle), each joint moving with its
## parent's stretch.
static var _joints := {}

func _fit_skeleton() -> void:
	if _joints.is_empty() and FileAccess.file_exists(DIR + "joints.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string(DIR + "joints.json"))
		if d is Dictionary:
			_joints = d
	if _ybot.is_empty():
		for i in skeleton.get_bone_count():
			_ybot.append(skeleton.get_bone_rest(i))
	var at: Dictionary = _joints.get(shape, {})
	var world: Array[Transform3D] = []        # each bone's fitted rest in skeleton space
	_life.clear()
	for i in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(i)
		var parent := skeleton.get_bone_parent(i)
		var up: Transform3D = world[parent] if parent >= 0 else Transform3D.IDENTITY
		var rest := _ybot[i]
		if at.has(bone) and parent >= 0:          # (the hips stay: the clips place them)
			var p: Array = at[bone]
			rest.origin = up.affine_inverse() * Vector3(p[0], p[1], p[2])
		world.append(up * rest)
		_life[bone] = world[i]
		if parent >= 0:
			rest.origin *= AnglerStyle.of(skeleton.get_bone_name(parent), shape.begins_with("f"))
			skeleton.set_bone_pose_position(i, rest.origin)
		else:
			rest.origin.y = AnglerStyle.hips_y(rest.origin.y)
		skeleton.set_bone_rest(i, rest)
	var l := skeleton.find_bone("mixamorig_LeftArm")
	var r := skeleton.find_bone("mixamorig_RightArm")
	if l >= 0 and r >= 0:
		shoulders_life = (world[l].origin + world[r].origin) * 0.5
		shoulders = (skeleton.get_bone_global_rest(l).origin + skeleton.get_bone_global_rest(r).origin) * 0.5


## Where a bone's joint is in the frame the meshes were built in (metres, T-pose).
func life_rest(bone: String) -> Transform3D:
	return _life.get(bone, Transform3D.IDENTITY)


## Takes a point of that frame to `bone`'s own, stretched as the body is there: how
## anything measured off the meshes (straps, packs, the slung rod) hangs on a bone.
func bind_of(bone: String) -> Transform3D:
	return Transform3D(Basis.from_scale(AnglerStyle.of(bone, shape.begins_with("f"))), Vector3.ZERO) * life_rest(bone).affine_inverse()


static var _sit_depths := {}     # body + trousers -> sit_depth()

## How far what this angler sits on is under the hip joints (metres): measured off the
## back of the thighs of the trousers being worn, so a seat fits any body and any clothes.
func sit_depth() -> float:
	var part := "Bottom_" + String(outfit.get("Bottom", ""))
	var id := shape + part
	if _sit_depths.has(id):
		return _sit_depths[id]
	var deep := 0.0
	if parts.has(part):
		var bone := "mixamorig_LeftUpLeg"
		var to_bone := bind_of(bone)
		var back := (life_rest(bone).basis.inverse() * Vector3.FORWARD).normalized()
		var mesh := (parts[part] as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var q := to_bone * v
				if v.x > 0.0 and q.y > SIT_ALONG.x and q.y < SIT_ALONG.y:
					deep = maxf(deep, q.dot(back))
	_sit_depths[id] = deep if deep > 0.0 else 0.09
	return _sit_depths[id]


## The stretch of the thigh, from the hip joint down, that rests on a seat.
const SIT_ALONG := Vector2(0.065, 0.14)


## The game's material for one of the model's: its texture, found by name, in the
## shader its suffix asks for. (The eyes have one of their own.)
func _material(mname: String, rough: float, shaders: Dictionary) -> Material:
	var tname := mname.trim_prefix("angler_")
	var suffix := ""
	for s in ["_cut", "_lin", "_soft"]:
		if tname.ends_with(s):
			suffix = s
			tname = tname.trim_suffix(s)
	var tex: Texture2D = load(DIR + "tex/%s.png" % tname) if ResourceLoader.exists(DIR + "tex/%s.png" % tname) else null
	var sm := ShaderMaterial.new()
	sm.shader = load(EYE_SHADER) if tname == "eyes" else shaders[suffix]
	sm.set_shader_parameter("tex", tex)
	sm.set_shader_parameter("roughness", rough)
	return sm


## The model's vertices sit in the frame of the fitted joints (meters, T-pose), so each
## bone's bind is the inverse of its joint there, with the storybook stretch on top.
func _rebind(skin: Skin) -> Skin:
	var out := Skin.new()
	for i in skin.get_bind_count():
		var bone := String(skin.get_bind_name(i))
		out.add_named_bind(bone, bind_of(bone) if _life.has(bone) else skin.get_bind_pose(i))
	return out


static func slot_of(part: String) -> String:
	return part.get_slice("_", 0)


## Dresses the angler: body shape, skin, hair and every piece of clothing.
## `worn` is gear put on over it (AnglerLook.dressed): {"bottom": "Waders", "jacket": "Rain"}.
func apply(new_look: Dictionary, worn: Dictionary = {}) -> void:
	look = AnglerLook.dressed(new_look, worn)
	_load_shape("%s_%s" % [look.body, look.build], look.get("face", ""))
	for k in SLOTS:
		wear(SLOTS[k], look[k])
	if look.hat != "" and look.hair != "":
		wear("Hair", look.hair + "_Hat")          # the same hair, pressed flat under the hat
	if look.jacket != "":
		wear("Vest", "")                          # (a vest goes under the rain jacket, out of sight)
	wear("Feet", "Boots")
	# bare skin shows only where nothing covers it
	var no_jacket: bool = look.jacket == ""
	for part in ["Body_Head", "Body_Eyes", "Body_Brows", "Body_Lashes", "Body_Hands"]:
		_show(part, true)
	_show("Body_Torso", look.top == "Tank" and no_jacket)
	_show("Body_Arms", look.top in ["Tank", "Tee"] and no_jacket)
	_show("Body_Forearms", look.top in ["Tank", "Tee", "Flannel"] and no_jacket)
	_show("Body_Legs", look.bottom == "Shorts")
	# a top under a bib or a closed jacket drops what they cover, so it can never poke through
	for key in _mats:
		if slot_of(key) == "Top" and _mats[key] is ShaderMaterial:
			_mats[key].set_shader_parameter("tuck_below", 1.04 if look.bottom in ["Waders", "Overalls"] else 0.0)
			_mats[key].set_shader_parameter("neck_only", 0.0 if no_jacket else 1.0)
		elif slot_of(key) == "Body" and _mats[key] is ShaderMaterial:
			_mats[key].set_shader_parameter("covered", 1.0 if look.top == "Tank" else 0.0)
			_mats[key].set_shader_parameter("cover", load(DIR + "tex/tank.png") if look.top == "Tank" else null)
	# colours
	var skin := AnglerLook.skin_color(look)
	var hair := AnglerLook.color_of("hair_color", look)
	for key in _mats:
		var slot := slot_of(key)
		var c := Color.WHITE
		var camo := false
		match slot:
			"Body":
				c = hair if key == "Body_Brows" else AnglerLook.eye_color(look) if key == "Body_Eyes" else skin
			"Hair", "Beard":
				c = hair
			"Hat", "Top", "Vest", "Jacket", "Bottom":
				var k: String = SLOTS.find_key(slot)
				c = AnglerLook.color_of(k + "_color", look)
				camo = look.get(k + "_color", "") == AnglerLook.CAMO
		(_mats[key] as ShaderMaterial).set_shader_parameter("tint", c)
		if slot in ["Hat", "Top", "Vest", "Jacket", "Bottom"]:
			(_mats[key] as ShaderMaterial).set_shader_parameter("camo", 1.0 if camo else 0.0)
	# the badge on a cap's front
	var badge := AnglerLook.badge(look)
	var cap := "Hat_" + String(look.hat)
	if _mats.has(cap):
		var sm := _mats[cap] as ShaderMaterial
		sm.set_shader_parameter("badge_tile", float(badge[0]) if not badge.is_empty() else -1.0)
		if not badge.is_empty():
			sm.set_shader_parameter("badges", load(DIR + "tex/badges.png"))
			sm.set_shader_parameter("badge_thread", badge[1])


func _show(part: String, on: bool) -> void:
	if parts.has(part):
		(parts[part] as MeshInstance3D).visible = on


## Shows `variant` in `slot` and hides the slot's other meshes. "" takes it off.
func wear(slot: String, variant: String) -> void:
	outfit[slot] = variant.trim_suffix("_Hat")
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
