class_name FishActor
extends Node2D
## One fish in the side view. A small state machine driven by the bait-fit
## score: cruise, interested, follow, strike or nip, bite, hooked, spooked.

enum State { CRUISE, INTERESTED, FOLLOW, STRIKE, NIP, BITE, HOOKED, SPOOKED }

var view   # UnderwaterView (untyped to avoid a cyclic class reference)
var species: FishSpecies
var weight_lb := 1.0
var length_in := 10.0
var home := Vector2.ZERO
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


func effective_activity() -> float:
	return clampf(activity * (1.0 - caution * 0.7), 0.02, 1.0)


func is_engaged() -> bool:
	return state in [State.INTERESTED, State.FOLLOW, State.STRIKE, State.NIP]


func tick(dt: float) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	caution = maxf(0.0, caution - dt * 0.01)
	think -= dt
	var lure_pos: Vector2 = view.bait_point()
	var swim := species.swim_speed
	match state:
		State.CRUISE:
			_wander_t -= dt
			if _wander_t <= 0.0 or position.distance_to(target) < 3.0:
				_wander_t = rng.randf_range(1.5, 4.0)
				target = view.clamp_to_water(home + Vector2(rng.randf_range(-36, 36), rng.randf_range(-14, 14)))
			_steer(target, swim * (0.25 + 0.35 * activity), dt)
			if think <= 0.0:
				think = 0.3
				_consider(lure_pos)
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
			if position.distance_to(lure_pos) < 5.0:
				state = State.BITE
				view.on_bite(self)
		State.NIP:
			_steer(lure_pos, swim * 3.0, dt)
			if position.distance_to(lure_pos) < 5.0:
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
	var d := position.distance_to(lure_pos)
	var act := effective_activity()
	var sight: float = species.sight_range * (0.7 + 0.5 * act) * (0.6 + 0.4 * view.clarity)
	if d > sight:
		return
	fit = view.fit_for(self)
	# Fast, close lures put cautious fish to flight.
	if caution > 0.45 and d < 24.0 and view.lure_speed_norm() > 0.6 and rng.randf() < caution * 0.5:
		spook()
		return
	if rng.randf() < fit * (0.45 + 0.55 * act) * 0.8:
		state = State.INTERESTED
		timer = rng.randf_range(0.5, 1.2)
	else:
		cooldown = 1.5


func _lose_interest(cd: float) -> void:
	state = State.CRUISE
	cooldown = cd
	_wander_t = 0.0


func spook() -> void:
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
	position += vel * dt
	position = view.clamp_to_water(position)
	if absf(vel.x) > 2.0:
		_face(Vector2(vel.x, 0))


func _face(dir: Vector2) -> void:
	# Sprites face left; flip when moving right.
	sprite.flip_h = dir.x > 0.0
