class_name Angler
extends Node3D
## The angler: Mixamo's Y Bot dressed as a fisherman (flannel, waders, boots, a red
## cap and a spinning rod), with Mixamo animations: idle, walking, the fishing cast
## (wind-up held while you aim, the swing on release), holding the rod, reeling, and
## chores (digging worms, working the seine and traps).

const BASE := "res://assets/animations/"
const RIG := BASE + "_Basic Locomotion Pack/Y Bot.fbx"
## name -> [file, loop]
const ANIMS := {
	"idle": ["_Basic Locomotion Pack/idle.fbx", true],
	"walk": ["stroll.res", true],         # Mixamo's walk, calmed down (tools/bake_stroll.gd)
	"stride": ["stride.res", true],       # the same, stepping out
	"jog": ["sprint.res", true],          # the run on the sprint trigger (tools/bake_sprint.gd)
	"cast": ["Fishing Cast.fbx", false],
	"hold": ["Fishing Idle.fbx", true],
	"dig": ["Dig And Plant Seeds.fbx", false],
	"pull": ["Pull Plant.fbx", false],
	"pick": ["Pick Fruit.fbx", false],
	"land": ["Picking Up Object.fbx", false],
	"plant": ["Plant A Plant.fbx", false],
	"cabinet": ["Opening A Filing Cabinet.fbx", false],
	# two ways to sleep and get up (picked at random each night)
	"sleep_a": ["Laying Sleeping.fbx", true],
	"wake_a": ["Stand Up.fbx", false],
	"sleep_b": ["Sleeping Idle.fbx", true],
	"wake_b": ["Standing Up.fbx", false],
}
## Still poses authored in Blender (tools/blender/pose_*.py): name -> file under BASE.
## They are plain .json, so an exported build needs *.json in its export filter.
const POSES := {"drive": "poses/boat_drive.json",   # seated at the tiller
	"paddle": "poses/canoe_sit.json"}             # seated in the canoe (AnglerPose works the arms and paddle)
## Clips whose hips sit too high in the source (Mixamo's face-up sleep floats a meter
## up): how far to lower them, in rig meters.
const HIPS_DROP := {"sleep_a": 0.95}
## Game actions -> the clips that can play for them (one picked at random), and speed.
const ACTIONS := {
	"dig": [["dig", "pick", "pull"], 1.3],      # digging or picking worms off the grass
	"pull": [["pull"], 1.3],                     # hauling the seine, working a trap
	"cook": [["plant", "cabinet"], 1.6],         # tending the fire
	"land": [["land"], 1.1],                     # lifting a fish out of the water
}
## Chores AnglerPose works out itself (no clip): kind -> seconds.
const CHORES := {"chop": 3.0 * AnglerPose.CHOP_SWING, "pickup": 0.85, "place": 1.0, "net": AnglerPose.NET_LEN,
	"crank": 3.4, "fist": 1.6, "shoo": 1.5, "what": 1.6}   # (angry gestures at another angler)
## Render layer the angler lives on: the world cameras skip it and a second,
## unfiltered pass draws it over the painterly world (main.gd), so it stays crisp.
const LAYER := 1 << 9
## Draw the angler a second time, unfiltered, over the painterly world? Off: the built
## model reads well enough painted, and the crisp copy stood out in fog and at night.
const CRISP := false
## Depth-only stand-ins for trees and buildings, drawn in the angler's pass in a key
## colour that the overlay cuts out, so the crisp angler hides behind them.
const OCCLUDER := 1 << 10
const HEIGHT := 0.78           # world units tall (a tile is about 2.5 game meters)
const RIG_HEIGHT := 1.8
const WALK_SPEED := 1.74 * AnglerStyle.LEG   # rig units per second the walk cycle covers
const STRIDE_SPEED := 2.17 * AnglerStyle.LEG # the long walk
const JOG_SPEED := 8.0 * AnglerStyle.LEG     # and the run
## Past this pace (world units per second) a walk opens up into long steps. It never breaks
## into a run by itself: that's the sprint trigger's (Booker 2026-12-26).
const STEP_OUT := 0.95
# Fishing Cast timing (seconds): back cast reaches the top, the forward swing, the
# follow-through, then the animation reels in until the end.
const CAST_TOP := 1.45
const CAST_RELEASE := 2.0
const CAST_DONE := 2.6

const C_SHIRT := Color(0.8, 0.27, 0.21)    # red flannel
const C_PANTS := Color(0.42, 0.47, 0.32)    # olive waders
const C_BOOTS := Color(0.36, 0.27, 0.19)
const C_SKIN := Color(0.95, 0.76, 0.62)
const C_JOINTS := Color(0.3, 0.27, 0.24)
const C_CAP := Color(0.85, 0.36, 0.28)

## A foot came down, walking or jogging.
signal stepped

var rig: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer
var rod: FishingRod      # the equipped rod and reel (scripts/iso/fishing_rod.gd)
var pose: AnglerPose     # arms, hands and rod on top of the clips (scripts/iso/angler_pose.gd)
var model: AnglerModel   # body and clothes; model.wear(slot, variant) swaps an outfit piece
var state := ""
var _action_t := 0.0
var _pace := 0.0         # the walking pace, smoothed
var show_rod := true
var worn := {}          # gear over the saved look (see restyle)
## The rod slung across the back instead of in the hand: the player's choice (Square,
## set from Player.rod_stowed). With auto_stow it also comes out to fish and cast, and
## goes on the back while the hands are busy (a chore, the tiller, the paddle), then
## comes back (see _process). Turn that off to set it yourself with set_rod_stowed().
var rod_stowed := true
var auto_stow := true
var back_mount: BoneAttachment3D      # on the upper spine, for anything else carried on the back
var fishing := false     # aimed rod, hands on grip and reel (the side view; holding in the boat)
var portage := false     # the canoe up on his shoulders: hands on the gunwales (AnglerPose)
var seated := false      # in the canoe: hips and legs stay in the seated pose under whatever the clip does (cast, hold)
## Resting by the fire, seeing to the line (RestPose): the rod across in front, the reel
## turned `rest_reel` times a second.
var rest_line := false
var rest_reel := 0.0
const AIM_REST := Vector2(deg_to_rad(50.0), deg_to_rad(38.0))
var _rod_key := ""
var _feet := Vector2i(-1, -1)   # the foot bones, left and right
var _stride := 0.0              # how far the left foot was ahead of the right last frame
var _step_due := true           # the leading foot is still swinging forward
var headlamp: SpotLight3D
var lamp_fill: OmniLight3D
## Headlamp tuning (world units; a tile is 1 unit, the angler 0.78 tall)
const LAMP_COLOR := Color(1.0, 0.94, 0.82)
const LAMP_ENERGY := 9.0
const LAMP_RANGE := 8.0      # how far the beam carries
const LAMP_ANGLE := 42.0     # half-angle of the cone, degrees (was 30)
const LAMP_REACH := 3.2      # where the middle of the beam hits the ground, ahead of the feet
const FILL_ENERGY := 1.6
const FILL_RANGE := 3.6      # radius of the soft pool around the angler
var _queue: Array = []   # [clip, speed] to play when the current action ends
## Walking or standing, the rod points straight ahead of the body, tip a little up,
## whatever the arm is doing (the angler faces +Z).
const CARRY_DIR := Vector3(0.0, 0.3, 1.0)
var _hold_top := false
var _hold_release := false   # rod held forward at the release point while the lure flies
## Wind-up speed while aiming: the rod is cocked back in about half a second.
const AIM_SPEED := 4.0
## Forward swing after the button is let go: it starts heavy and whips through (clip speed
## at the top of the back cast, and at the release point).
const SWING_FROM := 1.6
const SWING_TO := 5.2
## Fishing aim (radians) for each moment of the retrieve and the fight.
const AIM_WAIT := Vector2(deg_to_rad(24.0), deg_to_rad(14.0))      # pitch, yaw: rod out over the water
const AIM_FIGHT := Vector2(deg_to_rad(52.0), deg_to_rad(10.0))
const AIM_DIP := Vector2(deg_to_rad(14.0), deg_to_rad(16.0))      # the hookset: reaching down the line...
const AIM_HOOKSET := Vector2(deg_to_rad(98.0), deg_to_rad(-12.0))  # ...then swept back over the shoulder
const AIM_THROUGH := Vector2(deg_to_rad(4.0), deg_to_rad(6.0))    # the end of a cast: rod tip following the lure down
const HOOKSET_DIP := 0.08       # seconds
const HOOKSET_SWEEP := 0.42
const AIM_BOW := Vector2(deg_to_rad(-4.0), deg_to_rad(12.0))      # bowing to a jumping fish
## Where the player holds the rod with a fish on (FightLogic.rod): x + swept back
## over the shoulder / - pointed at the fish, y + held high / - held low and out to the side.
var fight_hold := Vector2.ZERO
var _hookset_t := 0.0
var _bow_t := 0.0
var _pump := 0.0
var _through_t := 0.0       # following through on a cast
var _yank := 0.0            # a run pulling the rod down, easing off


func _ready() -> void:
	add_to_group("angler")   # (restyle() is called on the group when the look changes)
	rig = (load(RIG) as PackedScene).instantiate()
	rig.scale = Vector3.ONE * (HEIGHT / RIG_HEIGHT)
	add_child(rig)
	skeleton = rig.get_node("Skeleton3D")
	anim = rig.get_node("AnimationPlayer")
	_feet = Vector2i(skeleton.find_bone("mixamorig_LeftFoot"), skeleton.find_bone("mixamorig_RightFoot"))
	_load_animations()
	_dress()
	if anim.has_animation("a/paddle"):
		pose.set_sit(anim.get_animation("a/paddle"), skeleton)
	_set_layer(self)
	# the headlamp: a wide cone of light from the forehead onto the ground ahead, plus a
	# soft pool around the angler so the ground underfoot and the nearby shore read too
	headlamp = SpotLight3D.new()
	headlamp.light_color = LAMP_COLOR
	headlamp.light_energy = LAMP_ENERGY
	headlamp.spot_range = LAMP_RANGE
	headlamp.spot_angle = LAMP_ANGLE
	headlamp.spot_attenuation = 0.5        # gentle distance falloff: the far end of the beam still shows
	headlamp.spot_angle_attenuation = 0.6  # soft-edged, evenly lit cone rather than a hot center
	headlamp.shadow_enabled = false   # (the head itself would shadow it)
	headlamp.position = Vector3(0, HEIGHT * 0.93, HEIGHT * 0.15)
	add_child(headlamp)
	headlamp.basis = Basis.looking_at(Vector3(0, -HEIGHT * 0.93, LAMP_REACH), Vector3.UP)   # aimed a few steps ahead
	headlamp.visible = false
	# Fill: sits above and a little ahead of the head. A low beam only grazes flat ground,
	# so this lights the ground from above (trees, rocks and the shoreline around you).
	lamp_fill = OmniLight3D.new()
	lamp_fill.light_color = LAMP_COLOR
	lamp_fill.light_energy = FILL_ENERGY
	lamp_fill.omni_range = FILL_RANGE
	lamp_fill.omni_attenuation = 1.2
	lamp_fill.shadow_enabled = false
	lamp_fill.position = Vector3(0, HEIGHT * 1.8, HEIGHT * 0.7)
	add_child(lamp_fill)
	lamp_fill.visible = false
	play("idle")


## Headlamp brightness, 0 (off) to 1 (full night). The world fades it in at dusk.
func set_lamp(strength: float) -> void:
	headlamp.visible = strength > 0.01
	lamp_fill.visible = strength > 0.01
	headlamp.light_energy = LAMP_ENERGY * strength
	lamp_fill.light_energy = FILL_ENERGY * strength


func _load_animations() -> void:
	var lib := AnimationLibrary.new()
	for key in ANIMS:
		var file: String = ANIMS[key][0]
		if not ResourceLoader.exists(BASE + file):
			continue
		if file.ends_with(".res"):      # (baked for this skeleton already)
			lib.add_animation(key, load(BASE + file))
			continue
		var scn: Node = (load(BASE + file) as PackedScene).instantiate()
		var players := scn.find_children("*", "AnimationPlayer", true, false)
		if players.is_empty():
			scn.free()
			continue
		var src: AnimationPlayer = players[0]
		var a: Animation = src.get_animation(src.get_animation_list()[0]).duplicate(true)
		scn.free()
		_pin_hips(a, HIPS_DROP.get(key, 0.0))
		a.loop_mode = Animation.LOOP_LINEAR if ANIMS[key][1] else Animation.LOOP_NONE
		lib.add_animation(key, a)
	for key in POSES:
		var pose := _pose_animation(BASE + POSES[key])
		if pose:
			lib.add_animation(key, pose)
	anim.add_animation_library("a", lib)


## A held pose as a one-key looping clip. The file gives each bone's turn away from
## its rest pose and how high the hips sit above the feet.
func _pose_animation(path: String) -> Animation:
	if not FileAccess.file_exists(path):
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary) or not data.has("bones"):
		return null
	var a := Animation.new()
	a.length = 1.0
	a.loop_mode = Animation.LOOP_LINEAR
	for i in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(i)
		var q := skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
		if data.bones.has(bone):
			var d: Array = data.bones[bone]
			q = q * Quaternion(d[0], d[1], d[2], d[3])
		var t := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(t, NodePath("Skeleton3D:" + bone))
		a.rotation_track_insert_key(t, 0.0, q)
	var hips := skeleton.find_bone("mixamorig_Hips")
	if hips >= 0:
		var rest := skeleton.get_bone_rest(hips).origin
		var pt := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(pt, NodePath("Skeleton3D:mixamorig_Hips"))
		a.position_track_insert_key(pt, 0.0, Vector3(rest.x, float(data.get("hips_height", rest.y)), rest.z))
	return a


## Keeps the hips over the spot (the game moves the angler; the animation shouldn't).
func _pin_hips(a: Animation, drop := 0.0) -> void:
	for i in a.get_track_count():
		if a.track_get_type(i) == Animation.TYPE_POSITION_3D and String(a.track_get_path(i)).ends_with("mixamorig_Hips"):
			var first: Vector3 = a.track_get_key_value(i, 0)
			for k in a.track_get_key_count(i):
				var v: Vector3 = a.track_get_key_value(i, k)
				a.track_set_key_value(i, k, Vector3(first.x, AnglerStyle.hips_y(v.y - drop), first.z))


## Colors the one-piece Y Bot by which bone moves each vertex: flannel shirt, waders,
## boots, skin. Then a cap on the head and a rod in the right hand.
func _dress() -> void:
	if AnglerModel.available():
		# the built angler (assets/models/angler) replaces the Y Bot mannequin
		for mi in skeleton.find_children("*", "MeshInstance3D", false, false):
			(mi as MeshInstance3D).visible = false
		model = AnglerModel.new(skeleton)
	else:
		_dress_mannequin()
	pose = AnglerPose.new()
	pose.model = model
	pose.name = "AnglerPose"
	skeleton.add_child(pose)
	back_mount = BoneAttachment3D.new()
	back_mount.name = "BackMount"
	skeleton.add_child(back_mount)
	back_mount.bone_name = "mixamorig_Spine2"
	pose.axe = _make_axe()
	skeleton.add_child(pose.axe)
	pose.struck.connect(_chips)
	refresh_rod()


## Dresses the angler as `look` (AnglerLook), or as the saved angler.
## `gear` (kept in `worn` until it is given again) is what is put on over the look:
## {"bottom": "Waders", "jacket": "Rain"}, {} to take it off.
func restyle(look: Dictionary = {}, gear = null) -> void:
	if gear is Dictionary:
		worn = gear
	if model:
		model.apply(AnglerLook.current() if look.is_empty() else look, worn)


## Builds the rod and reel that are equipped now (call again after changing tackle).
func refresh_rod() -> void:
	var rd: RodData = GameState.rod() if GameState else null
	var reel_d: ReelData = GameState.reel() if GameState else null
	var line_d: LineData = GameState.line() if GameState else null
	var key := "%s/%s/%s" % [rd.id if rd else "", reel_d.id if reel_d else "", line_d.id if line_d else ""]
	if rod and key == _rod_key:
		return
	_rod_key = key
	if rod:
		rod.queue_free()
	rod = FishingRod.make(rd, reel_d, line_d)
	skeleton.add_child(rod)
	pose.rod = rod
	pose.softness = lerpf(1.35, 0.7, rd.power if rd else 0.5)   # light rods bend more
	_set_layer(rod)


## The stand-in look, used only if the built model is missing: the Y Bot painted by
## bone, with a cylinder for a cap.
func _dress_mannequin() -> void:
	for mi in skeleton.find_children("*", "MeshInstance3D", false, false):
		var m := mi as MeshInstance3D
		var mat := StandardMaterial3D.new()
		mat.roughness = 0.9
		if m.name == "Alpha_Joints":
			mat.albedo_color = C_JOINTS
		else:
			m.mesh = _paint_by_bone(m)
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
		m.material_override = mat
	var head := BoneAttachment3D.new()
	head.bone_name = "mixamorig_Head"
	skeleton.add_child(head)
	var cap := _part(head, CylinderMesh.new(), Vector3(0, 0.15, 0.01), C_CAP)
	(cap.mesh as CylinderMesh).top_radius = 0.1
	(cap.mesh as CylinderMesh).bottom_radius = 0.115
	(cap.mesh as CylinderMesh).height = 0.09
	var brim := _part(head, BoxMesh.new(), Vector3(0, 0.11, 0.12), C_CAP.darkened(0.1))
	(brim.mesh as BoxMesh).size = Vector3(0.17, 0.015, 0.13)


func _set_layer(n: Node) -> void:
	if n is VisualInstance3D:
		# on the world's layer too, so the angler still casts its shadow there; the crisp
		# copy from the unfiltered pass covers the filtered one
		(n as VisualInstance3D).layers = ((LAYER | 1) if CRISP else 1) | LookMask.BIT   # (crisp in the Hybrid look)
	for c in n.get_children():
		_set_layer(c)


func _part(parent: Node3D, mesh: PrimitiveMesh, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _paint_by_bone(m: MeshInstance3D) -> ArrayMesh:
	var src := m.mesh as ArrayMesh
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var per := bones.size() / maxi(1, verts.size())
		var cols := PackedColorArray()
		cols.resize(verts.size())
		var cache := {}
		for v in verts.size():
			var best := 0
			var bw := -1.0
			for k in per:
				if weights[v * per + k] > bw:
					bw = weights[v * per + k]
					best = bones[v * per + k]
			if not cache.has(best):
				cache[best] = _part_color(_bind_name(m, best))
			cols[v] = cache[best]
		arrays[Mesh.ARRAY_COLOR] = cols
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), arrays)
	return out


func _bind_name(m: MeshInstance3D, idx: int) -> String:
	if m.skin and idx < m.skin.get_bind_count():
		var n := String(m.skin.get_bind_name(idx))
		if n != "":
			return n
		return skeleton.get_bone_name(m.skin.get_bind_bone(idx))
	return skeleton.get_bone_name(idx) if idx < skeleton.get_bone_count() else ""


func _part_color(bone: String) -> Color:
	if bone.contains("Hand") or bone.contains("Head") or bone.contains("Neck") or bone.contains("Eye"):
		return C_SKIN
	if bone.contains("Foot") or bone.contains("Toe"):
		return C_BOOTS
	if bone.contains("Leg") or bone.contains("Hips"):
		return C_PANTS
	return C_SHIRT


# ------------------------------------------------------------ animation states

func play(name: String, blend := 0.25, speed := 1.0) -> void:
	if not anim.has_animation("a/" + name):
		name = "idle"
	if state == name and anim.is_playing():
		anim.speed_scale = speed
		return
	state = name
	anim.play("a/" + name, blend)
	anim.speed_scale = speed


## Walking at `pace` world units per second (0 = standing), the clip run at the speed
## that keeps the feet from sliding. Runs only when `jogging`, and never `loaded` (the canoe, the cart).
func locomote(pace: float, holding_rod: bool, jogging := false, loaded := false) -> void:
	_pace = lerpf(_pace, pace, 0.25) if pace > 0.05 else 0.0
	if _action_t > 0.0:
		return
	var k := HEIGHT / RIG_HEIGHT
	if pace > 0.05 and not loaded and jogging and anim.has_animation("a/jog"):
		play("jog", 0.2, clampf(_pace / (JOG_SPEED * k), 0.75, 1.15))
	elif pace > 0.05 and not loaded and _pace > STEP_OUT * (0.88 if state == "stride" else 1.0):
		play("stride", 0.25, clampf(_pace / (STRIDE_SPEED * k), 0.7, 1.6))
	elif pace > 0.05:
		play("walk", 0.2, clampf(_pace / (WALK_SPEED * k), 0.6, 1.7))
	else:
		play("hold" if holding_rod else "idle", 0.35)


## Aiming: the back cast plays up to the top and holds there, rod cocked.
func aim() -> void:
	if state != "cast" or _hold_top == false:
		play("cast", 0.15, AIM_SPEED)
		anim.speed_scale = AIM_SPEED
		_hold_top = true
		_hold_release = false


## Release: the forward swing and follow-through, then holding the rod.
## The rod stops at the release point and holds there until follow_through().
func release() -> void:
	if state != "cast":
		play("cast", 0.1)
		anim.seek(CAST_TOP, true)
	_hold_top = false
	_hold_release = true
	anim.speed_scale = SWING_FROM


## True once the forward swing has reached the release point (the lure can go).
func at_release_point() -> bool:
	return state != "cast" or (not _hold_top and anim.current_animation_position >= CAST_RELEASE)


## The lure has landed: finish the follow-through, then hold the rod.
func follow_through() -> void:
	if state == "cast" and _hold_release:
		_hold_release = false
		anim.speed_scale = 1.5


## A game action (dig, pull, cook, land): one of its clips plays through once, a
## little quicker than Mixamo's pace. Returns how long it takes.
func act(kind: String) -> float:
	if CHORES.has(kind):
		_queue.clear()
		play("idle", 0.15)
		state = "chore"   # (the idle clip runs under the pose; the rod is set down)
		_action_t = CHORES[kind]
		pose.start_chore("pickup" if kind == "place" else kind, _action_t)
		return _action_t
	var spec: Array = ACTIONS.get(kind, [[kind], 1.0])
	var clips: Array = (spec[0] as Array).filter(func(c): return anim.has_animation("a/" + c))
	if clips.is_empty():
		return 0.0
	var clip: String = clips[randi() % clips.size()]
	var speed: float = spec[1]
	_queue.clear()
	play(clip, 0.2, speed)
	_action_t = anim.get_animation("a/" + clip).length / speed
	return _action_t


## Waking at camp: a moment lying in the sleeping pose (face up or face down, at
## random), then getting up. Returns the total time.
func wake_up() -> float:
	var v := "a" if randf() < 0.5 else "b"
	if not anim.has_animation("a/sleep_" + v):
		return 0.0
	play("sleep_" + v, 0.0)
	var stand := anim.get_animation("a/wake_" + v).length / 1.6 if anim.has_animation("a/wake_" + v) else 0.0
	_queue = [["wake_" + v, 1.6]]
	_action_t = 2.2
	return 2.2 + stand


## Straight out of the sleeping pose (the shack: up and standing beside the cot).
func cancel_sleep() -> void:
	_queue.clear()
	_action_t = 0.0
	play("idle", 0.0)


func busy() -> bool:
	return _action_t > 0.0


## Stops a chore part way (Square let go mid-chop): straight back to standing.
func cancel_chore() -> void:
	if state != "chore":
		return
	_action_t = 0.0
	_queue.clear()
	pose.chore_len = minf(pose.chore_len, pose.chore_t + 0.25)   # (eases the arms down)
	play("idle", 0.25)


## Emits `stepped` as each foot lands: the moment the leading foot stops gaining on the other.
func _watch_feet() -> void:
	if _feet.x < 0 or _feet.y < 0 or not state in ["walk", "stride", "jog"]:
		_step_due = true
		_stride = 0.0
		return
	var s := skeleton.get_bone_global_pose(_feet.x).origin.z - skeleton.get_bone_global_pose(_feet.y).origin.z
	if s * _stride < 0.0:
		_step_due = true   # the feet passed each other
	elif _step_due and absf(s) < absf(_stride):
		_step_due = false
		stepped.emit()
	_stride = s


func _process(dt: float) -> void:
	_watch_feet()
	if _action_t > 0.0:
		_action_t -= dt
		if _action_t <= 0.0:
			if _queue.is_empty():
				play("idle", 0.4)
			else:
				var nxt: Array = _queue.pop_front()
				play(nxt[0], 0.3, nxt[1])
				_action_t = anim.get_animation("a/" + nxt[0]).length / float(nxt[1])
	pose.carry = state in ["idle", "walk", "stride", "jog"] and not fishing
	pose.carry_dir = CARRY_DIR
	pose.two_hands = state == "cast"
	pose.sit_target = 1.0 if seated else 0.0
	pose.sit_raise = AnglerPose.SIT_RAISE if not rest_line else 0.03   # (seeing to the line: down by the lap)
	pose.portage_target = 1.0 if portage else 0.0
	# the rod is wherever the player put it (Square). Fishing and casting have it in
	# hand; a chore, the tiller or the paddle sling it on the back only while they last
	if auto_stow:
		if fishing or rest_line or state in ["cast", "hold"]:
			pose.stowed = false
		else:
			pose.stowed = rod_stowed or state in ["chore", "dig", "pull", "pick", "plant", "cabinet", "drive", "paddle"]
	else:
		pose.stowed = rod_stowed
	pose.show_rod = show_rod and (GameState == null or GameState.has_rod()) and not (state in ["land", "sleep_a", "wake_a", "sleep_b", "wake_b"])
	# the aimed fishing pose takes over from the clip while holding the rod (not mid-cast)
	var aiming := (fishing or rest_line or state == "hold") and state != "cast"
	pose.weight_target = 1.0 if aiming else 0.0
	pose.left_target = 1.0 if aiming else 0.0
	if not fishing:
		pose.pitch_target = AIM_WAIT.x
		pose.yaw_target = AIM_WAIT.y
		pose.lean_target = 0.0
		pose.brace_target = Vector3.ZERO
		pose.stiffness = AnglerPose.AIM_STIFF
		pose.reel_rate = 0.0
		pose.has_line = false
		if rest_line:
			pose.pitch_target = AIM_REST.x
			pose.yaw_target = AIM_REST.y
			pose.reel_rate = rest_reel
	if state == "cast":
		var t := anim.current_animation_position
		if _hold_top and t >= CAST_TOP:
			anim.seek(CAST_TOP, true)
			anim.speed_scale = 0.0
		elif _hold_release and t >= CAST_RELEASE:
			anim.seek(CAST_RELEASE, true)
			anim.speed_scale = 0.0
		elif _hold_release:
			anim.speed_scale = lerpf(SWING_FROM, SWING_TO, clampf((t - CAST_TOP) / (CAST_RELEASE - CAST_TOP), 0.0, 1.0))
		elif not _hold_top and t >= CAST_DONE:
			play("hold", 0.4)


func rod_tip_position() -> Vector3:
	return rod.tip_position() if rod else global_position + Vector3(0, HEIGHT, 0)


# ------------------------------------------------------------ fishing

## Fishing on (rod aimed, hands on grip and reel) or off (the clips carry the rod).
func set_rod_stowed(on: bool) -> void:
	auto_stow = false
	rod_stowed = on


func set_fishing(on: bool) -> void:
	fishing = on
	_hookset_t = 0.0
	_bow_t = 0.0
	_through_t = 0.0
	_yank = 0.0
	if on:
		refresh_rod()
		play("hold", 0.2)


## Each frame while fishing. `reel` 0..1 how hard the handle is turned, `tension`
## 0..1 the load on the line, `line_to` where the line goes (global), `fight` true
## with a fish on, `shaking` while it thrashes.
func fish_tick(dt: float, reel: float, tension: float, line_to: Vector3, fight: bool, shaking := false) -> void:
	_hookset_t = maxf(0.0, _hookset_t - dt)
	_bow_t = maxf(0.0, _bow_t - dt)
	_through_t = maxf(0.0, _through_t - dt)
	_yank = move_toward(_yank, 0.0, dt / 0.9)
	var stiff := AnglerPose.AIM_STIFF
	var brace := Vector3(0.0, 0.015, 0.0)
	var load_min := 0.0
	var aim := AIM_FIGHT if fight else AIM_WAIT
	var lean := 0.0
	if fight:
		# heavier load: rod higher, leaning back; reeling hard on a heavy fish pumps the rod
		aim.x += tension * deg_to_rad(10.0)
		lean = deg_to_rad(4.0) + tension * deg_to_rad(14.0)
		brace = Vector3(0.03 + tension * 0.07, 0.03 + tension * 0.06, tension * 0.12)
		# the held rod: same angle the side view's rod dial shows (UnderwaterView.rod_dial_angle),
		# held low it also swings out to the side; leaning back into a high rod
		var held := fight_hold.length() > 0.1
		aim.x = UnderwaterView.rod_dial_angle(fight_hold) + tension * deg_to_rad(8.0)
		aim.y += maxf(-fight_hold.y, 0.0) * deg_to_rad(40.0)
		lean += maxf(fight_hold.y, 0.0) * deg_to_rad(8.0) + maxf(fight_hold.x, 0.0) * deg_to_rad(10.0)
		if reel > 0.2 and tension > 0.45 and not held:
			# a long heave up, then a quick drop to wind down on it
			_pump = fmod(_pump + dt / 1.35, 1.0)
			var heave := smoothstep(0.0, 0.62, _pump) * (1.0 - smoothstep(0.68, 0.98, _pump))
			aim.x += lerpf(-13.0, 17.0, heave) * PI / 180.0
			lean += heave * deg_to_rad(9.0)
			brace += Vector3(0.06, 0.03, 0.1) * heave
		else:
			_pump = 0.0
		if shaking:
			var t := Time.get_ticks_msec() * 0.001
			aim.y += sin(t * 30.0) * deg_to_rad(7.0)
			aim.x += sin(t * 23.0) * deg_to_rad(6.0)
		# a run drags the rod down and the angler after it
		aim.x -= _yank * deg_to_rad(26.0)
		lean -= _yank * deg_to_rad(15.0)
		brace += Vector3(-0.11, 0.05, -0.1) * _yank
	else:
		# point the rod a little toward the lure as it comes in
		var to := skeleton.global_transform.affine_inverse() * line_to
		var drop := clampf(-to.y / maxf(1.0, to.length()), 0.0, 1.0)
		aim.x -= drop * deg_to_rad(10.0)
	if _hookset_t > 0.0:
		stiff = AnglerPose.SNAP_STIFF
		if _hookset_t > HOOKSET_SWEEP:
			aim = AIM_DIP
			lean = deg_to_rad(-7.0)
			brace = Vector3(-0.05, 0.05, -0.1)
		else:
			aim = AIM_HOOKSET
			lean = deg_to_rad(21.0)
			brace = Vector3(0.15, 0.1, 0.38)
			load_min = 0.95 * smoothstep(0.0, 0.2, _hookset_t)
	elif _through_t > 0.0:
		aim = AIM_THROUGH
		stiff = AnglerPose.SNAP_STIFF if _through_t > 0.4 else AnglerPose.AIM_STIFF * 0.5
		lean = deg_to_rad(-9.0)
		brace = Vector3(-0.07, 0.04, -0.12)
	elif _bow_t > 0.0:
		aim = AIM_BOW
		lean = deg_to_rad(-6.0)
	pose.pitch_target = aim.x
	pose.yaw_target = aim.y
	pose.lean_target = lean
	pose.brace_target = brace
	pose.stiffness = stiff
	# a handle turn is about 1.5 turns a second at full reel
	pose.reel_rate = reel * 2.2
	pose.line_load = maxf(tension, load_min) if fight else minf(0.15, tension)
	pose.line_to = skeleton.global_transform.affine_inverse() * line_to
	pose.has_line = true


## A twitch of the rod tip: `dir` is (toward the water, up). Flicking the right stick
## twitches that way; RMB / Cross snaps the tip down.
func twitch(dir: Vector2) -> void:
	if dir.length() < 0.2:
		dir = Vector2(0.0, -1.0)
	pose.kick(dir.normalized(), 1.0)


## Setting the hook: a short dip toward the fish, then the hips, knees and shoulders
## sweep the rod up and back until it's bent double, then into the fight pose.
func hookset() -> void:
	_hookset_t = HOOKSET_DIP + HOOKSET_SWEEP


## The end of a cast, picked up mid-swing: the rod comes over from behind the shoulder,
## whips past the release and follows the lure down, then settles.
func cast_through() -> void:
	_through_t = 0.75
	pose.weight = 1.0
	pose.left_weight = 0.0
	pose.pitch = deg_to_rad(128.0)
	pose.yaw = deg_to_rad(-10.0)
	pose._pitch_v = 3.0      # (still drifting back for an instant)
	pose._yaw_v = 0.0
	pose.lean = deg_to_rad(15.0)
	pose.brace = Vector3(0.09, 0.03, 0.2)
	pose._bend = Vector3.ZERO
	pose._bend_v = Vector3.ZERO
	pose._prev_rod_dir = Vector3.ZERO


## A fish bolting: the rod is hauled down and the angler a step toward it.
func yank(strength := 1.0) -> void:
	_yank = maxf(_yank, strength)
	pose._pitch_v -= 5.0 * strength


## Bowing to a jumping fish: rod tip down toward it for a moment.
func lower_rod() -> void:
	_bow_t = 0.7


# ------------------------------------------------------------ chores

## The wood axe, in rig metres: a hickory handle up +Y from the butt, the head at the
## top with its blade toward +Z.
func _make_axe() -> Node3D:
	var root := Node3D.new()
	root.name = "Axe"
	root.visible = false
	var handle := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.016
	hm.bottom_radius = 0.02
	hm.height = 0.72
	hm.radial_segments = 8
	handle.mesh = hm
	handle.position.y = 0.36
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.62, 0.46, 0.28)
	wood.roughness = 0.8
	handle.material_override = wood
	root.add_child(handle)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.32, 0.33, 0.35)
	steel.metallic = 0.6
	steel.roughness = 0.45
	var head := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 0.09, 0.2)
	head.mesh = bm
	head.position = Vector3(0, 0.68, 0.04)
	head.material_override = steel
	root.add_child(head)
	var bit := MeshInstance3D.new()   # the flared cutting edge
	var pm := PrismMesh.new()
	pm.size = Vector3(0.15, 0.05, 0.03)
	bit.mesh = pm
	bit.rotation = Vector3(PI / 2, 0, PI / 2)
	bit.position = Vector3(0, 0.68, 0.155)
	var edge := steel.duplicate() as StandardMaterial3D
	edge.albedo_color = Color(0.62, 0.63, 0.64)
	bit.material_override = edge
	root.add_child(bit)
	return root


## Chips fly off the trunk where the axe bit.
func _chips(_at: Vector3) -> void:
	Sfx.play("chop_axe_01", 0.55, 0.1)
	if not pose.axe or not is_inside_tree():
		return
	var head: Vector3 = pose.axe.global_transform * Vector3(0, 0.68, 0.12)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 10
	p.lifetime = 0.6
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -3.0, 0)
	var cm := BoxMesh.new()
	cm.size = Vector3(0.025, 0.006, 0.018)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.72, 0.5)
	cm.material = m
	p.mesh = cm
	get_parent().add_child(p)
	p.global_position = head
	p.emitting = true
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)
