class_name Truck
extends Node2D
## The old truck on the map (story mode, once Joe's fixed it), with you at the wheel.
## Tank controls like the boat (stick up / W is the gas, down brakes and then backs up,
## left and right steer) but it drives like a truck, not a boat: it has to roll to turn
## (no spinning on the spot), the wheel takes a moment to come round, it builds speed
## slowly and coasts when you let off, the brakes bite hard, and it's only quick on the
## road (dirt is slower, grass slower still, a bog barely moves). Woods, water and
## buildings stop it with a jolt. Rolling off the edge of the map along a road calls
## `off_edge` (main.gd decides where that road goes). Map px; heading 0 is +X.

const MAX_SPEED := 125.0      # px/s on the road (walking is 30, jogging 54, the jon boat 72)
const ACCEL := 34.0           # a tired four-cylinder: about 4 s to top speed
const BRAKE := 150.0
const COAST := 16.0           # rolling to a stop off the gas (more off the road)
const REVERSE_MAX := 40.0       # (backing up for a three-point turn shouldn't crawl)
const TURN_RADIUS := 24.0     # px: how tight it turns at a crawl (1.5 tiles: a three-point turn on a road; Booker 12-21: 48 needed a ten-point turn)
const STEER_RATE := 3.0       # how fast the wheel comes round (per second, -1..1)
const MAX_YAW := 2.2          # rad/s turning at low speed; much less at speed (it swings wide)
const HALF_LEN := 15.0        # footprint, px from the middle (the model is about 2 tiles long)
const HALF_W := 6.0
## Share of top speed by ground under the truck.
const GROUND := {"road": 1.0, "dirt": 0.7, "grass": 0.45, "bog": 0.25}
## Drawn paths wide enough to drive (foot trails and deer paths aren't).
const WIDE_PATHS := ["road", "dirt", "gravel"]

var map: LakeMap
var heading := 0.0
var speed := 0.0
var steer := 0.0        # where the wheel is, -1..1
var accel_now := 0.0    # px/s² this frame (the 3D body pitches with it)
var bump := 0.0         # 1 on a hard hit, fading (the 3D body jolts)
var ground := "road"
## A wet road (rain on the drive): less grip, the brakes and the wheel bite less.
var grip := 1.0
## A blown tire (the drive's flat): crawls, and pulls to the right until the spare's on.
var flat := false
## Called with "north", "east", "south" or "west" when the truck rolls off the map on a road.
var off_edge: Callable


## One frame at the wheel. `throttle` and `turn` are -1..1 (up is gas, right is right).
func drive(dt: float, throttle: float, turn: float) -> void:
	throttle = throttle if absf(throttle) > 0.2 else 0.0
	turn = turn if absf(turn) > 0.2 else 0.0
	steer = move_toward(steer, turn, STEER_RATE * dt * (1.5 if turn == 0.0 else 1.0))   # (it self-centers a bit quicker)
	ground = ground_at(position)
	var g: float = GROUND[ground]
	var top := MAX_SPEED * g * (Story.FLAT_SPEED if flat else 1.0)
	var before := speed
	if throttle > 0.0:
		if speed < -1.0:
			speed = move_toward(speed, 0.0, BRAKE * grip * dt)
		elif speed < top * throttle:
			speed = move_toward(speed, top * throttle, ACCEL * lerpf(0.6, 1.0, g) * dt)
		else:
			speed = move_toward(speed, top * throttle, (COAST + 60.0 * (1.0 - g)) * dt)   # (off the road you lose it)
	elif throttle < 0.0:
		if speed > 1.0:
			speed = move_toward(speed, 0.0, BRAKE * grip * -throttle * dt)
		else:
			speed = move_toward(speed, REVERSE_MAX * throttle, ACCEL * 0.8 * dt)
	else:
		speed = move_toward(speed, 0.0, (COAST + 50.0 * (1.0 - g)) * dt)
	accel_now = (speed - before) / maxf(dt, 0.0001)
	var cap := lerpf(MAX_YAW, MAX_YAW * 0.45, clampf(absf(speed) / MAX_SPEED, 0.0, 1.0)) * lerpf(0.75, 1.0, grip)
	var yaw := clampf(speed / TURN_RADIUS * (steer + (0.18 if flat else 0.0)), -cap, cap)
	_move(dt, yaw)
	bump = move_toward(bump, 0.0, dt * 2.5)


## Nobody's pressing anything (a menu's open, or you're getting out): it rolls to a stop.
func coast(dt: float) -> void:
	drive(dt, 0.0, 0.0)


## Braking to a stop (Square at speed: you get out once it's stopped).
func brake(dt: float) -> void:
	speed = move_toward(speed, 0.0, BRAKE * dt)
	_move(dt, clampf(speed / TURN_RADIUS * steer, -MAX_YAW, MAX_YAW))


func _move(dt: float, yaw: float) -> void:
	var h := wrapf(heading + yaw * dt, -PI, PI)
	var next := position + Vector2.from_angle(h) * speed * dt
	var edge := _edge_of(next + Vector2.from_angle(h) * (HALF_LEN + HALF_W + 6.0) * signf(speed))   # (before a corner snags on the edge)
	if edge != "" and on_road(position):
		heading = h
		if off_edge.is_valid():
			off_edge.call(edge)
		return
	if fits(next, h):
		position = next
		heading = h
	elif yaw != 0.0 and fits(position, h):
		heading = h
		_hit(0.4)
	else:
		_hit(1.0)


func _hit(k: float) -> void:
	if absf(speed) > 15.0:
		bump = maxf(bump, k * clampf(absf(speed) / MAX_SPEED + 0.3, 0.3, 1.0))
	speed = -speed * 0.15   # (a little bounce back off whatever it hit)


## Which edge of the map a point is past ("" while on the map).
func _edge_of(p: Vector2) -> String:
	var t := p / LakeMap.TILE
	if t.y < 0.0:
		return "north"
	if t.y >= map.height:
		return "south"
	if t.x < 0.0:
		return "west"
	if t.x >= map.width:
		return "east"
	return ""


## Does the whole truck fit here (map px, heading)?
func fits(p: Vector2, h: float) -> bool:
	var d := Vector2.from_angle(h)
	var s := d.orthogonal()
	for off in [Vector2.ZERO, d * HALF_LEN, -d * HALF_LEN, d * HALF_LEN + s * HALF_W, d * HALF_LEN - s * HALF_W,
			-d * HALF_LEN + s * HALF_W, -d * HALF_LEN - s * HALF_W]:
		if not drivable(p + off):
			return false
	return true


## Can a wheel go here? Roads (and the road over the culvert and the dam), dirt tracks,
## open ground. Not water, buildings, woods or cedar swamp.
func drivable(p: Vector2) -> bool:
	var t := LakeMap.to_tile(p)
	if not map.in_bounds(t):
		return false
	var pa := map.path_at(p / LakeMap.TILE)
	if pa == LakeMap.ON_ROAD:
		return true
	var c := map.char_at(t)
	if map.is_water(t) or LakeMap.BLOCKING.contains(c):
		return false
	if pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)):
		return true
	return not "TC".contains(c)


func on_road(p: Vector2) -> bool:
	var pa := map.path_at(p / LakeMap.TILE, 0.4)
	return pa == LakeMap.ON_ROAD or (pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)))


## What's under the wheels: "road", "dirt", "grass" or "bog".
func ground_at(p: Vector2) -> String:
	var pa := map.path_at(p / LakeMap.TILE, 0.3)
	var c := map.char_at(LakeMap.to_tile(p))
	if pa == LakeMap.ON_ROAD or c == "=" or c == "Z":
		return "road"
	if pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)):
		return "dirt"
	if c == "M":
		return "bog"
	return "grass"


## Where you climb out: the driver's door (left), else the other side, else behind.
func door_spot() -> Vector2:
	var d := Vector2.from_angle(heading)
	for off in [d.orthogonal() * (HALF_W + 7.0), d.orthogonal() * -(HALF_W + 7.0),   # (orthogonal() is the left side)
			 -d * (HALF_LEN + 7.0), d * (HALF_LEN + 7.0)]:
		if map.is_walkable_at(position + off):
			return position + off
	return position
