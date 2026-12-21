class_name CartProps
extends Node3D
## The hand cart out in the world (story mode, once you've bought it from Bruce): parked
## where you left it on whichever lake that was, or pushed ahead of the angler with
## whatever's in it (the wrapped barrel, a truck part, logs that won't fit in the pack).
## While it's pushed it swings round after you rather than snapping to your facing, the
## wheels roll with the ground covered, the bed tips up on the axle, and CartPose puts
## the angler's hands on the grip. In the truck it rides in its own slot (TruckProps
## draws that). Story has where it is (cart_map / cart_spot / cart_yaw / cart_held).

var w: IsoWorld
var cart: HandCart
var _key := "?"            # what's in the bed now (rebuilt when that changes)
var _yaw := 0.0            # the cart's heading (map angle), eased while pushed
var _last := Vector3.INF   # where it was last frame (for the wheels)
var _pose: CartPose
var _effort := 0.0


func build(world: IsoWorld) -> void:
	w = world


func _process(dt: float) -> void:
	if w == null or w.ow == null:
		return
	var p = w.ow.player
	var pushing: bool = p.pushing_cart()
	if not (pushing or Story.cart_here()):
		if cart:
			cart.queue_free()
			cart = null
			_key = "?"
		_set_pose(false, dt)
		return
	if cart == null:
		cart = HandCart.new()
		add_child(cart)
		_yaw = Story.cart_yaw
		_last = Vector3.INF
		if Angler.CRISP:
			w._occlude(cart)
	var key := _load_key(p)
	if key != _key:
		_key = key
		cart.set_load(_load_node(key))
	if pushing and w.player_model:
		_yaw = lerp_angle(_yaw, p.facing.angle(), clampf(dt * 6.0, 0.0, 1.0))
		var pm := w.player_model.position
		_place(Vector2(pm.x, pm.z) + Vector2.from_angle(_yaw) * HandCart.REACH, _yaw)
	else:
		_yaw = Story.cart_yaw
		_place(Story.cart_spot, _yaw)
	cart.held = move_toward(cart.held, 1.0 if pushing else 0.0, dt * 4.0)
	# the wheels: whatever it moved along its own heading
	if _last != Vector3.INF:
		var moved := cart.position - _last
		var fwd := Vector3(cos(_yaw), 0, sin(_yaw))
		cart.roll(moved.dot(fwd) if moved.length() < 1.0 else 0.0)
		_effort = move_toward(_effort, clampf(moved.length() / maxf(dt, 0.001) / 0.5, 0.0, 1.0), dt * 3.0)
	_last = cart.position
	_set_pose(pushing, dt)


func _place(at: Vector2, yaw: float) -> void:
	if at == Vector2.INF:
		return
	cart.position = Vector3(at.x, w.ground_h(at.x, at.y), at.y)
	cart.rotation.y = -yaw


## Hands on the grip while pushing (CartPose on the angler's skeleton, added once).
func _set_pose(on: bool, _dt: float) -> void:
	if w.player_model == null or w.player_model.skeleton == null:
		return
	var sk: Skeleton3D = w.player_model.skeleton
	if _pose == null or not is_instance_valid(_pose) or _pose.get_parent() != sk:
		if not on:
			return
		_pose = CartPose.new()
		_pose.name = "CartPose"
		sk.add_child(_pose)   # (after AnglerPose: it works on top of the rod and the clips)
	_pose.target = 1.0 if on else 0.0
	_pose.effort = _effort
	if on and cart:
		var inv := sk.global_transform.affine_inverse()
		var a := inv * cart.grip_l.global_position
		var b := inv * cart.grip_r.global_position
		# (the angler's left is +X in the skeleton: whichever end of the grip is there)
		_pose.grip_l = a if a.x > b.x else b
		_pose.grip_r = b if a.x > b.x else a


func _load_key(p) -> String:
	if not p.pushing_cart():
		return ""
	if Story.barrel == "carried":
		return "barrel"
	if Story.cart_part != "":
		return "part:" + Story.cart_part
	var n := HomeBase.cart_logs()
	if n > 0:
		return "logs:%d" % mini(n, HomeBase.CART_LOGS)
	return ""


func _load_node(key: String) -> Node3D:
	if key == "barrel":
		return StoryProps.make_barrel(true)
	if key.begins_with("part:"):
		return TruckProps.part_model(key.substr(5))
	if key.begins_with("logs:"):
		# (logs lengthwise in the bed: the load is built for a floor 0.14 up, crosswise)
		var holder := Node3D.new()
		var logs := TruckProps.log_load(int(key.substr(5)))
		logs.position = Vector3(0, -0.14, 0)
		logs.rotation.y = PI / 2.0
		holder.add_child(logs)
		return holder
	return null
