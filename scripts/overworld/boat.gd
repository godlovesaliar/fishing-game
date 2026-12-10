class_name Boat
extends Node2D
## Top-down boat. Steer with the move stick: it turns toward the stick and
## speeds up. Values come from the design doc's jon boat row.

@export var display_name := "Jon Boat"
@export var max_speed := 72.0
@export var accel := 55.0
@export var turn_rate := 2.6
## Minimum depth in meters the hull needs. A jon boat goes almost anywhere.
@export var draft_m := 0.5
## Speed above which the outboard is loud enough to spook shallow fish.
@export var loud_speed := 38.0

var map: LakeMap
var heading := -PI / 2.0
var speed := 0.0
var sprite: Sprite2D
var _wake: Array = []   # [pos, age]


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = load("res://assets/art/jon_boat.png")
	add_child(sprite)
	sprite.rotation = heading


func drive(dt: float, input: Vector2) -> void:
	var cover_mult := 1.0
	var cv := map.cover_at_tile(LakeMap.to_tile(position))
	if cv == "weeds" or cv == "lily":
		cover_mult = 0.45
	if input.length() > 0.2:
		heading = rotate_toward(heading, input.angle(), turn_rate * dt)
		var facing_match := clampf(Vector2.from_angle(heading).dot(input.normalized()), 0.2, 1.0)
		speed = move_toward(speed, max_speed * minf(1.0, input.length()) * cover_mult * facing_match, accel * dt)
	else:
		speed = move_toward(speed, 0.0, accel * 0.9 * dt)
	_move(dt)


func coast(dt: float) -> void:
	speed = move_toward(speed, 0.0, accel * 0.9 * dt)
	_move(dt)


func _move(dt: float) -> void:
	var dir := Vector2.from_angle(heading)
	var next := position + dir * speed * dt
	if _hull_ok(next):
		position = next
	else:
		speed = 0.0
	sprite.rotation = heading
	if speed > loud_speed:
		GameState.add_noise(position)
	if speed > 12.0 and (_wake.is_empty() or Vector2(_wake[-1][0]).distance_to(position) > 6.0):
		_wake.append([position - dir * 14.0, 0.0])
	for w in _wake:
		w[1] += dt
	while not _wake.is_empty() and _wake[0][1] > 1.2:
		_wake.pop_front()
	queue_redraw()


func _hull_ok(p: Vector2) -> bool:
	var dir := Vector2.from_angle(heading)
	for off in [dir * 13.0, -dir * 13.0, Vector2.ZERO, dir.orthogonal() * 5.0, -dir.orthogonal() * 5.0]:
		var t := LakeMap.to_tile(p + off)
		if not map.is_water(t) or map.depth_at_tile(t) < draft_m:
			return false
	return true


func is_loud() -> bool:
	return speed > loud_speed


func _draw() -> void:
	for w in _wake:
		var age: float = w[1]
		var local: Vector2 = to_local(w[0])
		var r := 2.0 + age * 6.0
		draw_arc(local, r, 0, TAU, 10, Color(1, 1, 1, 0.35 * (1.0 - age / 1.2)), 1.0)
