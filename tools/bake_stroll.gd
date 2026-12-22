extends SceneTree
## Bakes assets/animations/stroll.res, the angler's walk, from Mixamo's "walking": that
## one swung the arms out wide like a weightlifter, bounced and leaned. Here the elbows
## stay in, the arms swing less and mostly fore and aft, the hips bob about half as much,
## and the steps are a little longer and closer together, planted with two-bone IK.
## Run again after changing the numbers here or the leg lengths in AnglerStyle:
##   godot --headless -s tools/bake_stroll.gd

const P := "mixamorig_"
const SRC := "res://assets/animations/_Basic Locomotion Pack/walking.fbx"
const OUT := "res://assets/animations/stroll.res"
const FRAMES := 32
const BOB := 0.55          # of the clip's bounce
const ARM_IN := 0.8        # how far the upper arms come in toward the sides (1: all the way)
const SWING := 0.6         # of the clip's swing, fore and aft
const STRIDE := 1.2        # of the clip's step (Angler.WALK_SPEED counts on it)
const TRACK := 0.85        # how far apart the feet land
const UPRIGHT := 3.5       # degrees less lean

var sk: Skeleton3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var S = load("res://scripts/iso/angler_style.gd")
	var a = load("res://scripts/iso/angler.gd").new()
	root.add_child(a)
	a.restyle(load("res://scripts/iso/angler_look.gd").complete({"body": "m", "build": "normal"}), {})
	sk = a.skeleton
	var scn: Node = load(SRC).instantiate()
	var player: AnimationPlayer = scn.find_children("*", "AnimationPlayer", true, false)[0]
	var src: Animation = player.get_animation(player.get_animation_list()[0]).duplicate(true)
	scn.free()
	a._pin_hips(src)
	src.loop_mode = Animation.LOOP_LINEAR
	a.anim.get_animation_library("a").add_animation("src", src)
	var out := Animation.new()
	out.length = src.length
	out.loop_mode = Animation.LOOP_LINEAR
	var tracks := {}
	for i in sk.get_bone_count():
		tracks[i] = out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(tracks[i], NodePath("Skeleton3D:" + sk.get_bone_name(i)))
	var hips := sk.find_bone(P + "Hips")
	var hip_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(hip_track, NodePath("Skeleton3D:" + P + "Hips"))
	var mean := 0.0
	for f in FRAMES:
		_at(a, src.length * f / FRAMES)
		mean += sk.get_bone_pose_position(hips).y / FRAMES
	for f in FRAMES + 1:
		_at(a, src.length * (f % FRAMES) / FRAMES)
		var feet := {}
		for s in ["Left", "Right"]:
			feet[s] = sk.get_bone_global_pose(sk.find_bone(P + s + "Foot"))
		var h := sk.get_bone_pose_position(hips)
		h.y = mean + (h.y - mean) * BOB
		sk.set_bone_pose_position(hips, h)
		_turn("Spine", Quaternion(Vector3.RIGHT, deg_to_rad(-UPRIGHT)))
		_turn("Head", Quaternion(Vector3.RIGHT, deg_to_rad(UPRIGHT * 0.6)))
		for s in ["Left", "Right"]:
			_arm(s, 1.0 if s == "Left" else -1.0)
			var g: Transform3D = feet[s]
			_leg(s, g.origin * Vector3(TRACK, 1.0, STRIDE), g.basis.get_rotation_quaternion())
		var t := src.length * f / FRAMES
		for i in tracks:
			out.rotation_track_insert_key(tracks[i], t, sk.get_bone_pose_rotation(i))
		out.position_track_insert_key(hip_track, t, sk.get_bone_pose_position(hips))
	print("stroll: ", error_string(ResourceSaver.save(out, OUT)), ", leg ", S.LEG)
	quit()


func _at(a, t: float) -> void:
	a.anim.play("a/src", 0.0)
	a.anim.seek(t, true)


func _pos(b: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(P + b)).origin


func _set_global(b: String, q: Quaternion) -> void:
	var i := sk.find_bone(P + b)
	var up := sk.get_bone_global_pose(sk.get_bone_parent(i)).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, (up.inverse() * q).normalized())


func _turn(b: String, q: Quaternion) -> void:
	_set_global(b, q * sk.get_bone_global_pose(sk.find_bone(P + b)).basis.get_rotation_quaternion())


func _arm(s: String, out: float) -> void:
	var u := (_pos(s + "ForeArm") - _pos(s + "Arm")).normalized()
	var u2 := Vector3(lerpf(u.x, out * 0.10, ARM_IN), u.y, u.z * SWING).normalized()
	_turn(s + "Arm", Quaternion(u, u2))
	var fore := (_pos(s + "Hand") - _pos(s + "ForeArm")).normalized()
	var bend := 0.24 + 0.42 * smoothstep(-0.35, 0.45, u2.z)      # the elbow bends as the arm comes forward
	var ahead := (Vector3(0, 0, 1) - u2 * u2.z).normalized()
	_turn(s + "ForeArm", Quaternion(fore, (u2 * cos(bend) + ahead * sin(bend) - Vector3(out * 0.05, 0, 0)).normalized()))


func _leg(s: String, foot: Vector3, turn: Quaternion) -> void:
	var h := _pos(s + "UpLeg")
	var k := _pos(s + "Leg")
	var l1 := h.distance_to(k)
	var l2 := k.distance_to(_pos(s + "Foot"))
	var d := clampf((foot - h).length(), 0.1, (l1 + l2) * 0.999)
	var u := (foot - h).normalized()
	var pole := Vector3(0.04 if s == "Left" else -0.04, 0, 1)
	pole = (pole - u * pole.dot(u)).normalized()
	var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	_turn(s + "UpLeg", Quaternion((k - h).normalized(), (u * c + pole * sqrt(1.0 - c * c)).normalized()))
	k = _pos(s + "Leg")
	_turn(s + "Leg", Quaternion((_pos(s + "Foot") - k).normalized(), (h + u * d - k).normalized()))
	_set_global(s + "Foot", turn)
