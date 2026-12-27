extends "bake_stroll.gd"
## Bakes assets/animations/sprint.res, the angler's run while the sprint trigger is held.
## Mixamo's jog takes short quick steps, and played fast enough to keep up it looked like
## hurried shuffling. This keeps the jog's upper body, leaning in and with a bigger arm
## swing, over legs drawn from scratch: long strides with both feet off the ground between.
##   godot --headless -s tools/bake_sprint.gd

const JOG := "res://assets/animations/Jog Forward.fbx"
const SPRINT_OUT := "res://assets/animations/sprint.res"
const LENGTH := 0.62              # seconds for two steps
const LEAN := 7.0                 # degrees further forward
const ARMS := 1.25                # of the jog's swing
const RISE := 0.035               # the hips, up and down either side of their middle
## One foot through a cycle, from the moment it lands: [phase, ankle ahead of the hips,
## ankle off the ground, foot pitch in degrees (+ is toe down)], in metres on the clip's rig. It crosses the
## ground in the first GROUND of the cycle: Angler.JOG_SPEED is that distance over that time.
const GROUND := 0.17
const STEP := [[0.0, 0.36, 0.0, -6.0], [0.085, -0.04, 0.0, 4.0], [0.17, -0.44, 0.085, 42.0], [0.30, -0.62, 0.30, 78.0], [0.45, -0.40, 0.44, 80.0],
	[0.60, 0.04, 0.38, 42.0], [0.75, 0.42, 0.27, 8.0], [0.89, 0.53, 0.12, -10.0]]


func _run() -> void:
	var a = load("res://scripts/iso/angler.gd").new()
	root.add_child(a)
	a.restyle(load("res://scripts/iso/angler_look.gd").complete({"body": "m", "build": "normal"}), {})
	sk = a.skeleton
	var scn: Node = load(JOG).instantiate()
	var player: AnimationPlayer = scn.find_children("*", "AnimationPlayer", true, false)[0]
	var src: Animation = player.get_animation(player.get_animation_list()[0]).duplicate(true)
	scn.free()
	a._pin_hips(src)
	src.loop_mode = Animation.LOOP_LINEAR
	a.anim.get_animation_library("a").add_animation("src", src)
	var out := Animation.new()
	out.length = LENGTH
	out.loop_mode = Animation.LOOP_LINEAR
	var tracks := {}
	for i in sk.get_bone_count():
		tracks[i] = out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(tracks[i], NodePath("Skeleton3D:" + sk.get_bone_name(i)))
	var hips := sk.find_bone(P + "Hips")
	var hip_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(hip_track, NodePath("Skeleton3D:" + P + "Hips"))
	# when the jog's left foot lands, how high its hips ride, and its arms' middle
	var land := 0.0
	var ahead := -9.0
	var mean := 0.0
	var mid := {"Left": Vector3.ZERO, "Right": Vector3.ZERO}
	for f in FRAMES:
		_at(a, src.length * f / FRAMES)
		mean += sk.get_bone_pose_position(hips).y / FRAMES
		var z := _pos("LeftFoot").z - _pos("RightFoot").z
		if z > ahead:
			ahead = z
			land = float(f) / FRAMES + 0.06      # (the feet are furthest apart just before it lands)
		for s in mid:
			mid[s] += (_pos(s + "ForeArm") - _pos(s + "Arm")).normalized() / FRAMES
	sk.reset_bone_poses()
	var flat := {}
	for s in mid:
		flat[s] = sk.get_bone_global_rest(sk.find_bone(P + s + "Foot")).basis.get_rotation_quaternion()
	var ground: float = sk.get_bone_global_rest(sk.find_bone(P + "LeftFoot")).origin.y
	for f in FRAMES + 1:
		var ph := float(f % FRAMES) / FRAMES
		_at(a, src.length * fposmod(ph + land, 1.0))
		var h := sk.get_bone_pose_position(hips)
		h.y = mean + 0.01 - RISE * cos(TAU * 2.0 * (ph - GROUND * 0.55))      # (lowest over the planted foot)
		sk.set_bone_pose_position(hips, h)
		_turn("Spine", Quaternion(Vector3.RIGHT, deg_to_rad(LEAN)))
		_turn("Head", Quaternion(Vector3.RIGHT, deg_to_rad(-LEAN * 0.8)))
		for s in mid:
			var u := (_pos(s + "ForeArm") - _pos(s + "Arm")).normalized()
			var m: Vector3 = mid[s]
			_turn(s + "Arm", Quaternion(u, Vector3(u.x, u.y, m.z + (u.z - m.z) * ARMS).normalized()))
			var k := _step(fposmod(ph + (0.0 if s == "Left" else 0.5), 1.0))
			var foot := Vector3((0.065 if s == "Left" else -0.065) + h.x, ground + k.y, h.z + k.x)
			_leg(s, foot, Quaternion(Vector3.RIGHT, deg_to_rad(k.z)) * (flat[s] as Quaternion))
			_set_global(s + "ToeBase", Quaternion(Vector3.RIGHT, deg_to_rad(k.z * 0.45 if k.z > 0.0 else k.z)) * sk.get_bone_global_rest(sk.find_bone(P + s + "ToeBase")).basis.get_rotation_quaternion())
		var t := LENGTH * f / FRAMES
		for i in tracks:
			out.rotation_track_insert_key(tracks[i], t, sk.get_bone_pose_rotation(i))
		out.position_track_insert_key(hip_track, t, sk.get_bone_pose_position(hips))
	print("sprint: ", error_string(ResourceSaver.save(out, SPRINT_OUT)), ", covers ", (STEP[0][1] - STEP[2][1]) / (GROUND * LENGTH), " a second")
	quit()


## The foot at `ph` (0..1) of the cycle: x ahead, y up, z pitch.
func _step(ph: float) -> Vector3:
	var n := STEP.size()
	var i := n - 1
	while STEP[i][0] > ph:
		i -= 1
	var at := func(j: int) -> Array:
		var k: Array = STEP[posmod(j, n)]
		return [k[0] + floorf(float(j) / n), Vector3(k[1], k[2], k[3])]
	var p0: Array = at.call(i - 1)
	var p1: Array = at.call(i)
	var p2: Array = at.call(i + 1)
	var p3: Array = at.call(i + 2)
	var w: float = (ph - p1[0]) / (p2[0] - p1[0])
	if i < 2:                              # planted: it goes straight back at an even pace
		return (p1[1] as Vector3).lerp(p2[1], w) * Vector3(1, 0, 1) + Vector3(0, lerpf(p1[1].y, p2[1].y, w * w), 0)
	return (p1[1] as Vector3).cubic_interpolate_in_time(p2[1], p0[1], p3[1], w, p2[0] - p1[0], p0[0] - p1[0], p3[0] - p1[0])
