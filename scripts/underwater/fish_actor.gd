class_name FishActor
extends Node2D
## One fish in the side view. A small state machine driven by the bait-fit
## score: cruise, interested, follow, strike or nip, bite, hooked, spooked.

enum State { CRUISE, INTERESTED, FOLLOW, STRIKE, NIP, BITE, HOOKED, SPOOKED, HUNT, GUARD }

## What each species eats, and how much it wants it (see PreyField).
const DIET := {
	"largemouth": {"shiners": 1.0, "crayfish": 0.8, "bugs": 0.35},
	"smallmouth": {"crayfish": 1.0, "shiners": 0.7, "bugs": 0.3},
	"chain_pickerel": {"shiners": 1.0},
	"black_crappie": {"shiners": 0.8, "bugs": 0.2},
	"yellow_perch": {"shiners": 0.6, "crayfish": 0.6},
	"brown_bullhead": {"crayfish": 0.9},
	"banded_sunfish": {"bugs": 1.0, "crayfish": 0.15},
	"white_perch": {"shiners": 0.8, "bugs": 0.5},
	"bluegill": {"bugs": 1.0},
	"pumpkinseed": {"bugs": 0.9, "crayfish": 0.2},
	"common_carp": {"bugs": 0.4, "crayfish": 0.3},
	"bowfin": {"shiners": 0.9, "crayfish": 0.8, "bugs": 0.2},
	"white_sucker": {"bugs": 0.6},
	"northern_pike": {"shiners": 1.0},
	"rainbow_trout": {"shiners": 0.7, "bugs": 0.8},
	"brown_trout": {"shiners": 1.0, "crayfish": 0.6, "bugs": 0.3},
	"brook_trout": {"bugs": 0.8, "shiners": 0.6},
	"tiger_trout": {"shiners": 1.0, "bugs": 0.3},
	"rock_bass": {"crayfish": 1.0, "shiners": 0.5, "bugs": 0.3},
	"redbreast": {"bugs": 1.0, "crayfish": 0.3},
	"channel_catfish": {"crayfish": 0.8, "shiners": 0.7},
	"american_eel": {"crayfish": 0.9, "shiners": 0.5},
}
## Which food a lure passes for (LureData.prey).
const LURE_FORAGE := {"baitfish": "shiners", "crawfish": "crayfish", "insect": "bugs", "frog": "bugs"}
const GUARD_PX := 42.0        # how far round its spot a territorial fish defends
## Chance a lunge at each kind of food connects.
const CATCH := {"bugs": 0.8, "crayfish": 0.75, "shiners": 0.45}

var view   # UnderwaterView (untyped to avoid a cyclic class reference)
var species: FishSpecies
var weight_lb := 1.0
var length_in := 10.0
var home := Vector2.ZERO
## Meters off the cast line, front to back (+ is farther from the camera). The
## side view is a band either side of the line; a fish off it has to swim over
## to the line before it can take the bait.
var lateral_m := 0.0
var home_lateral := 0.0
## 0 just ate, 1 starving. Rises slowly; hungry fish hunt more and look at lures more.
var hunger := 0.5
var prey_target: Dictionary = {}
var _burst := false
var last_meal := ""           # kind of food it ate last
## Big bass hold a spot and run smaller fish out of it; in spring bass and
## sunfish guard nests. Territorial fish hit things in their space out of
## aggression, hungry or not.
var territorial := false
var guard_target = null       # FishActor being chased off
var _lat_goal := 0.0
const STRIKE_LATERAL_M := 0.35
var state: State = State.CRUISE
var vel := Vector2.ZERO
var target := Vector2.ZERO
var activity := 0.5
var caution := 0.0
var fit := 0.0
var timer := 0.0
var cooldown := 0.0
var think := 0.0
var sprite: Sprite2D
var rng := RandomNumberGenerator.new()
var _wander_t := 0.0
var far := false              # only there to be seen (UnderwaterView.stage_far_bass): never bites
var _flee_cd := 0.0           # so a fish that just bolted isn't set off again at once


func setup(sp: FishSpecies, w: float, pos: Vector2, act: float, caut: float) -> void:
	species = sp
	weight_lb = w
	length_in = sp.length_for_weight(w)
	home = pos
	position = pos
	activity = act
	caution = caut
	rng.randomize()
	sprite = Sprite2D.new()
	sprite.texture = sp.sprite
	# Bigger fish draw a little bigger, in whole-ish steps to stay crisp.
	var t := (w - sp.min_weight_lb) / maxf(0.01, sp.max_weight_lb - sp.min_weight_lb)
	var s := 0.75 + t * 0.6
	sprite.scale = Vector2(s, s)
	add_child(sprite)
	target = pos
	think = rng.randf() * 0.3
	hunger = rng.randf_range(0.25, 0.85)
	var sid := String(sp.id)
	var big := w >= lerpf(sp.min_weight_lb, sp.max_weight_lb, 0.35)
	var nesting := WorldClock.season == 0 and (sid == "largemouth" or sid == "banded_sunfish")
	territorial = (sid == "largemouth" and big) or nesting


func effective_activity() -> float:
	return clampf(activity * (1.0 - caution * 0.7), 0.02, 1.0)


func is_engaged() -> bool:
	return state in [State.INTERESTED, State.FOLLOW, State.STRIKE, State.NIP]


func tick(dt: float) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	_flee_cd = maxf(0.0, _flee_cd - dt)
	caution = maxf(0.0, caution - dt * 0.01)
	think -= dt
	hunger = minf(1.0, hunger + dt * 0.008)
	var lure_pos: Vector2 = view.bait_point()
	var swim := species.swim_speed
	_move_lateral(dt, swim)
	match state:
		State.CRUISE:
			_wander_t -= dt
			if _wander_t <= 0.0 or position.distance_to(target) < 3.0:
				_wander_t = rng.randf_range(1.5, 4.0)
				target = view.clamp_to_water(home + Vector2(rng.randf_range(-36, 36), rng.randf_range(-14, 14)))
			var lurk := 0.35 if String(species.id) in ["chain_pickerel", "northern_pike"] else 1.0   # pickerel and pike hang still in the weeds
			_steer(target, swim * (0.25 + 0.35 * activity) * lurk, dt)
			if think <= 0.0 and not far:
				think = 0.3
				_consider(lure_pos)
				if state == State.CRUISE:
					_consider_intruder()
				if state == State.CRUISE:
					_consider_prey()
		State.GUARD:
			_guard(dt, swim)
		State.HUNT:
			_hunt(dt, swim)
			if think <= 0.0 and state == State.HUNT:
				think = 0.3
				_consider(lure_pos)   # a lure going by can still steal its attention
		State.INTERESTED:
			_steer(lure_pos + view.away_dir() * 22.0, swim * 1.1, dt)
			timer -= dt
			if timer <= 0.0:
				fit = view.fit_for(self)
				if rng.randf() < fit * 1.2:
					state = State.FOLLOW
					timer = rng.randf_range(3.0, 5.5)
				else:
					_lose_interest(2.5)
		State.FOLLOW:
			_steer(lure_pos + view.away_dir() * 14.0, swim * 1.6, dt)
			timer -= dt
			if think <= 0.0:
				think = 0.3
				fit = view.fit_for(self)
				if view.near_angler(lure_pos.x, 60.0) and rng.randf() < 0.22:
					_lose_interest(4.0)
					return
				var p: float = BaitFit.strike_chance(fit, effective_activity(), view.lure_paused(), view.twitched_recently(), view.bait_panicking())
				if rng.randf() < p:
					state = State.NIP if fit < 0.36 else State.STRIKE
			if timer <= 0.0:
				caution = minf(1.0, caution + 0.1)
				_lose_interest(4.0)
		State.STRIKE:
			_steer(lure_pos, swim * 3.4, dt)
			if position.distance_to(lure_pos) < 5.0 and absf(lateral_m) < STRIKE_LATERAL_M:
				state = State.BITE
				view.on_bite(self)
		State.NIP:
			_steer(lure_pos, swim * 3.0, dt)
			if position.distance_to(lure_pos) < 5.0 and absf(lateral_m) < STRIKE_LATERAL_M:
				view.on_nip(self)
				if rng.randf() < 0.45:
					_lose_interest(3.0)
				else:
					state = State.FOLLOW
					timer = rng.randf_range(1.5, 3.0)
		State.BITE:
			# Holding the bait, swimming off slowly with it.
			position = lure_pos
			_face(view.away_dir())
		State.HOOKED:
			pass
		State.SPOOKED:
			_steer(position + (position - lure_pos).normalized() * 50.0 + Vector2(0, 10), swim * 3.0, dt)
			timer -= dt
			if timer <= 0.0:
				state = State.CRUISE
				cooldown = 6.0
				caution = maxf(caution, 0.6)


func _consider(lure_pos: Vector2) -> void:
	if cooldown > 0.0 or not view.lure_available():
		return
	var d := _dist3(lure_pos)
	var act := effective_activity()
	var sight: float = species.sight_range * (0.7 + 0.5 * act) * (0.6 + 0.4 * view.clarity)
	if d > sight:
		return
	fit = _forage_fit(view.fit_for(self), lure_pos)
	# Fast, close lures put cautious fish to flight.
	if caution > 0.45 and d < 24.0 and view.lure_speed_norm() > 0.6 and rng.randf() < caution * 0.5:
		spook()
		return
	if rng.randf() < fit * (0.45 + 0.55 * act) * 0.8 * (0.7 + 0.6 * hunger):
		state = State.INTERESTED
		timer = rng.randf_range(0.5, 1.2)
	else:
		cooldown = 1.5


## Distance to a point on the cast line, counting how far off the line we are.
func _dist3(p: Vector2) -> float:
	var lat_px: float = lateral_m * view.hppm
	return sqrt(position.distance_squared_to(p) + lat_px * lat_px)


## Front-to-back movement: closing on the line to strike, drifting while
## cruising, bolting away from it when spooked.
func _move_lateral(dt: float, swim: float) -> void:
	var mps: float = swim / maxf(1.0, view.hppm)
	var goal := lateral_m
	var speed := mps * 0.3
	match state:
		State.CRUISE:
			if rng.randf() < dt * 0.25:
				_lat_goal = home_lateral + rng.randf_range(-0.6, 0.6)
			goal = _lat_goal
		State.INTERESTED:
			goal = lateral_m * 0.5
			speed = mps * 0.8
		State.FOLLOW:
			goal = 0.0
			speed = mps * 1.2
		State.STRIKE, State.NIP:
			goal = 0.0
			speed = mps * 3.0
		State.BITE, State.HOOKED:
			goal = 0.0
			speed = mps * 4.0
		State.SPOOKED:
			goal = (1.0 if lateral_m >= 0.0 else -1.0) * 3.4
			speed = mps * 2.5
		State.GUARD:
			if is_instance_valid(guard_target):
				goal = guard_target.lateral_m
			speed = mps * 2.5
		State.HUNT:
			if not prey_target.is_empty():
				goal = float(prey_target.lat)
			speed = mps * (3.0 if _burst else 1.3)
	lateral_m = move_toward(lateral_m, goal, speed * dt)


## Matching the forage: a lure that looks like what this fish has been eating, or
## like food that is around it right now, looks better. A territorial fish hits
## anything that comes into its spot.
func _forage_fit(base: float, lure_pos: Vector2) -> float:
	var f := base
	var kind: String = LURE_FORAGE.get(String(view.lure.prey), "")
	if kind != "" and DIET.get(String(species.id), {}).has(kind):
		if kind == last_meal:
			f *= 1.2
		if view.prey and view.prey.count_near(kind, position, 90.0) > 0:
			f *= 1.15
	if territorial and lure_pos.distance_to(home) < GUARD_PX:
		f = maxf(f, 0.45)
	return minf(f, 1.0)


## A territorial fish runs off smaller fish that come into its spot.
func _consider_intruder() -> void:
	if not territorial or cooldown > 0.0:
		return
	for o in view.fish:
		if o == self or not is_instance_valid(o):
			continue
		if o.state != State.CRUISE and o.state != State.HUNT:
			continue
		if o.weight_lb > weight_lb * 0.8:
			continue
		if o.position.distance_to(home) < GUARD_PX and absf(o.lateral_m - lateral_m) < 1.2:
			guard_target = o
			state = State.GUARD
			timer = 2.5
			return


func _guard(dt: float, swim: float) -> void:
	timer -= dt
	if not is_instance_valid(guard_target) or timer <= 0.0 or guard_target.state == State.HOOKED:
		guard_target = null
		_lose_interest(3.0)
		return
	_steer(guard_target.position, swim * 3.0, dt)
	if position.distance_to(guard_target.position) < 10.0:
		guard_target.chased_off(position)
		guard_target = null
		_lose_interest(4.0)
		target = home


## Run off by a bigger fish: bolt away from it, then settle farther out.
func chased_off(from: Vector2) -> void:
	if state == State.HUNT:
		prey_target = {}
	home = view.clamp_to_water(home + Vector2(signf(position.x - from.x) * 40.0, 0))
	spook()


## Near a fish fighting on a line: the closer, the likelier it bolts. Some hold their
## ground. One that goes settles farther off instead of swimming straight back.
func maybe_flee(from: Vector2, from_lat: float, radius: float, chance: float) -> void:
	if state == State.SPOOKED or state == State.HOOKED or _flee_cd > 0.0 or far:
		return
	var lat_px: float = (lateral_m - from_lat) * view.hppm
	var d := sqrt(position.distance_squared_to(from) + lat_px * lat_px)
	if d > radius:
		return
	var near := 1.0 - d / radius
	if rng.randf() > chance * clampf(near * 1.6 + 0.15, 0.0, 1.0) * lerpf(0.7, 1.2, species.wariness):
		return
	prey_target = {}
	guard_target = null
	var side := signf(position.x - from.x)
	if side == 0.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	var to := home + Vector2(side * rng.randf_range(45.0, 100.0), 0)
	if to.x > 30.0 and to.x < view.world_w - 30.0 and view.depth_at_x(to.x) > 0.5:
		home = view.clamp_to_water(to)
	spook()
	timer = rng.randf_range(1.2, 2.4)
	_flee_cd = rng.randf_range(4.0, 8.0)


## A hungry fish looks for food it likes within sight.
func _consider_prey() -> void:
	if cooldown > 0.0 or view.prey == null:
		return
	var act := effective_activity()
	if rng.randf() > hunger * (0.3 + 0.7 * act) * 0.5:
		return
	var diet: Dictionary = DIET.get(String(species.id), {})
	if diet.is_empty():
		return
	var sight: float = species.sight_range * (0.7 + 0.5 * act) * (0.6 + 0.4 * view.clarity)
	var it: Dictionary = view.prey.find(self, diet, sight)
	if it.is_empty():
		return
	prey_target = it
	_burst = false
	state = State.HUNT
	timer = 7.0


## Going after food: rise under a bug and sip it, stalk a baitfish school then
## burst in, nose down onto a crayfish.
func _hunt(dt: float, swim: float) -> void:
	timer -= dt
	if prey_target.is_empty() or not prey_target.alive or timer <= 0.0:
		_end_hunt(2.0)
		return
	var p: Vector2 = prey_target.pos
	var lat_px := (lateral_m - float(prey_target.lat)) * float(view.hppm)
	var d := sqrt(position.distance_squared_to(p) + lat_px * lat_px)
	var kind := String(prey_target.kind)
	match kind:
		"bugs":
			if d > 14.0:
				_steer(p + Vector2(0, 10), swim * 1.0, dt)
			else:
				_steer(p, swim * 2.8, dt)
		"crayfish":
			_steer(p + Vector2(0, -3), swim * (0.8 if d > 18.0 else 1.6), dt)
		_:
			var close := 34.0 if String(species.id) != "chain_pickerel" else 46.0
			if d > close and not _burst:
				_steer(p, swim * 0.9, dt)
			else:
				_burst = true
				_steer(p, swim * 3.6, dt)
			if _burst and d > 80.0:
				_end_hunt(3.0)   # lost them
				return
	if position.distance_to(p) < 6.0 and absf(lateral_m - float(prey_target.lat)) < 0.45:
		var chance: float = CATCH.get(kind, 0.5)
		if String(species.id) == "chain_pickerel":
			chance += 0.25
		if rng.randf() < chance:
			last_meal = kind
			view.prey.eat(prey_target)
			hunger = maxf(0.0, hunger - 0.3)
			_end_hunt(5.0)
		else:
			view.prey.scatter(p, float(prey_target.lat))
			_end_hunt(3.0)


func _end_hunt(cd: float) -> void:
	prey_target = {}
	_burst = false
	if state == State.HUNT:
		_lose_interest(cd)


func _lose_interest(cd: float) -> void:
	state = State.CRUISE
	cooldown = cd
	_wander_t = 0.0


func spook() -> void:
	view.on_spook(self)
	_lat_goal = home_lateral
	state = State.SPOOKED
	timer = 2.5
	caution = minf(1.0, caution + 0.4)


func missed() -> void:
	caution = minf(1.0, caution + 0.35)
	if rng.randf() < 0.5:
		spook()
	else:
		_lose_interest(3.0)


func _steer(to: Vector2, speed: float, dt: float) -> void:
	var desired := (to - position)
	if desired.length() > 1.0:
		desired = desired.normalized() * speed
	else:
		desired = Vector2.ZERO
	vel = vel.lerp(desired, clampf(dt * 4.0, 0.0, 1.0))
	var was := position
	position += vel * dt
	if state == State.SPOOKED and view.depth_at_x(position.x) < minf(0.5, view.depth_at_x(was.x)):
		position.x = was.x   # bolting doesn't run it up the bank
		vel.x = 0.0
	position = view.clamp_to_water(position)
	if absf(vel.x) > 2.0:
		_face(Vector2(vel.x, 0))


func _face(dir: Vector2) -> void:
	# Sprites face left; flip when moving right.
	sprite.flip_h = dir.x > 0.0
