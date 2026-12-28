class_name EatPose
extends SkeletonModifier3D
## Something to eat or drink in the left hand (the rod stays in the right, or on the back):
## runs after AnglerPose, over whatever the clip is doing, so you can walk, stand or sit by
## the fire with it. Camp.held is what it is; Camp says when it's time for a bite (start),
## and the bite counts (Camp.bite) as it reaches the mouth.
##
## Whoever owns the angler sets `free` every frame: whether the left hand is free to hold it.
## Space: the skeleton's own (metres, the angler faces +Z, +X is their left).

const UP := 0.55               # seconds up to the mouth...
const AT_BITE := 0.35          # ...there for a bite
const AT_SIP := 0.75           # ...or a sip
const DOWN := 0.6
## Carried: the grip, from the left shoulder.
const CARRY := Vector3(-0.045, -0.255, 0.255)

var free := false
var angler: Angler
var pose: AnglerPose
var food: HeldFood
var weight := 0.0              # the hand's hold: 0 the clip has the arm, 1 it's carrying
var _t := -1.0                 # into a bite (-1: just carrying)
var _bitten := false
var _drink := false
var _swallow := 0.0            # the head comes down and the jaw works after a bite
var _full := 1.0               # how much is left, eased (a cup tips further)


static func on(a: Angler) -> EatPose:
	var e := EatPose.new()
	e.name = "EatPose"
	e.angler = a
	e.pose = a.pose
	a.skeleton.add_child(e)
	Camp.held_changed.connect(e._refresh)
	e._refresh()
	return e


## Camp's eater is whichever angler is on screen with a hand for it.
func can_eat() -> bool:
	return free and food != null and is_visible_in_tree_3d()


func is_visible_in_tree_3d() -> bool:
	return is_inside_tree() and angler.is_visible_in_tree()


## Up to the mouth. False if it's still seeing to the last one.
func start() -> bool:
	if _t >= 0.0 or weight < 0.6:
		return false
	_t = 0.0
	_bitten = false
	return true


func _refresh() -> void:
	if Camp.is_holding() and food != null and food.get_meta("of", {}) == _what():
		_full = _left()          # (another of the same)
		food.set_left(_full)
		return
	if not Camp.is_holding() and food != null and _t >= 0.0:
		return   # (the last bite: the hand comes down first)
	if food:
		food.queue_free()
		food = null
	_t = -1.0
	if not Camp.is_holding():
		return
	food = HeldFood.make(Camp.held)
	food.set_meta("of", _what())
	food.visible = false
	_drink = Camp.held_food().drink or food.tipped
	_full = _left()
	food.set_left(_full)
	angler.skeleton.add_child(food)
	angler._set_layer(food)
	weight = 0.0


func _what() -> Array:
	return [Camp.held.get("id", ""), Camp.held.get("species", ""), Camp.held.get("mug", false)]


func _left() -> float:
	return float(Camp.held.get("left", 0)) / maxf(1.0, float(Camp.held.get("of", 1)))


func _process(dt: float) -> void:
	if can_eat():
		Camp.eater = self
	elif Camp.eater == self:
		Camp.eater = null
	if food == null:
		weight = move_toward(weight, 0.0, dt / 0.35)
		return
	weight = move_toward(weight, 1.0 if free else 0.0, dt / 0.35)
	_swallow = maxf(0.0, _swallow - dt)
	_full = move_toward(_full, _left(), dt * 0.5)
	if _t >= 0.0:
		if not free:
			_t = -1.0            # (hands wanted for something else: the bite waits)
		else:
			_t += dt
			var hold := AT_SIP if _drink else AT_BITE
			if not _bitten and _t >= UP + hold * 0.4:
				_bitten = true
				_swallow = 1.5 if not _drink else 0.5
				Camp.bite()
				if food == null:
					return
				if not food.tipped:
					food.set_left(_left())
			if _t >= UP + hold + DOWN:
				_t = -1.0
	food.visible = weight > 0.25 and (Camp.is_holding() or food.tipped)
	if not Camp.is_holding() and _t < 0.0:
		_refresh()


func _process_modification_with_delta(_dt: float) -> void:
	var sk := get_skeleton()
	if sk == null or food == null or weight <= 0.0:
		return
	var w := smoothstep(0.0, 1.0, weight)
	var hold := AT_SIP if _drink else AT_BITE
	var k := 0.0               # 0 carried .. 1 at the mouth
	if _t >= 0.0:
		k = smoothstep(0.0, UP, _t) * (1.0 - smoothstep(UP + hold, UP + hold + DOWN, _t))
	# the head meets it: down to a bite, back for a sip
	if _drink:
		var back := smoothstep(0.75, 1.0, k)
		pose._rot_global(sk, "Neck", Vector3.RIGHT, -0.08 * back * w)
		pose._rot_global(sk, "Head", Vector3.RIGHT, (-0.10 - 0.16 * (1.0 - _full)) * back * w)
	else:
		pose._rot_global(sk, "Neck", Vector3.RIGHT, 0.07 * k * w)
		var chew := sin(_swallow * TAU * 2.2) * 0.022 * smoothstep(0.0, 0.3, _swallow) if _bitten else 0.0
		pose._rot_global(sk, "Head", Vector3.RIGHT, (0.07 * k + chew) * w)
	var head := sk.get_bone_global_pose(pose._bone("Head"))
	var rest := sk.get_bone_global_rest(pose._bone("Head")).basis.orthonormalized()
	var turned := head.basis.orthonormalized() * rest.inverse()     # how the head's turned from facing ahead
	var mouth := head.origin + turned * (MOUTH * AnglerStyle.SIZE)
	var sh := sk.get_bone_global_pose(pose._bone("LeftArm")).origin
	# which way its top points: up when it's carried, tipped to the mouth
	var tip := (0.55 + 0.75 * (1.0 - _full)) * smoothstep(0.7, 1.0, k) if food.tipped else 0.6 * k
	var up := Vector3(0, cos(tip), -sin(tip)) if food.tipped else Vector3(-0.12 * k, cos(tip), -sin(tip)).normalized()
	var top := food.top()
	var rim := Vector3(0, 0, -food.thick) if food.tipped else Vector3.ZERO    # (a cup's near rim is what meets the lips)
	var fingers := Vector3(-0.62, 0.0, 0.78).lerp(Vector3(-0.95, 0.0, 0.1), k)
	fingers = (fingers - up * fingers.dot(up)).normalized()
	var x := -up                                   # the left hand's thumb side is -X
	var palm := x.cross(fingers)
	# the food's own frame: its front the way the angler faces
	var fx := (Vector3.RIGHT - up * up.x).normalized()
	var turn := Basis(fx, up, fx.cross(up))
	var at_grip := sh + CARRY
	at_grip = at_grip.lerp(mouth - turn * (Vector3(0, top - food.grip, 0) + rim), k)
	at_grip += Vector3(0.05, -0.02, 0.05) * sin(PI * k) * 0.6          # (out round the chest on the way up)
	food.transform = Transform3D(turn, at_grip - up * food.grip)
	var r := food.thick
	var wrist := at_grip - (fingers * 0.088 + palm * 0.022) * AnglerStyle.HAND - palm * r
	pose._arm(sk, "Left", Transform3D(Basis(x, fingers, palm), wrist), Vector3(0.5, -0.8, -0.2), w)
	pose._curl(sk, "Left", w * clampf(1.0 - (r - 0.012) * 9.0, 0.5, 1.0))
	if w < 1.0:            # (picked up and put away in the hand as the arm comes round)
		var hand := sk.get_bone_global_pose(pose._bone("LeftHand"))
		var held := Transform3D(Basis(x, fingers, palm), wrist).affine_inverse() * food.transform
		food.transform = Transform3D(hand.basis.orthonormalized(), hand.origin) * held


## The mouth, from the head joint of someone facing ahead.
const MOUTH := Vector3(0.0, 0.043, 0.135)
