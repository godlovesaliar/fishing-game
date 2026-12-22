class_name CartPose
extends SkeletonModifier3D
## Pushing the hand cart: runs after AnglerPose (it's added to the skeleton later), on
## top of the walk / idle clips. The torso leans into the push, both hands close round
## the cart's grip (overhand, palms down, thumbs in), the elbows bend back and a little
## out, and the shoulders drop a touch. The legs keep the walk clip.
##
## CartProps sets `target` (1 while pushing) and the two grip points every frame, in
## the skeleton's own space (metres, the angler faces +Z, +X is their left).

var target := 0.0
var weight := 0.0
var grip_l := Vector3(0.11, 0.95, 0.38)
var grip_r := Vector3(-0.11, 0.95, 0.38)
## How the walk feels behind it: 0 standing, 1 walking (CartProps eases it); the lean
## deepens a little with the effort of getting it rolling.
var effort := 0.0

const LEAN := 0.2               # radians forward through the spine, standing
const LEAN_WALK := 0.09         # and this much more on the move
const SHRUG := 0.05             # shoulders forward and down onto the bar
## Where each elbow bends toward, from its shoulder: back, down and out to the side.
const POLE := Vector3(0.45, -0.35, -0.55)

var _bones := {}


func _bone(n: String) -> int:
	if not _bones.has(n):
		_bones[n] = get_skeleton().find_bone("mixamorig_" + n)
	return _bones[n]


func _process_modification_with_delta(dt: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	dt = clampf(dt, 0.0, 0.05)
	weight = move_toward(weight, target, dt / 0.25)
	if weight <= 0.0:
		return
	var w := smoothstep(0.0, 1.0, weight)
	# lean into it
	var lean := (LEAN + LEAN_WALK * effort) * w
	_add_rot(sk, "Spine", Vector3.RIGHT, lean * 0.4)
	_add_rot(sk, "Spine1", Vector3.RIGHT, lean * 0.35)
	_add_rot(sk, "Spine2", Vector3.RIGHT, lean * 0.25)
	_add_rot(sk, "Neck", Vector3.RIGHT, -lean * 0.6)   # (eyes stay ahead, not on the ground)
	for side in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		_add_rot(sk, side + "Shoulder", Vector3.RIGHT, SHRUG * w)
		var grip: Vector3 = grip_l if side == "Left" else grip_r
		# overhand on a bar running across: palm down, fingers forward over the bar,
		# thumb toward the middle (Mixamo hands: +Y fingers, +Z out of the palm,
		# right +X / left -X to the thumb, so +X skeleton for both)
		var x := Vector3(1, 0, 0)
		var z := Vector3(0, -1, 0.18).normalized()
		var y := z.cross(x).normalized()
		z = x.cross(y).normalized()
		var hand := Transform3D(Basis(x, y, z), grip - (y * 0.085 + z * 0.03) * AnglerStyle.HAND)
		var cur := sk.get_bone_global_pose(_bone(side + "Hand"))
		var sh := sk.get_bone_global_pose(_bone(side + "Arm")).origin
		var pole := sh + Vector3(POLE.x * out, POLE.y, POLE.z)
		_reach(sk, side + "Arm", side + "ForeArm", side + "Hand", cur.interpolate_with(hand, w), pole)
		_curl(sk, side, w)


func _add_rot(sk: Skeleton3D, bone: String, axis: Vector3, ang: float) -> void:
	var i := _bone(bone)
	if i < 0 or absf(ang) < 0.00001:
		return
	sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * Quaternion(axis, ang))


## Fingers round the bar (as AnglerPose closes them round the rod grip), thumb under.
func _curl(sk: Skeleton3D, side: String, w: float) -> void:
	var curls := [["HandMiddle1", 1.1], ["HandMiddle2", 1.0], ["HandMiddle3", 0.7],
		["HandIndex1", 1.1], ["HandIndex2", 1.0], ["HandRing1", 1.2], ["HandRing2", 1.05], ["HandPinky1", 1.25], ["HandPinky2", 1.0],
		["HandThumb1", 0.35], ["HandThumb2", 0.5]]
	for c in curls:
		var i := _bone(side + c[0])
		if i < 0:
			continue
		var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
		var want := rest * Quaternion(Vector3.RIGHT, c[1])
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(want, w))


## Two-bone IK (as AnglerPose._reach): upper arm, forearm and hand so the hand lands on
## `target`, the elbow bending toward `pole` (all skeleton space).
func _reach(sk: Skeleton3D, upper: String, lower: String, hand: String, target_xf: Transform3D, pole: Vector3) -> void:
	var u := _bone(upper)
	var l := _bone(lower)
	var h := _bone(hand)
	if u < 0 or l < 0 or h < 0:
		return
	var ug := sk.get_bone_global_pose(u)
	var lg := sk.get_bone_global_pose(l)
	var hg := sk.get_bone_global_pose(h)
	var a := ug.origin
	var l1 := a.distance_to(lg.origin)
	var l2 := lg.origin.distance_to(hg.origin)
	var t := target_xf.origin
	var to := t - a
	var d := clampf(to.length(), 0.05, (l1 + l2) * 0.999)
	var dir := to.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var pv := pole - a
	pv = (pv - dir * pv.dot(dir))
	pv = pv.normalized() if pv.length() > 0.0001 else Vector3.DOWN
	var elbow := a + dir * (l1 * cos_a) + pv * (l1 * sqrt(1.0 - cos_a * cos_a))
	var q1 := Quaternion((lg.origin - a).normalized(), (elbow - a).normalized())
	var new_u := Transform3D(Basis(q1) * ug.basis, a)
	var parent_u := sk.get_bone_global_pose(sk.get_bone_parent(u))
	sk.set_bone_pose_rotation(u, (parent_u.basis.inverse() * new_u.basis).get_rotation_quaternion())
	var new_l := new_u * sk.get_bone_pose(l)
	var wrist := new_l * sk.get_bone_pose(h).origin
	var q2 := Quaternion((wrist - new_l.origin).normalized(), (t - new_l.origin).normalized())
	new_l.basis = Basis(q2) * new_l.basis
	sk.set_bone_pose_rotation(l, (new_u.basis.inverse() * new_l.basis).get_rotation_quaternion())
	sk.set_bone_pose_rotation(h, (new_l.basis.orthonormalized().inverse() * target_xf.basis.orthonormalized()).get_rotation_quaternion())
