class_name AnglerPose
extends SkeletonModifier3D
## Works the angler's arms and rod on top of the Mixamo clips, every frame:
##
##  - The rod lies in the right hand: across the palm, thumb up the grip, the reel
##    stem between the fingers (GRIP). While a clip has the rod (walking, the cast,
##    chores) it simply rides in that hand.
##  - While fishing (`weight` 1), the rod is aimed instead (pitch / yaw, springy, so
##    it whips and settles), the right arm reaches to its grip with two-bone IK, the
##    left hand turns the reel handle, the fingers close round grip and knob, and the
##    torso leans into the fish.
##  - The blank bends toward the line by the load on it, plus a little whip when the
##    rod is snapped about (twitches, the hookset, the cast).
##
## Space: everything here is in the skeleton's frame (metres, the angler faces +Z).

## The rod in the right hand's bone frame (GRIP = rod frame seen from the hand).
## Hand bone axes (Mixamo): +Y to the fingertips, +Z out of the palm, +X to the thumb
## side. Spinning grip: the palm sits low on the right of the grip, the fingers run
## under it (the reel stem between middle and ring finger) and curl up the left
## side, the thumb lies along the top toward the tip.
static var GRIP := _grip()


static func _grip() -> Transform3D:
	var thumb := Vector3(0, 1, 0)                          # in the rod frame
	var fingers := Vector3(-1, 0, -1).normalized()
	var palm := thumb.cross(fingers)                       # out of the palm, toward the rod
	var wrist := (-palm * 0.028 - fingers * 0.088) * AnglerStyle.HAND + Vector3(0, 0.006, 0)
	return Transform3D(Basis(thumb, fingers, palm), wrist).affine_inverse()


## The left hand on the reel knob: the knob sits in the curled fingers.
const KNOB_REACH := 0.118 * AnglerStyle.HAND     # wrist to knob along the fingers
const KNOB_PALM := 0.018 * AnglerStyle.HAND      # and out of the palm

## Resting fishing pose: where the rod hand grips (skeleton space) and the rod angle.
const BASE_GRIP := Vector3(-0.10, 1.16, 0.36)
const BASE_PITCH := deg_to_rad(28.0)
const BASE_YAW := deg_to_rad(14.0)         # tip a little across the body, to the left
const POLE_R := Vector3(-0.55, 0.85, -0.15)   # where the elbows point
const POLE_L := Vector3(0.50, 0.80, 0.05)

var weight := 0.0          # 0: the clip holds the rod; 1: fishing pose
var weight_target := 0.0
var left_weight := 0.0     # left hand on the reel
var left_target := 0.0
var rod: FishingRod
var model: AnglerModel     # the body, for its proportions
var show_rod := true
## Stowed, the rod rides across the back (handle by the right hip, tip over the left
## shoulder, reel turned outward) instead of in the hand. STOW_AT is where the grip
## sits from the upper-spine joint, in the skeleton's rest frame (the angler faces +Z,
## +X is their left).
var stowed := false
var _stow_w := 0.0
var stow_shift := Vector3.ZERO   # moved off the back by what's worn there (WornGear)
const STOW_AT := Vector3(-0.14, -0.33, -0.125)
const STOW_DIR := Vector3(0.40, 0.91, -0.02)

# rod aim (radians) and its springs
var pitch := BASE_PITCH
var yaw := BASE_YAW
var _pitch_v := 0.0
var _yaw_v := 0.0
var pitch_target := BASE_PITCH
var yaw_target := BASE_YAW
var stiffness := AIM_STIFF  # spring constant of the aim
const AIM_STIFF := 170.0    # quick, with a little overshoot...
const SNAP_STIFF := 420.0   # ...and quicker for the cast and the hookset
const AIM_ZETA := 0.56      # how much it's damped (1: no overshoot)
var lean := 0.0            # torso lean back (radians)
var lean_target := 0.0
var _lean_v := 0.0
## The legs and hips behind the rod while fishing, all springs: how far the hips sit
## back (metres, - forward) and down, and their turn away from the water (radians).
var brace := Vector3.ZERO           # x back, y down, z turn
var brace_target := Vector3.ZERO
var _brace_v := Vector3.ZERO
var twist := 0.0
var reel_rate := 0.0       # handle turns per second
var crank := 0.0
## Load on the line, 0..1, and where the line goes (skeleton space). The rod bends
## toward it; rods with less power bend more.
var line_load := 0.0
var line_to := Vector3.ZERO
var has_line := false
var softness := 1.0
var _bend := Vector3.ZERO       # current bend vector (rod frame)
var _bend_v := Vector3.ZERO
var _prev_rod_dir := Vector3.ZERO
var _rod_basis := Basis()
## carrying (walking): the rod points ahead whatever the arm does
var carry := false
var carry_dir := Vector3(0.0, 0.3, 1.0)
var _carry_q := Quaternion.IDENTITY
var _carry_w := 0.0
## mid-cast: both hands are on the rod (Mixamo's two-handed cast), so it runs from
## the left hand up through the right
var two_hands := false
var _two_w := 0.0
## seated (in the canoe): the hips and legs are held in the seated pose under the clip,
## so the cast and the fishing pose play from the seat. `sit_twist` turns the torso
## (radians, to the left) toward where the cast is aimed, since the legs cannot turn.
var sit_target := 0.0
var sit_weight := 0.0
var sit_twist := 0.0
var _sit_rot := {}              # bone index -> pose rotation of the seated lower body
var _sit_hips := Vector3.ZERO
var _sit_drop := 0.0            # how far the hips sit below the clip's (negative), this frame
var _sit_w := 0.0
var _twist := 0.0
var sit_raise := SIT_RAISE
const SIT_RAISE := 0.20         # seated, the rod is held this much higher on the body, clear of the knees
## Seated, fitted to each body (the skeleton follows the body, so a fixed hips height
## sank some anglers into the seat): the canoe's seat top is this high over
## the feet's level, and the hip joints go as far over that as this body and its trousers
## are deep (AnglerModel.sit_depth), less a little give; the ankles this high, and the feet this far out to the side,
## planted ahead so the legs reach SIT_REACH of their full length.
const SIT_TOP := 0.22
const SIT_GIVE := 0.012
const SIT_ANKLE := 0.08
const SIT_FEET_OUT := 0.15
const SIT_REACH := 0.76
## On a chair at home: the hip joints at this height instead (0: the canoe's seat), feet
## flat on the floor nearer in, and the hands resting on the thighs.
var chair_hip := 0.0
var chair_reach := CHAIR_REACH      # how far out the legs go (a low log by the fire: knees up)
const CHAIR_REACH := 0.80
const CHAIR_ANKLE := 0.127
## Portaging the canoe (Booker, 2026-12-21): the yoke rests on the shoulders behind the
## neck, both hands up on the gunwales a little ahead of it, elbows bent out to the
## sides, knees a little bent on the walk. Canoe metres (see build_canoe.py): the yoke's
## underside sits 0.02 above the gunwales once the canoe is turned over, and the half
## beam there is about 0.42. `yoke` is where the yoke's underside is this frame, in
## skeleton space, so IsoWorld can hang the canoe on the shoulders.
var portage_target := 0.0
var portage_weight := 0.0
var yoke := Vector3(0, 1.5, -0.03)
const YOKE_FROM_NECK := Vector3(0, 0.03, -0.03)
const PORTAGE_GRIP := Vector3(0.44, -0.005, 0.20)   # each hand's grip on the gunwale, from the yoke (mirrored)
const PORTAGE_ELBOW := Vector3(0.6, -0.35, -0.12)   # elbows out to the sides and a little down, from the shoulder
const PORTAGE_KNEES := 0.12                         # radians at the thigh
## paddling the canoe: both hands on the paddle, wherever it is (scripts/iso/canoe_paddle.gd)
var paddle: CanoePaddle
var paddle_target := 0.0
var paddle_weight := 0.0
var _hold_at := {"Right": 0.0, "Left": 0.0}     # how far down the shaft each hand holds
const POLE_LOWER := Vector3(0.5, -0.35, -0.45)   # the shaft arm's elbow: out, low and behind (from the shoulder, mirrored for the right)
const POLE_GRIP := Vector3(0.75, -0.45, 0.25)    # the grip arm's: out to its own side, clear of the chest it reaches across

const SHAFT_TURN := deg_to_rad(65.0)

var _bones := {}

## Chores worked out here rather than from a clip (Booker, 2026-12-14: the axe needed
## its own swing, and Mixamo's pick-up was long and stiff): "chop" swings the axe
## round at a trunk in front, "pickup" squats, reaches to the ground and stands up.
## `chore_len` seconds; the pose eases in and out of whatever the clip is doing.
var chore := ""
var chore_t := 0.0
var chore_len := 0.0
var axe: Node3D                 # the wood axe (Angler builds it); shown while chopping
var _prev_k := 0.0
signal struck(at: Vector3)      # the axe bit the trunk (skeleton space)
const CHOP_SWING := 0.95        # seconds a swing takes
const SWING_UP := 0.55          # of which the wind-up (then the strike, then a beat)
const SWING_HIT := 0.72
## The swing: from back over the right shoulder (the angler faces +Z, his right is -X)
## round and down to the trunk in front at waist height.
const WIND_DIR := Vector3(-0.8, 0.55, -0.25)
const HIT_DIR := Vector3(0.25, -0.55, 0.85)
const PICK_REACH := Vector3(-0.1, 0.22, 0.42)   # the right hand's grab, on the ground in front


## "net": the seine, slung from the right hip out over the water, then hauled in hand over
## hand (NetThrow draws it, from `net_grip`, the hands' middle in skeleton space).
const NET_WIND := 0.75          # seconds: swung back by now...
const NET_RELEASE := 1.0        # ...let go by now
const NET_HAUL := 2.2           # hauling starts
const NET_IN := 4.2             # ashore
const NET_LEN := 4.8
var net_grip := Vector3(0, 1.0, 0.3)


func _ready() -> void:
	pass


func _bone(name: String) -> int:
	if not _bones.has(name):
		_bones[name] = get_skeleton().find_bone("mixamorig_" + name)
	return _bones[name]


## Takes the seated lower body from a seated pose clip (Angler's "paddle").
func set_sit(a: Animation, sk: Skeleton3D) -> void:
	for t in a.get_track_count():
		var bone := String(a.track_get_path(t).get_concatenated_subnames())
		var i := sk.find_bone(bone)
		if i < 0:
			continue
		if a.track_get_type(t) == Animation.TYPE_POSITION_3D:
			_sit_hips = a.track_get_key_value(t, 0)
		elif a.track_get_type(t) == Animation.TYPE_ROTATION_3D and (bone.ends_with("Hips") or bone.contains("Leg") or bone.contains("Foot") or bone.contains("Toe")):
			_sit_rot[i] = a.track_get_key_value(t, 0)


## Kick the rod tip: `dir` is (toward the water, up), each -1..1; `strength` 1 is a
## sharp twitch.
func kick(dir: Vector2, strength := 1.0) -> void:
	_pitch_v += dir.y * 17.0 * strength
	# the wrist does it, but the shoulders and knees give with it
	_lean_v += (dir.y * 1.6 - dir.x * 1.8) * strength
	_brace_v += Vector3(-dir.x * 0.35, 0.45, -dir.x * 1.2) * strength
	# toward the water lowers and pushes the tip out; away sweeps it back and across
	if dir.x < 0.0:
		_yaw_v += -dir.x * 12.0 * strength
		_pitch_v += -dir.x * 6.0 * strength
	else:
		_pitch_v -= dir.x * 8.0 * strength


func _process_modification_with_delta(dt: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	dt = clampf(dt, 0.0, 0.05)
	weight = move_toward(weight, weight_target, dt / 0.22)
	left_weight = move_toward(left_weight, left_target * weight, dt / 0.2)
	# aim springs
	var steps := ceili(dt / 0.009)      # small steps, so it moves the same at any frame rate
	var h := dt / maxi(steps, 1)
	var damping := 2.0 * AIM_ZETA * sqrt(stiffness)
	for i in steps:
		_pitch_v += ((pitch_target - pitch) * stiffness - _pitch_v * damping) * h
		_yaw_v += ((yaw_target - yaw) * stiffness - _yaw_v * damping) * h
		pitch += _pitch_v * h
		yaw += _yaw_v * h
		_lean_v += ((lean_target - lean) * 150.0 - _lean_v * 16.0) * h
		lean += _lean_v * h
		_brace_v += ((brace_target - brace) * 130.0 - _brace_v * 14.0) * h
		brace += _brace_v * h
	crank += reel_rate * TAU * dt
	var w := smoothstep(0.0, 1.0, weight)

	# seated: hips and legs to the seat, torso turned toward the aim
	sit_weight = move_toward(sit_weight, sit_target, dt / 0.3)
	_sit_w = smoothstep(0.0, 1.0, sit_weight) if not _sit_rot.is_empty() else 0.0
	_sit_drop = 0.0
	_twist = lerpf(_twist, sit_twist, clampf(dt * 8.0, 0.0, 1.0))
	if _sit_w > 0.0:
		for i in _sit_rot:
			sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(_sit_rot[i], _sit_w))
		var hips := _bone("Hips")
		var at := sk.get_bone_pose_position(hips)
		sk.set_bone_pose_position(hips, at.lerp(_sit_hips, _sit_w))
		_fit_seat(sk, _sit_w)
		_sit_drop = sk.get_bone_pose_position(hips).y - at.y
		for b in ["Spine", "Spine1", "Spine2"]:
			_add_rot(sk, b, Vector3.UP, _twist * _sit_w / 3.0)
	# portaging: knees soft under the canoe's weight
	portage_weight = move_toward(portage_weight, portage_target, dt / 0.35)
	var pw := smoothstep(0.0, 1.0, portage_weight)
	if pw > 0.0:
		_squat(sk, PORTAGE_KNEES * pw)
	yoke = sk.get_bone_global_pose(_bone("Neck")).origin + YOKE_FROM_NECK
	var turn := Transform3D(Basis(Vector3.UP, _twist * _sit_w), Vector3.ZERO)
	var pole_shift := Vector3(0, _sit_drop, 0)

	# legs: the hips drop and shift against the rod, feet planted (not from a seat)
	if w > 0.0 and _sit_w < 1.0:
		_plant_feet(sk, w * (1.0 - _sit_w))

	# torso: lean back against the fish, turn the shoulders a touch to the right so
	# the left hand reaches the reel
	if w > 0.0:
		_add_rot(sk, "Spine", Vector3.RIGHT, -lean * 0.4 * w)
		_add_rot(sk, "Spine1", Vector3.RIGHT, -lean * 0.35 * w)
		_add_rot(sk, "Spine1", Vector3.UP, -(deg_to_rad(16.0) + twist) * w)
		_add_rot(sk, "Spine2", Vector3.RIGHT, -lean * 0.25 * w)

	# the rod: carried by the clip's right hand, or aimed
	var hand := sk.get_bone_global_pose(_bone("RightHand"))
	var held := hand * GRIP
	if carry:
		# pointing ahead with its top up: a spinning reel hangs under the rod, a baitcaster rides on it
		var cd := carry_dir.normalized()
		var cz := (Vector3.UP - cd * cd.y).normalized()
		var want := Basis(cd.cross(cz), cd, cz).get_rotation_quaternion()
		_carry_q = want if _carry_w <= 0.0 else _carry_q.slerp(want, clampf(dt * 10.0, 0.0, 1.0))
		_carry_w = minf(1.0, _carry_w + dt * 5.0)
	else:
		_carry_w = maxf(0.0, _carry_w - dt * 5.0)
		_carry_q = held.basis.get_rotation_quaternion()
	if _carry_w > 0.0:
		held.basis = Basis(held.basis.get_rotation_quaternion().slerp(_carry_q, _carry_w))
	_two_w = move_toward(_two_w, 1.0 if two_hands else 0.0, dt / 0.15)
	if _two_w > 0.0:
		var lh := sk.get_bone_global_pose(_bone("LeftHand")).origin
		var along := held.origin - lh
		if along.length() > 0.04:
			var d := along.normalized()
			var z := held.basis.z - d * held.basis.z.dot(d)
			if z.length() < 0.01:
				z = Vector3.UP - d * d.y
			z = z.normalized()
			var two := Basis(d.cross(z), d, z).get_rotation_quaternion()
			held.basis = Basis(held.basis.get_rotation_quaternion().slerp(two, _two_w))
	var aimed := _aimed_rod()
	var rod_xf := held.interpolate_with(aimed, w) if w > 0.0 else held
	_stow_w = move_toward(_stow_w, 1.0 if stowed else 0.0, dt / 0.28)
	if _stow_w > 0.0:
		rod_xf = rod_xf.interpolate_with(_stowed_rod(sk), smoothstep(0.0, 1.0, _stow_w))

	if w > 0.0:
		_reach(sk, "RightArm", "RightForeArm", "RightHand", rod_xf * GRIP.affine_inverse(), turn * (_chest(POLE_R) + pole_shift))
		_curl(sk, "Right", w)
		# thumb along the top of the grip, toward the tip
		_aim_bone(sk, "RightHandThumb1", (rod_xf.basis.y * 0.9 - rod_xf.basis.z * 0.3 - rod_xf.basis.x * 0.1).normalized(), w)
	if rod:
		rod.set_crank(crank)
		var lw := smoothstep(0.0, 1.0, left_weight)
		if lw > 0.0:
			var knob := rod_xf * rod.knob_position()
			var axis := rod_xf.basis * rod.handle_axis()   # out of the reel, toward the knob
			var sh := sk.get_bone_global_pose(_bone("LeftArm")).origin
			# fingers wrap the knob, thumb pointing in toward the reel
			var to := knob - sh
			var y := (to - axis * to.dot(axis)).normalized()
			y = (y + Vector3(0, -0.25, 0.35)).normalized()
			y = (y - axis * y.dot(axis)).normalized()
			var x := axis   # left hand: the thumb side is -X, so +X points out along the axis
			var z := x.cross(y)
			var target := Transform3D(Basis(x, y, z), knob - y * KNOB_REACH - z * KNOB_PALM)
			var cur := sk.get_bone_global_pose(_bone("LeftHand"))
			_reach(sk, "LeftArm", "LeftForeArm", "LeftHand", cur.interpolate_with(target, lw), turn * (_chest(POLE_L) + pole_shift))
			_curl(sk, "Left", lw)
			_aim_bone(sk, "LeftHandThumb1", (-axis * 0.7 + y * 0.5).normalized(), lw)
		rod.visible = show_rod
		rod.transform = rod_xf
		_flex(rod_xf, dt)
	var has_paddle := paddle != null and is_instance_valid(paddle)
	paddle_weight = move_toward(paddle_weight, paddle_target if has_paddle else 0.0, dt / 0.3)
	if has_paddle and paddle_weight > 0.0:
		_paddle_arms(sk, dt)
	if pw > 0.0:
		_portage_arms(sk, pw)
	if axe:
		axe.visible = chore == "chop"
	if chore != "":
		chore_t += dt
		if chore_t >= chore_len:
			chore = ""
		elif chore == "chop":
			_chop(sk)
		elif chore == "net":
			_net(sk)
		elif chore in ["fist", "shoo", "what"]:
			_gesture(sk)
		elif chore == "crank":
			_crank(sk)
		else:
			_pickup(sk)


## Both hands up on the gunwales of the turned-over canoe, thumbs forward along them,
## palms in against the hull, fingers over the top; elbows bent out to the sides.
func _portage_arms(sk: Skeleton3D, w: float) -> void:
	for hand in ["Left", "Right"]:
		var out := 1.0 if hand == "Left" else -1.0      # the angler faces +Z, his left is +X
		var grip := yoke + PORTAGE_GRIP * Vector3(out, 1, 1)
		var x := Vector3(0, 0, -out)      # thumb side forward (the left hand's thumb side is -X)
		var z := Vector3(out, 0, 0)       # back of the hand out, palm in against the hull
		var y := z.cross(x)               # fingers up over the gunwale
		var target := Transform3D(Basis(x, y, z), grip - (y * 0.085 + z * 0.03) * AnglerStyle.HAND)
		var sh := sk.get_bone_global_pose(_bone(hand + "Arm")).origin
		var cur := sk.get_bone_global_pose(_bone(hand + "Hand"))
		_reach(sk, hand + "Arm", hand + "ForeArm", hand + "Hand", cur.interpolate_with(target, w), sh + PORTAGE_ELBOW * Vector3(out, 1, 1))
		_curl(sk, hand, w)


## Seated: lifts or drops the hips so the angler sits on the seat (SIT_TOP), then
## plants both feet flat on the floor ahead, hip width apart, knees forward.
func _fit_seat(sk: Skeleton3D, w: float) -> void:
	var hips := _bone("Hips")
	var lu := sk.get_bone_global_pose(_bone("LeftUpLeg")).origin
	var ru := sk.get_bone_global_pose(_bone("RightUpLeg")).origin
	var lift := (chair_hip if chair_hip > 0.0 else SIT_TOP + (model.sit_depth() if model else 0.09) - SIT_GIVE) - (lu.y + ru.y) * 0.5
	sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) + Vector3(0, lift * w, 0))
	for side in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0      # the angler faces +Z, his left is +X
		var up := sk.get_bone_global_pose(_bone(side + "UpLeg")).origin
		var knee := sk.get_bone_global_pose(_bone(side + "Leg")).origin
		var foot := sk.get_bone_global_pose(_bone(side + "Foot"))
		var reach := (up.distance_to(knee) + knee.distance_to(foot.origin)) * (chair_reach if chair_hip > 0.0 else SIT_REACH)
		var ankle_y := CHAIR_ANKLE if chair_hip > 0.0 else SIT_ANKLE
		var drop := up.y - ankle_y
		var ahead := sqrt(maxf(reach * reach - drop * drop, 0.0))
		var ankle := Vector3(out * SIT_FEET_OUT, ankle_y, up.z + ahead)
		# the foot keeps the seated pose's tilt, turned to point down the canoe
		var toe := foot.basis.y
		var flat := Vector2(toe.x, toe.z)
		var yaw := 0.0 if flat.length() < 0.001 else angle_difference(atan2(flat.x, flat.y), out * 0.12)
		var fb := Basis(Vector3.UP, yaw) * foot.basis
		var target := Transform3D(foot.basis.slerp(fb.orthonormalized(), w), foot.origin.lerp(ankle, w))
		_reach(sk, side + "UpLeg", side + "Leg", side + "Foot", target, up + Vector3(out * 0.12, 0.8, 0.5))
	if chair_hip > 0.0:
		for side in ["Left", "Right"]:
			var out := 1.0 if side == "Left" else -1.0
			var hand := sk.get_bone_global_pose(_bone(side + "Hand"))
			var up := sk.get_bone_global_pose(_bone(side + "UpLeg")).origin
			var knee := sk.get_bone_global_pose(_bone(side + "Leg")).origin
			var on := up.lerp(knee, 0.72) + Vector3(0, 0.13, 0)
			# palm down on the thigh, fingers toward the knee
			var fingers := (knee - up).normalized()
			var over := (Vector3.UP - fingers * fingers.y).normalized()
			var hb := Basis(fingers.cross(-over) * 1.0, fingers, -over).orthonormalized()
			var rest := Transform3D(Basis(hand.basis.get_rotation_quaternion().slerp(hb.get_rotation_quaternion(), w)), hand.origin.lerp(on, w))
			var arm := sk.get_bone_global_pose(_bone(side + "Arm")).origin
			_reach(sk, side + "Arm", side + "ForeArm", side + "Hand", rest, arm + Vector3(out * 0.5, -0.3, -0.35))


## Moves the hips by `brace` and bends the legs to keep both feet where the clip has them.
func _plant_feet(sk: Skeleton3D, w: float) -> void:
	var back := clampf(brace.x, -0.2, 0.22) * w
	var down := clampf(brace.y, -0.02, 0.2) * w
	var turn := clampf(brace.z, -0.5, 0.5) * w
	if absf(back) + absf(down) + absf(turn) < 0.002:
		return
	var feet := {}
	for side in ["Left", "Right"]:
		feet[side] = sk.get_bone_global_pose(_bone(side + "Foot"))
	var hips := _bone("Hips")
	sk.set_bone_pose_rotation(hips, Quaternion(Vector3.UP, -turn) * sk.get_bone_pose_rotation(hips))
	sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) + Vector3(0, -down - absf(back) * 0.25, -back))
	for side in ["Left", "Right"]:
		var knee := sk.get_bone_global_pose(_bone(side + "Leg")).origin
		_reach(sk, side + "UpLeg", side + "Leg", side + "Foot", feet[side], knee + Vector3(0, 0, 0.6))


func start_chore(kind: String, length: float) -> void:
	chore = kind
	chore_t = 0.0
	_prev_k = 0.0
	chore_len = length


## How far into the chore the pose is (0 to 1 at the ends, easing over `edge` seconds).
func _chore_w(edge: float) -> float:
	return smoothstep(0.0, 1.0, minf(chore_t / edge, (chore_len - chore_t) / edge))


## Turns a bone by `ang` about an axis in skeleton space.
func _rot_global(sk: Skeleton3D, bone: String, axis: Vector3, ang: float) -> void:
	var i := _bone(bone)
	if i < 0 or absf(ang) < 0.00001:
		return
	var g := sk.get_bone_global_pose(i)
	var want := Basis(axis, ang) * g.basis.orthonormalized()
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(i)).basis.orthonormalized()
	sk.set_bone_pose_rotation(i, (parent.inverse() * want).get_rotation_quaternion())


## Bends both knees so the hips come down by about `bend` (radians at the thigh), feet
## flat where they stood.
func _squat(sk: Skeleton3D, bend: float) -> void:
	if bend <= 0.0001:
		return
	var up := sk.get_bone_global_pose(_bone("LeftUpLeg")).origin
	var knee := sk.get_bone_global_pose(_bone("LeftLeg")).origin
	var ankle := sk.get_bone_global_pose(_bone("LeftFoot")).origin
	var drop := (up.distance_to(knee) + knee.distance_to(ankle)) * (1.0 - cos(bend))
	var hips := _bone("Hips")
	sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) - Vector3(0, drop, 0))
	for side in ["Left", "Right"]:
		_rot_global(sk, side + "UpLeg", Vector3.RIGHT, -bend)     # knees forward
		_rot_global(sk, side + "Leg", Vector3.RIGHT, bend * 2.0)  # shins back to the feet
		_rot_global(sk, side + "Foot", Vector3.RIGHT, -bend)      # feet flat


## A hand round a shaft at `pt` running along `along` (toward the end the thumb points
## at), palm toward the shoulder: as on the canoe paddle.
func _on_shaft(sk: Skeleton3D, hand: String, pt: Vector3, along: Vector3) -> Transform3D:
	var right := hand == "Right"
	var down := -along
	var x := -down if right else down
	var sh := sk.get_bone_global_pose(_bone(hand + "Arm")).origin
	var z := pt - sh
	z = (z - along * z.dot(along))
	z = z.normalized() if z.length() > 0.001 else Vector3.FORWARD
	var y := z.cross(x)
	return Transform3D(Basis(x, y, z), pt - (y * 0.085 + z * 0.03) * AnglerStyle.HAND)


## Felling: the torso winds up to the right, both hands bring the axe round from over
## the right shoulder and down into the trunk, a beat, and again.
func _chop(sk: Skeleton3D) -> void:
	var w := _chore_w(0.25)
	var k := fmod(chore_t, CHOP_SWING) / CHOP_SWING
	var s: float   # 0 wound up .. 1 at the trunk
	if k < SWING_UP:
		s = 1.0 - smoothstep(0.0, 1.0, k / SWING_UP)
	elif k < SWING_HIT:
		var q := (k - SWING_UP) / (SWING_HIT - SWING_UP)
		s = q * q   # speeding up into the cut
	else:
		s = 1.0
	if k >= SWING_HIT and _prev_k < SWING_HIT and chore_t < chore_len - 0.2:
		struck.emit(Vector3.ZERO)   # (Angler works out where)
	_prev_k = k
	# hips and torso: turn away on the wind-up, into the cut and a little forward on the hit
	var twist := lerpf(-0.55, 0.25, s) * w
	_rot_global(sk, "Spine", Vector3.UP, twist * 0.4)
	_rot_global(sk, "Spine1", Vector3.UP, twist * 0.35)
	_rot_global(sk, "Spine2", Vector3.UP, twist * 0.25)
	_rot_global(sk, "Spine1", Vector3.RIGHT, lerpf(-0.05, 0.3, s) * w)
	_squat(sk, 0.18 * w)
	var shl := sk.get_bone_global_pose(_bone("LeftArm")).origin
	var shr := sk.get_bone_global_pose(_bone("RightArm")).origin
	var pivot := (shl + shr) * 0.5 + Vector3(0, lerpf(-0.02, -0.28, s), 0.05)
	var dir := WIND_DIR.normalized().slerp(HIT_DIR.normalized(), s)
	var n := WIND_DIR.normalized().cross(HIT_DIR.normalized()).normalized()
	var edge := n.cross(dir).normalized()      # the way the head travels: the blade leads
	# the axe: handle from the butt (left hand) out to the head
	var butt := pivot + dir * (lerpf(0.26, 0.4, s) - 0.06)
	if axe:
		var ay := dir
		var az := edge
		axe.transform = Transform3D(Basis(ay.cross(az), ay, az), butt)
		axe.visible = w > 0.05
	for hand in ["Left", "Right"]:
		var r := lerpf(0.26, 0.4, s)   # arms reach out into the cut
		var pt := pivot + dir * (r if hand == "Left" else r + 0.12)
		var target := _on_shaft(sk, hand, pt, dir)
		var cur := sk.get_bone_global_pose(_bone(hand + "Hand"))
		var sh := shl if hand == "Left" else shr
		var pole := sh + Vector3(0.45 if hand == "Left" else -0.45, -0.45, -0.25)
		_reach(sk, hand + "Arm", hand + "ForeArm", hand + "Hand", cur.interpolate_with(target, w), pole)
		_curl(sk, hand, w)


## Tossing the seine: gathered up in both hands, swung back past the right hip, slung out
## over the water, then drawn in hand over hand, leaning back on it.
func _net(sk: Skeleton3D) -> void:
	var w := _chore_w(0.3)
	var t := chore_t
	var back := smoothstep(0.1, NET_WIND, t)
	var out := smoothstep(NET_WIND, NET_RELEASE + 0.05, t)
	out *= out
	var rest := smoothstep(NET_RELEASE + 0.25, NET_HAUL - 0.2, t)
	var pull := smoothstep(NET_HAUL - 0.2, NET_HAUL + 0.2, t) * (1.0 - smoothstep(NET_IN, NET_IN + 0.3, t))
	var beat := (t - NET_HAUL) * TAU / 0.8
	var twist := lerpf(lerpf(0.0, -0.75, back), 0.35, out) * (1.0 - rest) + 0.12 * sin(beat) * pull
	for b in ["Spine", "Spine1", "Spine2"]:
		_rot_global(sk, b, Vector3.UP, twist * 0.33 * w)
	_rot_global(sk, "Spine1", Vector3.RIGHT, (0.12 * back + 0.16 * out * (1.0 - rest) - 0.2 * pull) * w)
	_squat(sk, (0.32 * back * (1.0 - out) + 0.12 + 0.2 * pull) * w)
	var shl := sk.get_bone_global_pose(_bone("LeftArm")).origin
	var shr := sk.get_bone_global_pose(_bone("RightArm")).origin
	var mid := (shl + shr) * 0.5
	var g := Vector3(0, -0.36, 0.30).lerp(Vector3(-0.36, -0.38, 0.06), back)
	g = g.lerp(Vector3(0.04, 0.02, 0.46), out).lerp(Vector3(0, -0.30, 0.34), rest)
	net_grip = mid + g
	for hand in ["Left", "Right"]:
		var s := 1.0 if hand == "Left" else -1.0
		var pt := mid + g + Vector3(s * 0.07, 0, 0)
		pt += Vector3(0, 0.05 * cos(beat) * s, 0.12 * sin(beat) * s) * pull     # one hand reaches as the other draws
		var target := _on_shaft(sk, hand, pt, Vector3.UP)
		var cur := sk.get_bone_global_pose(_bone(hand + "Hand"))
		var sh := shl if hand == "Left" else shr
		_reach(sk, hand + "Arm", hand + "ForeArm", hand + "Hand", cur.interpolate_with(target, w), sh + Vector3(0.4 * s, -0.5, -0.2))
		_curl(sk, hand, w)


## Cranking the hand auger (StoryProps.auger stands it at CRANK_AT and turns it with
## `crank_angle`): the left hand leans on the knob on top, the right winds the crank round.
const CRANK_AT := Vector3(0.0, 0.0, 0.50)   # where it stands, in skeleton space
const CRANK_TALL := 1.2         # its height there (ItemView.auger_model is a unit tall)
const CRANK_SINK := 0.26        # how far it goes down through the ice
const CRANK_TURNS := 1.5        # a second

func crank_angle() -> float:
	return chore_t * TAU * CRANK_TURNS


func crank_sink() -> float:
	return CRANK_SINK * smoothstep(0.05, 0.95, chore_t / maxf(0.01, chore_len))


func _crank(sk: Skeleton3D) -> void:
	var w := _chore_w(0.25)
	var a := crank_angle()
	var sink := crank_sink()
	_squat(sk, (0.25 + 0.5 * sink) * w)
	for b in ["Spine", "Spine1", "Spine2"]:
		_rot_global(sk, b, Vector3.RIGHT, (0.12 + 0.02 * sin(a)) * w)
		_rot_global(sk, b, Vector3.UP, 0.05 * cos(a) * w)
	_rot_global(sk, "Head", Vector3.RIGHT, 0.2 * w)
	var top := CRANK_AT + Vector3(0, CRANK_TALL * 0.97 - sink, 0)
	var knob := CRANK_AT + Vector3(cos(a) * 0.2 * CRANK_TALL, 0.79 * CRANK_TALL - sink, sin(a) * 0.2 * CRANK_TALL)
	for hand in ["Left", "Right"]:
		var s := 1.0 if hand == "Left" else -1.0
		var target := _on_shaft(sk, hand, top if hand == "Left" else knob, Vector3.UP)
		var cur := sk.get_bone_global_pose(_bone(hand + "Hand"))
		var sh := sk.get_bone_global_pose(_bone(hand + "Arm")).origin
		_reach(sk, hand + "Arm", hand + "ForeArm", hand + "Hand", cur.interpolate_with(target, w), sh + Vector3(0.5 * s, -0.4, -0.2))
		_curl(sk, hand, w)


## Angry gestures at another angler: "fist" shaken up beside the head with the other hand on
## the hip, "shoo" (an arm flung out, twice: get out of here), "what" (both arms out wide,
## palms up).
func _gesture(sk: Skeleton3D) -> void:
	var w := _chore_w(0.28)
	var beat := sin(chore_t * TAU * 3.2)
	var fling := 0.5 - 0.5 * cos(chore_t * TAU * 1.5)    # 0 at the chest, 1 flung out
	var fwd := 0.16 if chore == "fist" else 0.06 + 0.12 * fling if chore == "shoo" else 0.08
	_rot_global(sk, "Spine1", Vector3.RIGHT, fwd * w)
	_rot_global(sk, "Head", Vector3.RIGHT, (0.07 * beat if chore != "shoo" else -0.05) * w)
	for side in ["Right", "Left"]:
		var out := 1.0 if side == "Left" else -1.0      # the angler faces +Z, his left is +X
		var sh := sk.get_bone_global_pose(_bone(side + "Arm")).origin
		var at := Vector3(0.10, -0.42, 0.02)            # (from the shoulder, x outward)
		var y := Vector3(-0.55, -0.6, 0.45)             # fingers
		var palm := Vector3(-0.75, 0.1, -0.5)
		var pole := Vector3(0.9, -0.2, -0.45)
		var shut := 0.35
		if chore == "what":
			at = Vector3(0.30, -0.13 + 0.035 * beat, 0.24)
			y = Vector3(0.75, 0.15, 0.6)
			palm = Vector3(0.0, 1.0, 0.0)
			pole = Vector3(0.35, -0.8, -0.3)
			shut = 0.12
		elif side == "Right" and chore == "fist":
			at = Vector3(0.25, 0.36 + 0.05 * beat, 0.16 + 0.08 * beat)
			y = Vector3(0.0, 1.0, 0.25 + 0.35 * beat)
			palm = Vector3(-0.8, 0.0, 0.5)
			pole = Vector3(0.9, -0.5, 0.1)
			shut = 1.0
		elif side == "Right":
			at = Vector3(-0.08, -0.14, 0.24).lerp(Vector3(0.24, 0.12, 0.56), fling)
			y = Vector3(-0.6, 0.2, 0.6).lerp(Vector3(0.25, 0.1, 1.0), fling)
			palm = Vector3(-0.2, -0.4, -0.8).lerp(Vector3(0.1, -1.0, 0.1), fling)
			pole = Vector3(0.7, -0.6, -0.1)
			shut = 0.1
		var flip := Vector3(out, 1, 1)
		y = (y * flip).normalized()
		palm *= flip
		var z := (palm - y * palm.dot(y)).normalized()
		_arm(sk, side, Transform3D(Basis(y.cross(z), y, z), sh + at * flip * AnglerStyle.ARM), pole * flip, w)
		_curl(sk, side, shut * w)


## Picking something up: squat, bend over, the right hand down to it, and back up.
func _pickup(sk: Skeleton3D) -> void:
	var k := chore_t / chore_len
	var down := sin(PI * clampf(k * 1.15, 0.0, 1.0))      # lowest a little before the middle
	down = smoothstep(0.0, 1.0, down)
	_squat(sk, deg_to_rad(58.0) * down)
	for b in ["Spine", "Spine1", "Spine2"]:
		_rot_global(sk, b, Vector3.RIGHT, deg_to_rad(21.0) * down)
	_rot_global(sk, "Head", Vector3.RIGHT, deg_to_rad(12.0) * down)
	var reach := smoothstep(0.0, 1.0, clampf(sin(PI * clampf(k * 1.25 - 0.05, 0.0, 1.0)) * 1.3, 0.0, 1.0))
	if reach > 0.0:
		var sh := sk.get_bone_global_pose(_bone("RightArm")).origin
		var to := PICK_REACH
		# palm down over it, fingers forward
		var y := Vector3(0.0, -0.55, 0.85).normalized()
		var z := Vector3(0.0, -0.85, -0.55).normalized()
		var target := Transform3D(Basis(y.cross(z), y, z), to - y * 0.07 * AnglerStyle.HAND)
		var cur := sk.get_bone_global_pose(_bone("RightHand"))
		_reach(sk, "RightArm", "RightForeArm", "RightHand", cur.interpolate_with(target, reach), sh + Vector3(-0.5, -0.2, -0.1))
		_curl(sk, "Right", reach * 0.6)
	# the free hand braces on the left knee
	if down > 0.01:
		var knee := sk.get_bone_global_pose(_bone("LeftLeg")).origin
		var lsh := sk.get_bone_global_pose(_bone("LeftArm")).origin
		var ly := Vector3(0.0, -0.7, 0.7).normalized()
		var lz := Vector3(0.0, -0.7, -0.7).normalized()
		var on_knee := Transform3D(Basis(ly.cross(lz), ly, lz), knee + Vector3(0.02, 0.1, 0.02))
		var lcur := sk.get_bone_global_pose(_bone("LeftHand"))
		_reach(sk, "LeftArm", "LeftForeArm", "LeftHand", lcur.interpolate_with(on_knee, down), lsh + Vector3(0.5, -0.2, -0.2))


## Both hands on the canoe paddle: the hand on the paddle's side holds the shaft, the
## other caps the grip, and the torso leans and turns into the stroke. Changing sides,
## the hands trade places, each letting go for a moment on its way along the shaft.
func _paddle_arms(sk: Skeleton3D, dt: float) -> void:
	var w := smoothstep(0.0, 1.0, paddle_weight)
	_add_rot(sk, "Spine", Vector3.RIGHT, paddle.lean * 0.5 * w)
	_add_rot(sk, "Spine1", Vector3.RIGHT, paddle.lean * 0.5 * w)
	_add_rot(sk, "Spine1", Vector3.UP, -paddle.twist * 0.5 * w)
	_add_rot(sk, "Spine2", Vector3.UP, -paddle.twist * 0.5 * w)
	var xf: Transform3D = sk.global_transform.affine_inverse() * paddle.paddle.global_transform
	xf.basis = xf.basis.orthonormalized()
	var down := -xf.basis.y                  # along the shaft, grip to blade
	for hand in ["Right", "Left"]:
		var right: bool = hand == "Right"
		var lower: bool = (paddle.hand_side > 0.0) == right
		_hold_at[hand] = move_toward(_hold_at[hand], CanoePaddle.LOWER if lower else 0.0, dt * CanoePaddle.LOWER / 0.3)
		var d: float = _hold_at[hand]
		var k := d / CanoePaddle.LOWER
		var sh := sk.get_bone_global_pose(_bone(hand + "Arm")).origin
		# round the shaft: thumb toward the grip, the hand most of the way in line with the forearm
		var pt := xf.origin + down * d
		var ahead := pt - sh
		ahead = (ahead - down * ahead.dot(down)).normalized()
		var x := -down if right else down
		var y := ahead.cross(x).rotated(x, SHAFT_TURN)
		var z := x.cross(y)
		var on_shaft := Transform3D(Basis(x, y, z), pt - (y * 0.085 + z * 0.03) * AnglerStyle.HAND)
		# over the grip: palm down on its top, knuckles ahead and turned with the forearm
		var gy := Vector3.BACK - down * down.z
		gy = gy.normalized().slerp(ahead, 0.6)
		var on_grip := Transform3D(Basis(gy.cross(down), gy, down), xf.origin - (down * 0.035 + gy * 0.07) * AnglerStyle.HAND)
		var target := on_grip.interpolate_with(on_shaft, k)
		target.origin += (sh - target.origin).normalized() * 0.10 * sin(PI * k)
		var pole := POLE_GRIP.lerp(POLE_LOWER, k) * Vector3(-1.0 if right else 1.0, 1, 1)
		_arm(sk, hand, target, pole, w)
		_curl(sk, hand, w)


## The rod frame when it is slung on the back: carried by the upper spine, so it leans
## and turns with the torso.
func _stowed_rod(sk: Skeleton3D) -> Transform3D:
	var b := _bone("Spine2")
	var d := STOW_DIR.normalized()
	var out := Vector3(0, 0, -1)                              # away from the back
	out = (out - d * out.dot(d)).normalized()
	var z := -out if (rod == null or rod.spinning) else out   # the reel (under a spinning rod, on top of a baitcaster) faces out
	var lie := Basis(d.cross(z), d, z)
	if model == null:
		return sk.get_bone_global_pose(b) * sk.get_bone_global_rest(b).affine_inverse() * Transform3D(lie, sk.get_bone_global_rest(b).origin + STOW_AT + stow_shift)
	# (the place on the back stretches with the back; the rod doesn't)
	var joint := model.life_rest("mixamorig_Spine2")
	var on_back := model.bind_of("mixamorig_Spine2") * (joint.origin + STOW_AT + stow_shift)
	return sk.get_bone_global_pose(b) * Transform3D(joint.basis.inverse() * lie, on_back)


## A place measured in front of a life-like chest, moved to this body's shoulders and
## the length of its arms.
func _chest(at: Vector3) -> Vector3:
	return at if model == null else model.shoulders + (at - model.shoulders_life) * AnglerStyle.ARM


## The fishing rod frame from the aim angles.
func _aimed_rod() -> Transform3D:
	var d := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var up := (Vector3.UP - d * d.y).normalized()
	if up.length() < 0.1:
		up = Vector3(0, 0, -1)
	var x := d.cross(up)
	# raise the hands as the rod comes up, and bring them in toward the chest
	var rise := sin(pitch) - sin(BASE_PITCH)
	var p := _chest(BASE_GRIP + Vector3(0.02 * rise, 0.16 * rise, -0.08 * rise))
	p.z += lean * -0.25
	p.y += _sit_drop + sit_raise * _sit_w
	# seated, the whole aim swings round with the torso
	return Transform3D(Basis(Vector3.UP, _twist * _sit_w), Vector3.ZERO) * Transform3D(Basis(x, d, up), p)


## Bend: the load pulls the tip toward the line; swinging the rod about leaves the
## tip lagging behind (a springy blank), then it whips back.
func _flex(rod_xf: Transform3D, dt: float) -> void:
	var dir := rod_xf.basis.y.normalized()
	var target := Vector3.ZERO
	if has_line and line_load > 0.0:
		var to := (rod_xf.affine_inverse() * line_to).normalized()   # rod frame
		var perp := to - Vector3.UP * to.y
		if perp.length() > 0.001:
			var off := acos(clampf(to.y, -1.0, 1.0))      # angle between rod and line
			var amt := minf(off * 0.85, line_load * 1.35 * softness)
			target = Vector3.UP.cross(perp.normalized()) * amt
	# inertia: the tip trails the way the rod is swinging
	if _prev_rod_dir != Vector3.ZERO and dt > 0.0:
		var swing := _prev_rod_dir.cross(dir) / dt        # angular velocity (skeleton space)
		var local := rod_xf.basis.inverse() * swing
		local.y = 0.0
		_bend_v += -(local.limit_length(26.0)) * softness * dt * 21.0
	_prev_rod_dir = dir
	var steps := ceili(dt / 0.009)
	for i in steps:
		_bend_v += ((target - _bend) * 260.0 - _bend_v * 12.0) * (dt / steps)
		_bend += _bend_v * (dt / steps)
	if _bend.length() > 1.6:
		_bend = _bend.normalized() * 1.6
	if rod:
		rod.set_bend_vec(_bend)


## Turns a bone so it points along `dir` (skeleton space), blended by `w`.
func _aim_bone(sk: Skeleton3D, bone: String, dir: Vector3, w: float) -> void:
	var i := _bone(bone)
	if i < 0:
		return
	var g := sk.get_bone_global_pose(i)
	var q := Quaternion(g.basis.y.normalized(), dir)
	var want := Basis(q) * g.basis
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(i))
	var local := (parent.basis.orthonormalized().inverse() * want.orthonormalized()).get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(local, w))


## Adds a turn to a bone's pose (about an axis in the bone's own frame).
func _add_rot(sk: Skeleton3D, bone: String, axis: Vector3, ang: float) -> void:
	var i := _bone(bone)
	if i < 0 or absf(ang) < 0.00001:
		return
	sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * Quaternion(axis, ang))


## Closes the hand (the mitten's finger chain and the thumb) round a grip.
func _curl(sk: Skeleton3D, side: String, w: float) -> void:
	var curls := [["HandMiddle1", 0.95], ["HandMiddle2", 0.85], ["HandMiddle3", 0.55],
		["HandIndex1", 1.15], ["HandIndex2", 1.1], ["HandRing1", 1.3], ["HandRing2", 1.15], ["HandPinky1", 1.35], ["HandPinky2", 1.1]]
	for c in curls:
		var i := _bone(side + c[0])
		if i < 0:
			continue
		var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
		var want := rest * Quaternion(Vector3.RIGHT, c[1])
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(want, w))
	# thumb straight (the caller lays it along the grip or the knob)
	for b in ["HandThumb2", "HandThumb3"]:
		var t := _bone(side + b)
		if t >= 0:
			sk.set_bone_pose_rotation(t, sk.get_bone_pose_rotation(t).slerp(sk.get_bone_rest(t).basis.get_rotation_quaternion(), w))


## An arm posed from scratch, blended in by `w`: the hand on `target` (skeleton space), the
## elbow toward `pole` (from the shoulder). Unlike _reach, which keeps whatever roll the
## clip left in the arm, the elbow folds the way an elbow does and the forearm takes most
## of the hand's turn, so the wrist never wrings.
func _arm(sk: Skeleton3D, side: String, target: Transform3D, pole: Vector3, w: float) -> void:
	var u := _bone(side + "Arm")
	var l := _bone(side + "ForeArm")
	var h := _bone(side + "Hand")
	if u < 0 or l < 0 or h < 0:
		return
	var was := [sk.get_bone_pose_rotation(u), sk.get_bone_pose_rotation(l), sk.get_bone_pose_rotation(h)]
	var a := sk.get_bone_global_pose(u).origin
	var l1 := sk.get_bone_pose_position(l).length()
	var l2 := sk.get_bone_pose_position(h).length()
	var to := target.origin - a
	var d := clampf(to.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.995)
	var dir := to.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var pv := (pole - dir * pole.dot(dir)).normalized()
	var elbow := a + dir * (l1 * cos_a) + pv * (l1 * sqrt(1.0 - cos_a * cos_a))
	var wrist := a + dir * d
	# at rest (arms out, palms down) the elbow would fold forward: that side of each bone
	# faces the way it folds now
	var up_y := (elbow - a).normalized()
	var fore_y := (wrist - elbow).normalized()
	var fold := (dir - up_y * dir.dot(up_y)).normalized()
	var fold_fore := (-pv - fore_y * (-pv).dot(fore_y)).normalized()
	var ub := _faced(sk, u, up_y, fold)
	var lb := _faced(sk, l, fore_y, fold_fore)
	# how far the hand is turned about the forearm, past where it rests
	var hb := lb * sk.get_bone_rest(h).basis.orthonormalized()
	var q := (target.basis.orthonormalized() * hb.inverse()).get_rotation_quaternion()
	var turn := wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(fore_y), q.w), -PI, PI)
	lb = Basis(fore_y, turn * 0.6) * lb
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(u)).basis.orthonormalized()
	var now := [parent.inverse() * ub, ub.inverse() * lb, lb.inverse() * target.basis.orthonormalized()]
	for i in 3:
		sk.set_bone_pose_rotation([u, l, h][i], (was[i] as Quaternion).slerp((now[i] as Basis).get_rotation_quaternion(), w))


## An arm bone's frame (skeleton space) pointing along `y`, the side that faces ahead at
## rest turned to `front`.
func _faced(sk: Skeleton3D, bone: int, y: Vector3, front: Vector3) -> Basis:
	var rest := sk.get_bone_global_rest(bone).basis.orthonormalized()
	var ry := rest.y
	var rf := (Vector3.BACK - ry * ry.z).normalized()
	return Basis(y.cross(front), y, front) * Basis(ry.cross(rf), ry, rf).inverse() * rest


## Two-bone IK: upper arm, forearm and hand so the hand lands on `target` (skeleton
## space), the elbow bending toward `pole`.
func _reach(sk: Skeleton3D, upper: String, lower: String, hand: String, target: Transform3D, pole: Vector3) -> void:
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
	var t := target.origin
	var to := t - a
	var d := clampf(to.length(), 0.05, (l1 + l2) * 0.999)
	var dir := to.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var pv := pole - a
	pv = (pv - dir * pv.dot(dir))
	pv = pv.normalized() if pv.length() > 0.0001 else Vector3.DOWN
	var elbow := a + dir * (l1 * cos_a) + pv * (l1 * sqrt(1.0 - cos_a * cos_a))
	# upper arm: swing so the elbow lands there
	var q1 := Quaternion((lg.origin - a).normalized(), (elbow - a).normalized())
	var new_u := Transform3D(Basis(q1) * ug.basis, a)
	var parent_u := sk.get_bone_global_pose(sk.get_bone_parent(u))
	sk.set_bone_pose_rotation(u, (parent_u.basis.inverse() * new_u.basis).get_rotation_quaternion())
	# forearm: swing so the wrist lands on the target
	var new_l := new_u * sk.get_bone_pose(l)
	var wrist := new_l * sk.get_bone_pose(h).origin
	var q2 := Quaternion((wrist - new_l.origin).normalized(), (t - new_l.origin).normalized())
	new_l.basis = Basis(q2) * new_l.basis
	sk.set_bone_pose_rotation(l, (new_u.basis.inverse() * new_l.basis).get_rotation_quaternion())
	# hand: take the target's orientation
	sk.set_bone_pose_rotation(h, (new_l.basis.orthonormalized().inverse() * target.basis.orthonormalized()).get_rotation_quaternion())
