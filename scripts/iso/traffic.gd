extends Node3D
## Cars and trucks along the widest road on a map (the 'Gwam's Route 25, Long Pond's Route 18),
## both ways, fewer at night with headlights on. They look after themselves, so you never
## have to drive well to miss them (Booker 12-22: keep the cars, don't ignore them):
## - behind a slow or stopped truck they ease off, wait, honk, then go around when it's clear;
## - coming the other way they edge over to the shoulder, and brake if you're really in the way;
## - with you on their bumper they pull over and let you by;
## - a bump is harmless: both stop with a thud and a honk, then they carry on.
## The angler on foot and the boat trailer count as things in the way too.
##
## Everything runs in road terms: `s` is tiles along the road, `lat` is tiles to the right of
## the middle as that car's driver sees it (a negative lat is over the line). Loaded with
## preload (no class_name); Landmarks makes it. Truck asks touching() before it moves.

const TownKit := preload("res://scripts/iso/town_kit.gd")

const COUNT := 10             # both ways together: enough to feel alive, not a dodging game
const SPEED := 6.0            # tiles a second (your truck tops out about 7.8)
const HIGHWAY := 3.0          # tiles wide: narrower roads (the drives between lakes too) have no traffic
const KINDS := ["sedan", "sedan", "sedan", "wagon", "wagon", "pickup", "pickup", "box"]
const LENGTH := {"sedan": 4.7, "wagon": 4.6, "pickup": 5.1, "box": 6.8}   # metres
const WIDTH := {"sedan": 1.8, "wagon": 1.8, "pickup": 1.9, "box": 2.25}
const LANE := 0.45            # middle of a lane, as a share of the road's half width
const SHOULDER := 0.3         # tiles of a car that may hang off the pavement when it edges over
const ACCEL := 2.5            # tiles/s/s
const BRAKE := 9.0
const GAP := 1.0              # tiles kept behind the car ahead, stopped
const HEADWAY := 0.7          # and this many seconds more at speed
const STOP_BACK := 2.5        # tiles they stop short of you (room to swing out and around)
const ROOM := 0.12            # tiles to spare when squeezing past
const LOOK := 14.0            # tiles ahead they watch for you
const PATIENCE := 1.2         # seconds stopped behind you before going around
const PASS_CLEAR := 24.0      # tiles of empty oncoming lane needed to go around
const SLOW := 0.5             # you're worth going around under this share of their speed
const SWERVE := 0.7           # sideways tiles per tile forward
const SHOCK := 1.3            # seconds stopped after a bump
const CREEP := 0.9
const HONK_REACH := 24.0      # tiles you can hear one from
const HONK_AGAIN := 6.0       # seconds before the same car honks again (longer each time)

var w: IsoWorld
var _rng := RandomNumberGenerator.new()
var _road := PackedVector2Array()
var _road_len := PackedFloat32Array()
var _half := 1.0
var _total := 0.0
var _cars: Array = []
var _things: Array = []       # what's in the way this frame: the truck, its trailer, you on foot
var _hints := {}              # thing -> last road segment it was near
var _full_t := {}             # thing -> seconds until the next search of the whole road
var _started := false
var _honk_quiet := 0.0
var _thud_quiet := 0.0


## False (and nothing built) when the map has no road wide enough.
func build(world: IsoWorld) -> bool:
	w = world
	_rng.seed = 1313
	var best := {}
	for ln in w.map.lines:
		if ln.kind == "road" and (best.is_empty() or float(ln.width) > float(best.width)):
			best = ln
	if best.is_empty() or float(best.width) < HIGHWAY:
		return false
	_road = LakeMap.curve(best.points, 0.5)
	_half = float(best.width) * 0.5
	_road_len.resize(_road.size())
	for i in _road.size():
		if i > 0:
			_total += _road[i].distance_to(_road[i - 1])
		_road_len[i] = _total
	var per_lane := COUNT / 2
	for i in COUNT:
		var kind: String = KINDS[_rng.randi() % KINDS.size()]
		var node := TownKit.car(kind, _rng)
		node.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
		add_child(node)
		var want := SPEED * _rng.randf_range(0.88, 1.12)
		_cars.append({"node": node, "dir": 1 if i % 2 == 0 else -1,
			"s": _total * (float(i / 2) + _rng.randf() * 0.4) / float(per_lane),   # (spread out along each lane)
			"lat": _half * LANE, "yaw": 0.0, "want": want, "speed": want,
			"hl": float(LENGTH[kind]) * IsoWorld.BOAT_SCALE * 0.5, "hw": float(WIDTH[kind]) * IsoWorld.BOAT_SCALE * 0.5,
			"day_only": i % 3 == 0, "out": false, "enter_t": 0.0, "shock": 0.0, "wait": 0.0, "passing": false,
			"tailed": 0.0, "yield_t": 0.0, "honk_t": 0.0, "honks": 0, "pos": Vector2.ZERO, "heading": 0.0})
	return true


func _process(dt: float) -> void:
	if not w or not w.player_model:
		return
	dt = minf(dt, 0.1)
	_honk_quiet = maxf(0.0, _honk_quiet - dt)
	_thud_quiet = maxf(0.0, _thud_quiet - dt)
	_find_things(dt)
	var night := WorldClock.daylight() < 0.3
	if not _started:
		_started = true
		for c in _cars:   # (nobody starts on top of you as you roll in)
			for o in _things:
				if absf(float(o.s) - float(c.s)) < 9.0:
					c.out = true
			if night and c.day_only:
				c.out = true
	for c in _cars:
		if c.out:
			_try_enter(c, dt, night)
		else:
			_drive(c, dt)
		_place(c, night)


# ------------------------------------------------------------ what's in the way

func _find_things(dt: float) -> void:
	_things.clear()
	var p: Player = w.ow.player
	var t: Truck = p.truck
	if t and is_instance_valid(t):
		t.traffic = self
		var v := Vector2.from_angle(t.heading) * t.speed / LakeMap.TILE
		_add_thing("truck", t.position / LakeMap.TILE, t.heading, Truck.HALF_LEN / LakeMap.TILE, Truck.HALF_W / LakeMap.TILE, v, dt)
		if t.towing:
			_add_thing("trailer", Truck.trailer_mid(t.position, t.heading, t.trailer_heading) / LakeMap.TILE, t.trailer_heading,
					Truck.TRAILER_HALF_LEN / LakeMap.TILE, Truck.HALF_W / LakeMap.TILE, v, dt)
	if not p.driving and not p.in_boat:
		_add_thing("walker", p.position / LakeMap.TILE, 0.0, 0.2, 0.2, Vector2.ZERO, dt)


func _add_thing(id: String, at: Vector2, h: float, hl: float, hw: float, vel: Vector2, dt: float) -> void:
	var i := _nearest(id, at, dt)
	if i < 0:
		return
	var a := _road[i]
	var d := (_road[i + 1] - a).normalized()
	var r := (at - a).dot(Vector2(-d.y, d.x))
	var c := absf(cos(h - d.angle()))
	var sn := absf(sin(h - d.angle()))
	var wide := hl * sn + hw * c
	if absf(r) - wide > _half + SHOULDER:
		return   # (off the road: pulled over, parked)
	_things.append({"id": id, "s": _road_len[i] + (at - a).dot(d), "r": r, "long": hl * c + hw * sn, "wide": wide,
		"v": vel.dot(d), "at": at, "h": h, "hl": hl, "hw": hw})


## The road segment nearest a point, or -1 when it's nowhere near the road. Looks close to
## where the thing last was; the whole road only now and then.
func _nearest(id: String, at: Vector2, dt: float) -> int:
	var hint: int = _hints.get(id, -1)
	if hint >= 0:
		var i := _nearest_in(at, maxi(hint - 20, 0), mini(hint + 20, _road.size() - 1))
		if i >= 0:
			_hints[id] = i
			return i
	_hints[id] = -1
	_full_t[id] = float(_full_t.get(id, 0.0)) - dt
	if _full_t[id] > 0.0:
		return -1
	_full_t[id] = 0.4
	_hints[id] = _nearest_in(at, 0, _road.size() - 1)
	return _hints[id]


func _nearest_in(at: Vector2, from: int, to: int) -> int:
	var best := -1
	var best_d := 36.0   # (6 tiles)
	for i in range(from, to):
		var d := Geometry2D.get_closest_point_to_segment(at, _road[i], _road[i + 1]).distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = i
	return best


# ------------------------------------------------------------ driving

func _drive(c: Dictionary, dt: float) -> void:
	c.honk_t = maxf(0.0, float(c.honk_t) - dt)
	if float(c.shock) > 0.0:
		c.shock = float(c.shock) - dt
		c.speed = 0.0
		return
	var dir := int(c.dir)
	var lane := _half * LANE
	var right_max := maxf(_half - float(c.hw) + SHOULDER, lane)
	var top := float(c.want)
	# --- what's near: [gap bumper to bumper, its lat, room needed, its speed my way, is it you]
	var near: Array = []
	var tailed := false
	for o in _things:
		var reach := float(c.hl) + float(o.long)
		var mid := (float(o.s) - float(c.s)) * dir
		var n := [mid - reach, float(o.r) * dir, float(c.hw) + float(o.wide) + ROOM, float(o.v) * dir, true]
		if mid >= -reach - 0.4 and n[0] < LOOK:
			near.append(n)
		elif mid < 0.0 and mid > -reach - 4.0 and n[3] > maxf(float(c.speed) - 0.3, 1.0) and absf(n[1] - float(c.lat)) < n[2]:
			tailed = true   # (you're on its bumper)
	for e in _cars:
		if is_same(e, c) or e.out or (float(c.wait) > 8.0 and int(e.dir) != dir):
			continue
		var reach := float(c.hl) + float(e.hl)
		var mid := (float(e.s) - float(c.s)) * dir
		if mid < -reach - 0.4 or mid - reach > LOOK:
			continue
		if int(e.dir) == dir:
			if mid > 0.0:
				near.append([mid - reach, float(e.lat), float(c.hw) + float(e.hw), float(e.speed), false])
		elif float(e.lat) < float(e.hw):   # (one coming at me over the line, going around you)
			near.append([mid - reach, -float(e.lat), float(c.hw) + float(e.hw) + 0.05, -float(e.speed), false])
	# --- where across the road to be
	c.tailed = float(c.tailed) + dt if tailed else 0.0
	if float(c.tailed) > 0.8:
		c.yield_t = 2.5
	c.yield_t = maxf(0.0, float(c.yield_t) - dt)
	var home := lane
	if float(c.yield_t) > 0.0:
		home = right_max
		top *= 0.7
	var dodge := near.filter(func(n): return n[3] < top * SLOW or (n[4] and n[0] < 0.0))
	var aim := home
	var around := true      # is `aim` clear of everything I'm dodging?
	if _clear(home, dodge):
		c.passing = false
	else:
		aim = _way_around(c, dodge, home, right_max)
		around = aim != INF
		if not around:
			var oncoming := dodge.any(func(n): return n[3] < -0.5)
			aim = right_max if oncoming else float(c.lat)
	# --- how fast
	var target := top
	var close := INF        # nearest thing I have to steer around
	var hard := INF         # never past this
	var held := false
	for n in near:
		var gap: float = n[0]
		if gap < 0.0 or absf(float(n[1]) - float(c.lat)) >= float(n[2]) - 0.02:
			continue        # (beside me, or not in my way)
		var v: float = n[3]
		if dodge.has(n):
			close = minf(close, gap)
			if around and v < -0.5:
				target = minf(target, maxf(top * 0.5, CREEP))   # (edging over as you come by)
			elif around:
				target = minf(target, maxf((gap - 0.4) * 1.5, CREEP if gap > 0.35 else 0.0))
			else:
				var safe := STOP_BACK + float(c.speed) * HEADWAY - minf(v, 0.0) * 0.8
				target = minf(target, maxf((gap - safe) * 1.5, 0.0))
				held = held or n[4]
				if v < -1.5 and gap < 8.0:
					_honk(c)
		else:
			var safe := GAP + float(c.speed) * HEADWAY
			target = minf(target, maxf(v + (gap - safe) * 1.5, 0.0))
			hard = minf(hard, maxf(gap - GAP * 0.5, 0.0))
			held = held or (n[4] and v < top * 0.8 and gap < safe + 2.0)
	# --- waiting on you: a honk, then around when there's room
	if held or float(c.speed) < 0.3:
		c.wait = float(c.wait) + dt
		if held and float(c.wait) > (PATIENCE if float(c.speed) < 0.3 else 4.0):
			_honk(c)
	else:
		c.wait = maxf(0.0, float(c.wait) - dt * 2.0)
	var v := float(c.speed)
	if around and close < 1.4 and absf(aim - float(c.lat)) > (close + 0.3) * SWERVE and _room_behind(c):
		v = move_toward(v, -0.8, BRAKE * dt)   # (too close to swing out: back up a bit first)
	else:
		v = move_toward(v, target, (ACCEL if target > v else BRAKE) * dt)
	# --- move, but never into you
	var side := absf(v) * SWERVE
	if float(c.wait) > 6.0 and around:
		side = maxf(side, 0.3)   # (boxed in: shuffle over)
	if v < 0.0:
		side = 0.0
	var lat := move_toward(float(c.lat), aim, side * dt)
	var s := float(c.s) + minf(v * dt, hard) * dir
	var turn := atan2(lat - float(c.lat), maxf(absf(v) * dt, 0.001)) if v > 0.05 else 0.0
	var yaw := lerpf(float(c.yaw), clampf(turn, -0.6, 0.6), clampf(dt * 7.0, 0.0, 1.0))
	if _into_you(c, s, lat, yaw):
		if v > 1.0:
			_thud(c, v)
		v = 0.0
	else:
		c.s = s
		c.lat = lat
		c.yaw = yaw
	c.speed = v
	if float(c.s) > _total or float(c.s) < 0.0:
		c.out = true
		c.enter_t = _rng.randf_range(0.0, 6.0)


## Is a line at `lat` clear of everything in `list`?
func _clear(lat: float, list: Array) -> bool:
	for n in list:
		if absf(float(n[1]) - lat) < float(n[2]) - 0.01:
			return false
	return true


## The lat that gets by: over toward the shoulder first, then left but still on my own side,
## then over the line once I've waited and nothing's coming. INF: no way by yet.
func _way_around(c: Dictionary, list: Array, home: float, right_max: float) -> float:
	var right := INF
	var left := -INF
	for n in list:
		var r: float = float(n[1]) + float(n[2])
		var l: float = float(n[1]) - float(n[2])
		if r >= home and r <= right_max and _clear(r, list):
			right = minf(right, r)
		if l <= home and l >= -right_max and _clear(l, list):
			left = maxf(left, l)
	if right != INF and not c.passing:
		return right
	if left >= float(c.hw):
		return left
	if left == -INF:
		return right
	if c.passing:
		return left   # (already out there: finish it)
	if list.any(func(n): return n[4] and n[3] < -0.5):
		return INF    # (you're driving at me: I'm not pulling out into that)
	if float(c.wait) > PATIENCE and _oncoming_clear(c):
		c.passing = true
		return left
	return INF


func _oncoming_clear(c: Dictionary) -> bool:
	for e in _cars:
		if e.out or int(e.dir) == int(c.dir):
			continue
		var mid := (float(e.s) - float(c.s)) * int(c.dir)
		if mid < -2.0 or mid > PASS_CLEAR:
			continue
		if float(e.speed) < 0.3 and float(e.wait) < float(c.wait) and not e.passing:
			continue   # (it's stuck too, and I was here first)
		return false
	return true


func _room_behind(c: Dictionary) -> bool:
	for e in _cars:
		if is_same(e, c) or e.out:
			continue
		var mid := (float(c.s) - float(e.s)) * int(c.dir)
		if mid > 0.0 and mid < float(c.hl) + float(e.hl) + 0.4 and absf(_road_lat(e) - _road_lat(c)) < float(c.hw) + float(e.hw):
			return false
	return true


func _road_lat(c: Dictionary) -> float:
	return float(c.lat) * int(c.dir)


## Rolled off the end of the road: back in at its own end once there's room.
func _try_enter(c: Dictionary, dt: float, night: bool) -> void:
	c.enter_t = float(c.enter_t) - dt
	if float(c.enter_t) > 0.0 or (night and c.day_only):
		return
	var s := 0.0 if int(c.dir) > 0 else _total
	for o in _things:
		if absf(float(o.s) - s) < 9.0:
			return
	for e in _cars:
		if not e.out and absf(float(e.s) - s) < 6.0 and int(e.dir) == int(c.dir):
			return
	c.merge({"out": false, "s": s, "lat": _half * LANE, "yaw": 0.0, "speed": float(c.want), "wait": 0.0,
		"passing": false, "yield_t": 0.0, "tailed": 0.0, "shock": 0.0, "honks": 0}, true)


# ------------------------------------------------------------ on the map

## Position (tiles) and heading of a car at `s`, `lat`.
func _pose(c: Dictionary, s: float, lat: float, yaw: float) -> Array:
	var i := clampi(_road_len.bsearch(s), 1, _road.size() - 1)
	var a := _road[i - 1]
	var b := _road[i]
	var k := clampf((s - _road_len[i - 1]) / maxf(_road_len[i] - _road_len[i - 1], 0.001), 0.0, 1.0)
	var d := (b - a).normalized() * float(c.dir)
	return [a.lerp(b, k) + Vector2(-d.y, d.x) * lat, d.angle() + yaw]   # (right of the way it's going)


const AXLE := 0.6   # an axle from the car's middle, tiles

func _place(c: Dictionary, night: bool) -> void:
	var n: Node3D = c.node
	n.visible = not c.out
	if c.out:
		return
	var at := _pose(c, c.s, c.lat, c.yaw)
	var q: Vector2 = at[0]
	c.pos = q
	c.heading = at[1]
	# on its wheels up and down hills: the road's height under each axle
	var fwd := Vector2.from_angle(float(at[1])) * AXLE
	var front := w.surface_h(q.x + fwd.x, q.y + fwd.y)
	var back := w.surface_h(q.x - fwd.x, q.y - fwd.y)
	n.position = Vector3(q.x, (front + back) * 0.5, q.y)
	n.rotation = Vector3(-atan2(front - back, AXLE * 2.0), PI / 2.0 - float(at[1]), 0.0)   # (the kit's cars point down +Z)
	var l := n.get_node_or_null("Lights") as MeshInstance3D
	if l:
		var m := l.material_override as StandardMaterial3D
		m.emission_enabled = night
		m.emission = Color(1.0, 0.9, 0.7)
		m.emission_energy_multiplier = 2.0


# ------------------------------------------------------------ bumps

## Would the car, there, be into the truck, the trailer or you? (Already touching, it may
## still pull away.)
func _into_you(c: Dictionary, s: float, lat: float, yaw: float) -> bool:
	var at: Array = []
	for o in _things:
		if absf(float(o.s) - s) > 5.0:
			continue
		if at.is_empty():
			at = _pose(c, s, lat, yaw)
		var q: Vector2 = at[0]
		if overlap(q, at[1], c.hl, c.hw, o.at, o.h, o.hl, o.hw) \
				and q.distance_squared_to(o.at) < (c.pos as Vector2).distance_squared_to(o.at):
			return true
	return false


## The car touching a box on the map (middle in tiles, heading, half length and width), or {}.
func touching(at: Vector2, h: float, hl: float, hw: float) -> Dictionary:
	for c in _cars:
		if not c.out and at.distance_squared_to(c.pos) < 16.0 and overlap(at, h, hl, hw, c.pos, c.heading, c.hl, c.hw):
			return c
	return {}


## The truck ran into a car at `speed` (tiles a second).
func bumped(c: Dictionary, speed: float) -> void:
	if float(c.shock) <= 0.0:
		c.shock = SHOCK
	c.speed = 0.0
	_thud(c, speed)


func _thud(c: Dictionary, speed: float) -> void:
	if _thud_quiet > 0.0:
		return
	_thud_quiet = 0.8
	Sfx.play("car_bump_01", clampf(absf(speed) / 7.0, 0.25, 0.8), 0.08)
	PadFX.rumble(0.3, clampf(absf(speed) / 7.0, 0.2, 0.7), 0.2)
	_honk_quiet = 0.0
	_honk(c, true)


## A short beep, quieter from far off. The same car waits longer between each one.
func _honk(c: Dictionary, now := false) -> void:
	if _honk_quiet > 0.0 or (float(c.honk_t) > 0.0 and not now):
		return
	var far := (c.pos as Vector2).distance_to(w.ow.player.position / LakeMap.TILE)
	if far > HONK_REACH:
		return
	_honk_quiet = 0.9
	c.honks = int(c.honks) + 1
	c.honk_t = HONK_AGAIN * float(c.honks)
	Sfx.play("car_horn_01" if float(c.hw) < 0.45 else "car_horn_02", 0.45 * (1.0 - far / HONK_REACH), 0.1)


## Do two boxes on the map overlap?
static func overlap(p1: Vector2, h1: float, l1: float, w1: float, p2: Vector2, h2: float, l2: float, w2: float) -> bool:
	var a := Vector2.from_angle(h1)
	var b := Vector2.from_angle(h2)
	var ar := a.orthogonal()
	var br := b.orthogonal()
	var gap := p2 - p1
	for x: Vector2 in [a, ar, b, br]:
		var r1 := l1 * absf(a.dot(x)) + w1 * absf(ar.dot(x))
		var r2 := l2 * absf(b.dot(x)) + w2 * absf(br.dot(x))
		if absf(gap.dot(x)) >= r1 + r2:
			return false
	return true
