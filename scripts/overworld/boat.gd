class_name Boat
extends Node2D
## Top-down boat. Steer with the move stick: it turns toward the stick and
## speeds up. Values come from the design doc's jon boat row.
##
## Two kinds (a map names its own in MapData.boat_kind): the jon boat with its little
## outboard, and the canoe, which is paddled. The canoe is slower and silent, floats
## in a hand's depth of water, slips through pads and weeds, and can spin on the spot.
## Its paddle works one side at a time: `paddle_side`, `stroke` and `stroke_power` say
## what the paddler is doing, for the 3D view to act out.

## kind -> the numbers that differ. `motor` false means paddled.
const KINDS := {
	&"jon": {"name": "Jon Boat", "motor": true, "max_speed": 72.0, "accel": 55.0, "turn_rate": 2.6, "draft_m": 0.5,
		"loud_speed": 38.0, "weed_drag": 0.45, "pivot": 0.35, "half_len": 13.0, "half_beam": 5.0},
	&"canoe": {"name": "Canoe", "motor": false, "max_speed": 40.0, "accel": 30.0, "turn_rate": 2.1, "draft_m": 0.2,
		"loud_speed": 1000.0, "weed_drag": 0.7, "pivot": 0.8, "half_len": 13.0, "half_beam": 3.5},
}
## Seconds to swing the paddle across to the other side.
const SWITCH_TIME := 0.55
## Paddling straight, the paddle changes sides after this many strokes.
const STROKES_A_SIDE := 3

@export var display_name := "Jon Boat"
@export var max_speed := 72.0
@export var accel := 55.0
@export var turn_rate := 2.6
## Minimum depth in meters the hull needs. A jon boat goes almost anywhere.
@export var draft_m := 0.5
## Speed above which the outboard is loud enough to spook shallow fish.
@export var loud_speed := 38.0

## How much speed is left in weeds and lily pads (a prop fouls; a canoe slides over).
@export var weed_drag := 0.45
## Share of the turn rate left at a standstill.
@export var pivot := 0.35
## Hull size for the shore check, px from the middle.
@export var half_len := 13.0
@export var half_beam := 5.0

var kind: StringName = &"jon"
## On land, turned over (where it was left or found), or up on the angler's shoulders
## (a portage: the 3D view draws it overhead). Neither can be boarded.
var ashore := false
var carried := false
## An outboard (or, later, a trolling motor on the canoe). Without one it is paddled.
var motor := true
## Paddling: the side the blade is on (+1 starboard, -1 port), where the stroke is
## (0 the catch, to 0.5 the pull, then the blade swings forward again), which way it
## pushes (+1 ahead, -1 backing), how hard (0..1), and 1 -> 0 while changing sides.
var paddle_side := 1.0
var stroke := 0.0
var stroke_dir := 1.0
var stroke_power := 0.0
var switching := 0.0
var _strokes := 0

var map: LakeMap
var heading := -PI / 2.0
var speed := 0.0
var sprite: Sprite2D
var _wake: Array = []   # [pos, age]


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = load("res://assets/art/jon_boat.png")
	sprite.visible = motor       # the canoe is drawn in _draw
	add_child(sprite)
	sprite.rotation = heading


## Makes this a boat of `k` (a key of KINDS). Call before it enters the tree.
func setup(k: StringName) -> void:
	if not KINDS.has(k):
		k = &"jon"
	kind = k
	var d: Dictionary = KINDS[k]
	display_name = d.name
	motor = d.motor
	for key in ["max_speed", "accel", "turn_rate", "draft_m", "loud_speed", "weed_drag", "pivot", "half_len", "half_beam"]:
		set(key, d[key])
	if sprite:
		sprite.visible = motor


## One frame of paddling. `throttle` and `turn` are -1..1. Returns how much of the
## asked speed this moment of the stroke gives: a surge on the pull, a glide while the
## blade swings forward, little while the paddle changes sides.
func _paddle(dt: float, throttle: float, turn: float) -> float:
	var effort := clampf(maxf(absf(throttle), absf(turn) * 0.7), 0.0, 1.0)
	stroke_power = move_toward(stroke_power, effort, dt * 3.0)
	if switching > 0.0:
		switching = maxf(0.0, switching - dt / SWITCH_TIME)
		return 0.6
	if effort < 0.05:
		return 1.0
	stroke_dir = -1.0 if throttle < -0.2 else 1.0
	# to turn, paddle on the outside of the turn
	var want := -signf(turn) if absf(turn) > 0.3 else paddle_side
	if want != paddle_side and (stroke > 0.5 or stroke < 0.04):   # only with the blade out of the water
		_switch(want)
		return 0.6
	stroke += lerpf(0.55, 0.95, effort) * dt
	if stroke >= 1.0:
		stroke -= 1.0
		_strokes += 1
		if absf(turn) <= 0.3 and _strokes >= STROKES_A_SIDE:
			_switch(-paddle_side)
	return 1.25 if stroke < 0.5 else 0.75


func _switch(side: float) -> void:
	paddle_side = side
	switching = 1.0
	stroke = 0.0
	_strokes = 0


func drive(dt: float, input: Vector2) -> void:
	var cover_mult := 1.0
	var cv := map.cover_at_tile(LakeMap.to_tile(position))
	if cv == "weeds" or cv == "lily":
		cover_mult = weed_drag
	if input.length() > 0.2:
		var off := angle_difference(heading, input.angle())
		heading = rotate_toward(heading, input.angle(), turn_rate * dt)
		var facing_match := clampf(Vector2.from_angle(heading).dot(input.normalized()), 0.2, 1.0)
		var surge := 1.0 if motor else _paddle(dt, minf(1.0, input.length()), clampf(off * 2.0, -1.0, 1.0))
		speed = move_toward(speed, max_speed * minf(1.0, input.length()) * cover_mult * facing_match * surge, accel * dt)
	else:
		if not motor:
			_paddle(dt, 0.0, 0.0)
		speed = move_toward(speed, 0.0, accel * 0.9 * dt)
	_move(dt)


## Tank controls (how the player drives): stick up / W is throttle forward, down is
## reverse (slower), left and right turn the bow. Turning is slower when stopped.
func drive_tank(dt: float, input: Vector2) -> void:
	var cover_mult := 1.0
	var cv := map.cover_at_tile(LakeMap.to_tile(position))
	if cv == "weeds" or cv == "lily":
		cover_mult = weed_drag
	var throttle := -input.y if absf(input.y) > 0.2 else 0.0
	var turn := input.x if absf(input.x) > 0.2 else 0.0
	var moving := clampf(absf(speed) / (max_speed * 0.3), pivot, 1.0)
	heading = wrapf(heading + turn * turn_rate * moving * dt * (1.0 if speed >= 0.0 else -1.0), -PI, PI)
	var target := max_speed * throttle * cover_mult
	if throttle < 0.0:
		target *= 0.4
	if not motor:
		target *= _paddle(dt, throttle, turn)
	var rate := accel if absf(target) > absf(speed) else accel * 0.9
	speed = move_toward(speed, target, rate * dt)
	_move(dt)


func coast(dt: float) -> void:
	if not motor:
		_paddle(dt, 0.0, 0.0)
	speed = move_toward(speed, 0.0, accel * 0.9 * dt)
	_move(dt)


func _move(dt: float) -> void:
	var dir := Vector2.from_angle(heading)
	var next := position + dir * speed * dt
	if _hull_ok(next):
		position = next
	elif not _slide(dir, dt):
		speed = 0.0
	sprite.rotation = heading
	if absf(speed) > loud_speed:
		GameState.add_noise(position)
	if absf(speed) > 12.0 and (_wake.is_empty() or Vector2(_wake[-1][0]).distance_to(position) > 6.0):
		_wake.append([position - dir * 14.0, 0.0])
	for w in _wake:
		w[1] += dt
	while not _wake.is_empty() and _wake[0][1] > 1.2:
		_wake.pop_front()
	queue_redraw()


func _hull_ok(p: Vector2, h: float = INF) -> bool:
	var dir := Vector2.from_angle(heading if h == INF else h)
	for off in [dir * half_len, -dir * half_len, Vector2.ZERO, dir.orthogonal() * half_beam, -dir.orthogonal() * half_beam]:
		var t := LakeMap.to_tile(p + off)
		if not map.is_water(t) or map.depth_at_tile(t) < draft_m:
			return false
		if HomeBase.jam_blocks((p + off) / LakeMap.TILE):
			return false   # (the culvert jam)
	return true


## Blocked head-on: glance off along the shore instead of stopping dead, and if the
## hull is already wedged (bow over a bar after a turn), let it wriggle free.
func _slide(dir: Vector2, dt: float) -> bool:
	var step := maxf(speed, 8.0) * dt * 0.6
	for a in [0.45, -0.45, 0.9, -0.9]:
		# swing the bow off the snag and glance along it
		var h: float = heading + a
		var alt := position + Vector2.from_angle(h) * step
		if _hull_ok(alt, h):
			heading = rotate_toward(heading, h, minf(2.5, turn_rate * 0.95) * dt)   # never faster than the helm can answer
			position = alt
			return true
	if _hull_ok(position):
		return false
	var next := position + dir * speed * dt
	if map.is_water(LakeMap.to_tile(next)) and not HomeBase.jam_blocks(next / LakeMap.TILE):
		position = next
		return true
	# wedged with the middle of the hull hard against the bank: ease along it
	var mv := dir * maxf(speed, 8.0) * dt
	for along in [Vector2(mv.x, 0.0), Vector2(0.0, mv.y)]:
		if along != Vector2.ZERO and map.is_water(LakeMap.to_tile(position + along)) and not HomeBase.jam_blocks((position + along) / LakeMap.TILE):
			position += along
			return true
	return false


func is_loud() -> bool:
	return absf(speed) > loud_speed


func _draw() -> void:
	if not motor:
		# the canoe from above: green hull, tan inside, two seats
		draw_set_transform(Vector2.ZERO, heading)
		draw_colored_polygon(PackedVector2Array([Vector2(-15, 0), Vector2(-9, -4), Vector2(9, -4), Vector2(15, 0), Vector2(9, 4), Vector2(-9, 4)]), Color("27503b"))
		draw_colored_polygon(PackedVector2Array([Vector2(-12, 0), Vector2(-8, -3), Vector2(8, -3), Vector2(12, 0), Vector2(8, 3), Vector2(-8, 3)]), Color("b5a378"))
		draw_rect(Rect2(-10, -3, 2, 6), Color("a8804d"))
		draw_rect(Rect2(7, -3, 2, 6), Color("a8804d"))
		draw_set_transform(Vector2.ZERO, 0.0)
	for w in _wake:
		var age: float = w[1]
		var local: Vector2 = to_local(w[0])
		var r := 2.0 + age * 6.0
		draw_arc(local, r, 0, TAU, 10, Color(1, 1, 1, 0.35 * (1.0 - age / 1.2)), 1.0)
