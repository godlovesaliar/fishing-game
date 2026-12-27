class_name Truck
extends Node2D
## The old truck on the map (story mode, once Joe's fixed it), with you at the wheel.
## Tank controls like the boat (stick up / W is the gas, down brakes and then backs up,
## left and right steer) but it drives like a truck, not a boat: it has to roll to turn
## (no spinning on the spot), the wheel takes a moment to come round, it builds speed
## slowly and coasts when you let off, the brakes bite hard, and it's only quick on the
## road (dirt is slower, grass slower still, a bog or the shallows barely move). Tree
## trunks, stumps, buildings and water more than most of the way up the tires stop it with
## a jolt. Rolling off the edge of the map along a road calls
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
const REACH := 16.0           # how close to its side (or the trailer's) you have to be to use it
## The tires, px ahead of and beside the middle (as TruckProps.WHEELS), and how deep the
## water round them can get, in tiles of height: 3/4 of the way up a tire (0.33 tall; Booker 12-23).
const AXLE := 9.4
const TRACK := 5.4
const FORD := 0.24
const TRAILER_FORD := 0.45    # the trailer can go in over its wheels (that's how it launches)
const TRUNK_PAD := 0.06       # tiles of a tree's trunk that count, round its middle
## Share of top speed by ground under the truck.
const GROUND := {"road": 1.0, "dirt": 0.7, "grass": 0.45, "bog": 0.25, "water": 0.3}
## Drawn paths wide enough to drive (foot trails and deer paths aren't).
const WIDE_PATHS := ["road", "dirt", "gravel"]
## Towing the boat trailer. It hangs off the ball behind the bumper and follows round;
## backing up it swings the other way, faster the more it's turned, until it jackknifes
## and you have to pull forward to straighten out.
const HITCH_BACK := 16.0      # px from the middle of the truck back to the ball
const TRAILER_LEN := 28.0     # and from the ball back to the trailer's axle
const TRAILER_TAIL := 9.0     # axle to the tail lights
const TRAILER_HALF_W := 5.0
const TRAILER_HALF_LEN := (TRAILER_LEN + TRAILER_TAIL) * 0.5
const TOW_RADIUS := 34.0      # turns wider with it on
const TOW_SPEED := 0.8        # share of top speed
const TOW_ACCEL := 0.7
const TOW_REVERSE := 20.0     # and backs up at a walk
const JACKKNIFE := 1.15       # rad between truck and trailer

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
var towing := false
var trailer_heading := 0.0
var jackknifed := false       # just hit the limit backing up (main.gd says so and clears it)
## The cars on this map's road (scripts/iso/traffic.gd sets itself here), or null.
var traffic: Node
var _ramps: Array = []
var _ramps_read := false


## One frame at the wheel. `throttle` and `turn` are -1..1 (up is gas, right is right).
func drive(dt: float, throttle: float, turn: float) -> void:
	throttle = throttle if absf(throttle) > 0.2 else 0.0
	turn = turn if absf(turn) > 0.2 else 0.0
	steer = move_toward(steer, turn, STEER_RATE * dt * (1.5 if turn == 0.0 else 1.0))   # (it self-centers a bit quicker)
	ground = ground_at(position)
	var g: float = GROUND[ground]
	var top := MAX_SPEED * g * (Story.FLAT_SPEED if flat else 1.0) * (TOW_SPEED if towing else 1.0)
	var pull := ACCEL * (TOW_ACCEL if towing else 1.0)
	var before := speed
	if throttle > 0.0:
		if speed < -1.0:
			speed = move_toward(speed, 0.0, BRAKE * grip * dt)
		elif speed < top * throttle:
			speed = move_toward(speed, top * throttle, pull * lerpf(0.6, 1.0, g) * dt)
		else:
			speed = move_toward(speed, top * throttle, (COAST + 60.0 * (1.0 - g)) * dt)   # (off the road you lose it)
	elif throttle < 0.0:
		if speed > 1.0:
			speed = move_toward(speed, 0.0, BRAKE * grip * -throttle * dt)
		else:
			speed = move_toward(speed, (TOW_REVERSE if towing else REVERSE_MAX) * throttle, pull * 0.8 * dt)
	else:
		speed = move_toward(speed, 0.0, (COAST + 50.0 * (1.0 - g)) * dt)
	accel_now = (speed - before) / maxf(dt, 0.0001)
	var cap := lerpf(MAX_YAW, MAX_YAW * 0.45, clampf(absf(speed) / MAX_SPEED, 0.0, 1.0)) * lerpf(0.75, 1.0, grip)
	var yaw := clampf(speed / turn_radius() * (steer + (0.18 if flat else 0.0)), -cap, cap)   # (Booker 12-22: keep it quick, there's traffic now)
	_move(dt, yaw)
	bump = move_toward(bump, 0.0, dt * 2.5)


## Nobody's pressing anything (a menu's open, or you're getting out): it rolls to a stop.
func coast(dt: float) -> void:
	drive(dt, 0.0, 0.0)


## Braking to a stop (Square at speed: you get out once it's stopped).
func brake(dt: float) -> void:
	speed = move_toward(speed, 0.0, BRAKE * dt)
	_move(dt, clampf(speed / turn_radius() * steer, -MAX_YAW, MAX_YAW))


func _move(dt: float, yaw: float) -> void:
	var h := wrapf(heading + yaw * dt, -PI, PI)
	var next := position + Vector2.from_angle(h) * speed * dt
	var edge := _edge_of(next + Vector2.from_angle(h) * (HALF_LEN + HALF_W + 6.0) * signf(speed))   # (before a corner snags on the edge)
	if edge != "" and on_road(position):
		heading = h
		if off_edge.is_valid():
			off_edge.call(edge)
		return
	if towing:
		_tow(next, h)
		return
	if _into_car(next, h):
		return
	if fits(next, h) or _climbing_out(next, h):
		position = next
		heading = h
	elif yaw != 0.0 and fits(position, h):
		heading = h
		_hit(0.4)
	else:
		_hit(1.0)


var _gate := Vector2.INF
var _gate_read := false


func turn_radius() -> float:
	return TOW_RADIUS if towing else TURN_RADIUS


## The ball on the back bumper, for the truck at `p` facing `h` (map px).
static func ball(p: Vector2, h: float) -> Vector2:
	return p - Vector2.from_angle(h) * HITCH_BACK


## The trailer's axle now (map px).
func trailer_axle() -> Vector2:
	return ball(position, heading) - Vector2.from_angle(trailer_heading) * TRAILER_LEN


## One step with the trailer on: its wheels only roll the way it points, so it turns by
## however far the ball moves sideways to it.
func _tow(next: Vector2, h: float) -> void:
	var moved := ball(next, h) - ball(position, heading)
	var side := Vector2(-sin(trailer_heading), cos(trailer_heading))
	var th := wrapf(trailer_heading + moved.dot(side) / TRAILER_LEN, -PI, PI)
	var bend := absf(angle_difference(h, th))
	if bend > JACKKNIFE and bend > absf(angle_difference(heading, trailer_heading)):
		if speed < 0.0:
			speed = 0.0
			jackknifed = true
			return
		th = trailer_heading
	if not fits(next, h) and not _climbing_out(next, h):
		_hit(1.0)
		return
	if _into_car(next, h, th):
		return
	# going ahead it follows your tracks (a wheel over the verge is fine); backing up it
	# leads the way, so all of it has to clear. Already in a tangle, it can always move.
	var full := speed < 0.0
	if not _trailer_fits(next, h, th, full) and _trailer_fits(position, heading, trailer_heading, full):
		_hit(0.7)
		return
	position = next
	heading = h
	trailer_heading = th


func _trailer_fits(p: Vector2, h: float, th: float, full: bool) -> bool:
	var d := Vector2.from_angle(th)
	var s := d.orthogonal() * TRAILER_HALF_W
	var axle := ball(p, h) - d * TRAILER_LEN
	var pts := [axle]
	if full:
		pts = [axle + s, axle - s, axle - d * TRAILER_TAIL + s, axle - d * TRAILER_TAIL - s]
	for q in pts:
		if not map.in_bounds(LakeMap.to_tile(q)):
			continue   # (still coming in off the edge of the map)
		if past_shore(q) == -INF and not drivable(q):
			return false
		if _depth_at(q) > TRAILER_FORD:
			return false
	if full:
		return not _trunk(axle - d * TRAILER_TAIL * 0.3, th, TRAILER_TAIL * 1.3, TRAILER_HALF_W)
	return not _trunk(axle, th, 5.0, TRAILER_HALF_W * 0.6)


## Water over the tires at a point (map px): over a launch ramp's slab, else over the bottom.
func _depth_at(p: Vector2) -> float:
	if past_shore(p) > -INF:
		var y := RampLot.slab_y(_ramps, p / LakeMap.TILE)
		if y < INF:
			return maxf(0.0, -y)
	return map.water_over(p)


## The deepest any of the truck's tires would be.
func water_depth(p: Vector2, h: float) -> float:
	var d := Vector2.from_angle(h) * AXLE
	var s := d.orthogonal().normalized() * TRACK
	return maxf(maxf(_depth_at(p + d + s), _depth_at(p + d - s)), maxf(_depth_at(p - d + s), _depth_at(p - d - s)))


## A tree or stump in the way of a box (map px)?
func _trunk(p: Vector2, h: float, half_len: float, half_w: float) -> bool:
	return map.trunk_in.is_valid() and map.trunk_in.call(p / LakeMap.TILE, h, half_len / LakeMap.TILE + TRUNK_PAD, half_w / LakeMap.TILE + TRUNK_PAD)


## Somehow in where it doesn't fit (an old save, a tree that's shifted with the season)?
## It can still move, as long as that's not further into a building or deeper water.
func _climbing_out(p: Vector2, h: float) -> bool:
	return not fits(position, heading) and not LakeMap.BLOCKING.contains(map.char_at(LakeMap.to_tile(p))) \
			and map.in_bounds(LakeMap.to_tile(p)) and not _at_gate(p) \
			and water_depth(p, h) <= maxf(FORD, water_depth(position, heading))


## Tiles past the waterline on a launch ramp (RampLot.past_shore) of a point (map px).
func past_shore(p: Vector2) -> float:
	if not _ramps_read:
		_ramps_read = true
		_ramps = RampLot.ramps(map)
	return RampLot.past_shore(_ramps, p / LakeMap.TILE)


## Would moving there run into a car? It's harmless: you both stop with a thud and a honk.
## Already touching, you can always pull away. `th`: the trailer's heading, when towing.
func _into_car(next: Vector2, h: float, th := INF) -> bool:
	if not is_instance_valid(traffic):
		return false
	var boxes := [[position, next, h, HALF_LEN, HALF_W]]
	if th != INF:
		boxes.append([trailer_mid(position, heading, trailer_heading), trailer_mid(next, h, th), th, TRAILER_HALF_LEN, TRAILER_HALF_W])
	for b in boxes:
		var c: Dictionary = traffic.touching(b[1] / LakeMap.TILE, b[2], b[3] / LakeMap.TILE, b[4] / LakeMap.TILE)
		if c.is_empty():
			continue
		var car: Vector2 = c.pos * LakeMap.TILE
		if car.distance_squared_to(b[1]) >= car.distance_squared_to(b[0]):
			continue
		traffic.bumped(c, speed / LakeMap.TILE)
		_hit(0.6)
		return true
	return false


## The middle of the trailer behind a truck at `p` facing `h` (map px).
static func trailer_mid(p: Vector2, h: float, th: float) -> Vector2:
	return ball(p, h) - Vector2.from_angle(th) * TRAILER_HALF_LEN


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
	return water_depth(p, h) <= FORD and not _trunk(p, h, HALF_LEN, HALF_W)


## Can a wheel go here? Roads (and the road over the culvert and the dam), dirt tracks,
## open ground, the woods wherever there's room between the trees, and water (how deep is
## up to `fits`, and so are the trees themselves). Not buildings or landmarks in the woods.
func drivable(p: Vector2) -> bool:
	var t := LakeMap.to_tile(p)
	if not map.in_bounds(t):
		return false
	if _at_gate(p):
		return false
	var pa := map.path_at(p / LakeMap.TILE)
	if pa == LakeMap.ON_ROAD:
		return true
	var c := map.char_at(t)
	if map.is_water(t) or c == "D":
		return c != "D" and not map.frozen   # (nor out on the ice)
	if LakeMap.BLOCKING.contains(c):
		return false
	if pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)):
		return true
	if not "TC".contains(c) or map.cleared.has(t):
		return true
	return map.landmark_at.is_valid() and not map.landmark_at.call(p / LakeMap.TILE)


## The ramp lot's fence, and its gates when they're shut for the night.
func _at_gate(p: Vector2) -> bool:
	if not _gate_read:
		_gate_read = true
		_gate = RampLot.gate(map)
	if _gate == Vector2.INF:
		return false
	var d := p / LakeMap.TILE - _gate
	if absf(d.x) > 0.2 or absf(d.y) > RampLot.GATE_REACH:
		return false
	return absf(d.y) > 1.7 or (Story.active() and Story.lot_shut())


func on_road(p: Vector2) -> bool:
	var pa := map.path_at(p / LakeMap.TILE, 0.4)
	return pa == LakeMap.ON_ROAD or (pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)))


## What's under the wheels: "road", "dirt", "grass", "bog" or "water".
func ground_at(p: Vector2) -> String:
	if _depth_at(p) > 0.05:
		return "water"
	var pa := map.path_at(p / LakeMap.TILE, 0.3)
	var c := map.char_at(LakeMap.to_tile(p))
	if pa == LakeMap.ON_ROAD or c == "=" or c == "Z":
		return "road"
	if pa >= 0 and WIDE_PATHS.has(String(map.lines[pa].kind)):
		return "dirt"
	if c == "M" or c == "C" or c == "m":
		return "bog"
	return "grass"


## Where you climb out: beside the driver's door (left), else the other door, else behind
## (not with the trailer on), else in front, else the nearest clear ground round it.
## Vector2.INF when there's nowhere to stand (you stay at the wheel).
func door_spot() -> Vector2:
	var d := Vector2.from_angle(heading)
	var tries: Array = [d.orthogonal() * (HALF_W + 8.0) + d * 3.0, d.orthogonal() * -(HALF_W + 8.0) + d * 3.0]   # (orthogonal() is the left side)
	if not towing:
		tries.append(-d * (HALF_LEN + 8.0))
	tries.append(d * (HALF_LEN + 8.0))
	for off: Vector2 in tries:
		if clear_to_stand(position + off):
			return position + off
	for r: float in [26.0, 34.0, 44.0]:
		for k in 16:
			var off: Vector2 = Vector2.from_angle(heading + PI * 0.5 + TAU * k / 16.0) * r
			if clear_to_stand(position + off):
				return position + off
	return Vector2.INF


## Somewhere a person can stand: ground (or water you can wade) under both feet and clear
## of the truck and trailer.
func clear_to_stand(p: Vector2) -> bool:
	if blocks(p, 2.0):
		return false
	for off in [Vector2(-4, 0), Vector2(4, 0), Vector2(-4, 4), Vector2(4, 4)]:
		var t := LakeMap.to_tile(p + off)
		if not map.in_bounds(t) or (not map.is_walkable_at(p + off) and not map.is_water(t)):
			return false
		if map.water_over(p + off) > Wear.wade_depth():
			return false
	return true


## Is `p` (map px) inside the truck's body, or the hitched trailer's, give or take `pad`?
## The player on foot walks round them.
func blocks(p: Vector2, pad := 0.0) -> bool:
	if _in_box(p, position, heading, HALF_LEN + pad, HALF_W + pad):
		return true
	if towing:
		var c := ball(position, heading) - Vector2.from_angle(trailer_heading) * TRAILER_HALF_LEN
		return _in_box(p, c, trailer_heading, TRAILER_HALF_LEN + pad, TRAILER_HALF_W + pad)
	return false


## How far `p` (map px) is from the edge of a box turned to `h`, 0 inside it.
static func box_gap(p: Vector2, c: Vector2, h: float, half_len: float, half_w: float) -> float:
	var v := (p - c).rotated(-h).abs() - Vector2(half_len, half_w)
	return v.max(Vector2.ZERO).length()


static func _in_box(p: Vector2, c: Vector2, h: float, half_len: float, half_w: float) -> bool:
	var v := (p - c).rotated(-h)
	return absf(v.x) <= half_len and absf(v.y) <= half_w
