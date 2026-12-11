class_name AnglerModel
extends RefCounted
## The angler's body and clothes: the meshes in assets/models/angler/angler.glb
## (built by tools/blender/build_angler.py), hung on a Mixamo skeleton.
##
## Every mesh is named <Slot>_<Variant> (Top_Flannel, Hat_Cap, Bottom_Waders ...).
## One variant per slot shows at a time, so outfits are swapped with wear():
##     model.wear("Hat", "")          # no hat
##     model.wear("Top", "Flannel")
## The meshes are re-bound to the skeleton they are given (the Y Bot's, which all
## the Mixamo animations drive), so no animation needs retargeting.

const MODEL := "res://assets/models/angler/angler.glb"
const ROD := "res://assets/models/angler/rod.glb"
## slot -> variant; "*" shows every mesh in the slot (the body has several pieces).
const DEFAULT_OUTFIT := {"Body": "*", "Hair": "Short", "Hat": "Cap", "Top": "Flannel", "Bottom": "Waders", "Feet": "Boots"}

var skeleton: Skeleton3D
var parts := {}      # "Top_Flannel" -> MeshInstance3D
var outfit := {}     # slot -> variant now worn


static func available() -> bool:
	return ResourceLoader.exists(MODEL)


func _init(skel: Skeleton3D, wearing: Dictionary = DEFAULT_OUTFIT) -> void:
	skeleton = skel
	var src: Node = (load(MODEL) as PackedScene).instantiate()
	var skins := {}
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
		parts[String(from.name)] = mi
	src.free()
	for key in parts:
		outfit[slot_of(key)] = ""
	for slot in wearing:
		wear(slot, wearing[slot])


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
