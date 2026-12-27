class_name FightLogic
extends RefCounted
## The tug of war after a hookset. Pure logic: feed it input every frame and
## read back tension, distance and events. No nodes, so it is easy to test.
##
## Tension is in pounds against the line's strength. Drag caps tension by
## letting line slip, so the fish takes line instead of breaking it. If drag is
## set above the line's strength, a hard surge can snap it.
##
## The rod: `rod_in` is where the player holds it (right stick), in the fish's
## terms: x + swept back away from the fish / - pointed at it, y + held high /
## - held low. `rod` follows it smoothly, so rolling the stick sweeps the rod.
## Pulling the rod against the way the fish swims (`heading`) wears it out fast
## but loads the line; lifting gains a little line and pulls a fish off the
## bottom; dropping the rod low or pointing it at the fish eases the load.

enum Mode { PULL, RUN, SHAKE, JUMP, DIVE, CHARGE }

# Setup
var line_strength_lb := 8.0
var line_stretch := 0.5
var drag_frac := 0.7
var rod_power := 0.5           # fraction of line strength at full reel
var reel_speed_m := 1.8
var hook := "treble"
var fish_pull_lb := 4.0
var stamina_mult := 1.0
var jump_chance := 0.0
var headshake := 0.3
var run_chance := 0.3
var dive := 0.2
var soft_mouth := false
var drag_quality := 0.5        # reel: a smooth drag lets less of a surge through
var sharp_teeth := false       # the fish can bite through the line...
var bite_proof := false        # ...unless there's a wire leader or heavy line
var bite_t := 0.0

# State
var distance_m := 12.0
var start_distance_m := 12.0
## Where the fish is landed (metres from the angler): the water's edge when fishing
## from the bank, 0 in a boat.
var land_m := 0.0
var under_ice := false         # no jumping
var stamina := 1.0
var tension_lb := 0.0
var mode: Mode = Mode.PULL
var mode_t := 1.0
var slipping := false
var slack_t := 0.0
var high_t := 0.0
var jump_window := 0.0
var jump_saved := false
var finished := false
var t := 0.0
var rng := RandomNumberGenerator.new()

# The rod and the fish's direction
var rod_in := Vector2.ZERO      # where the stick holds the rod (see top)
var rod := Vector2.ZERO         # where the rod is now
var rod_vel := Vector2.ZERO
var heading := Vector2(1, 0)    # where the fish swims: x + away from the angler, y + up
var _head_goal := Vector2(1, 0)
var against := 0.0              # -1 rod pulling the way it swims .. +1 straight against it
var pressure := 0.0             # 0..1 how hard the rod is working the fish, against it
var ease := 0.0                 # 0..1 rod dropped / pointed at the fish
var second_wind := true         # a spent fish can find one more burst
var steer_t := 0.0              # seconds of good rod work (for tips / tests)

const SLACK_FRAC := 0.08
const ROD_SPEED := 3.2          # stick units per second the rod sweeps
const ROD_PULL := 0.5           # extra load (x line strength x rod power) at full rod pressure
const PUMP_M := 0.75            # line gained per unit of rod lifted (a full sweep up is ~1.5 m)
const BASE_DRAIN := 0.022       # stamina per second at a working load, reel only


func setup(sp: FishSpecies, weight_lb: float, rod: RodData, line: LineData, lure_hook: String, drag: float, dist_m: float) -> void:
	var avg := (sp.min_weight_lb + sp.max_weight_lb) * 0.35
	var ratio := weight_lb / maxf(0.1, avg)
	fish_pull_lb = sp.pull_lb * pow(ratio, 0.7)
	stamina_mult = sp.stamina * (0.7 + 0.3 * clampf(ratio, 0.3, 3.0))
	jump_chance = sp.jump_chance
	headshake = sp.headshake
	run_chance = sp.run_chance
	dive = sp.dive
	soft_mouth = sp.soft_mouth
	line_strength_lb = line.strength_lb
	line_stretch = line.stretch
	rod_power = rod.power
	reel_speed_m = rod.reel_speed
	hook = lure_hook
	drag_frac = drag
	distance_m = dist_m
	start_distance_m = dist_m
	stamina = 1.0
	tension_lb = fish_pull_lb * 0.6
	second_wind = true
	_pick_mode()


func drag_lb() -> float:
	return drag_frac * line_strength_lb


func tension_frac() -> float:
	return tension_lb / line_strength_lb


func is_jumping() -> bool:
	return mode == Mode.JUMP


## The rod's pull on the fish, in the fish's terms (x + away from the angler, y + up):
## swept back drags it in, held high lifts it up and in.
func rod_pull() -> Vector2:
	var back := maxf(rod.x, 0.0)
	var up := maxf(rod.y, 0.0)
	return Vector2(-back - 0.5 * up, up)


## reel: 0..1. rod_action: the player pressed the rod button this frame (bows
## to a jump; holding the rod low does the same). Set `rod_in` before calling.
## Returns "", "jump", "surge", "snap", "thrown", "torn", "bitten" or "landed".
func step(dt: float, reel: float, rod_action: bool) -> String:
	if finished:
		return ""
	t += dt
	var event := ""
	mode_t -= dt
	if mode_t <= 0.0:
		event = _pick_mode()

	# the rod sweeps toward where it's held; the fish turns toward where it wants to go
	var prev_rod := rod
	rod = rod.move_toward(rod_in.limit_length(1.0), ROD_SPEED * dt)
	rod_vel = (rod - prev_rod) / maxf(dt, 0.0001)
	heading = heading.lerp(_head_goal, clampf(dt * 3.0, 0.0, 1.0)).normalized()
	var pull := rod_pull()
	var pm := minf(1.0, pull.length())
	against = -pull.normalized().dot(heading) if pm > 0.05 else 0.0
	ease = clampf(maxf(-rod.y, -rod.x), 0.0, 1.0)
	pressure = pm * maxf(against, 0.0)

	var fish_force := fish_pull_lb * (0.15 + 0.85 * stamina) * _mode_mult()
	var reel_force := reel * rod_power * line_strength_lb * 1.1
	# The fish's share of the load rises a little when you reel against it.
	var fish_part := fish_force * (0.55 + 0.25 * reel)
	# Rod pressure loads the line, most of all when it pulls against the fish.
	var rod_force := pm * rod_power * line_strength_lb * ROD_PULL * (0.5 + 0.5 * maxf(against, 0.0))
	var target := (fish_part + reel_force + rod_force) * (1.0 - 0.5 * ease)
	# Stretchy line smooths spikes; braid passes them straight through.
	var response := 5.0 + (1.0 - line_stretch) * 12.0
	tension_lb = lerpf(tension_lb, target, clampf(dt * response, 0.0, 1.0))
	# Dropping the rod quickly throws a moment of slack into the line.
	if rod_vel.y < 0.0:
		tension_lb *= clampf(1.0 + rod_vel.y * dt * 1.2, 0.0, 1.0)

	slipping = false
	var dl := drag_lb()
	if tension_lb > dl:
		slipping = true
		var excess := tension_lb - dl
		tension_lb = dl + excess * lerpf(0.35, 0.08, drag_quality)   # a rough drag lets more of the spike through
		# Only the fish pulling past the drag takes line; reeling into a
		# slipping drag just spins the spool.
		if fish_part > dl:
			distance_m += dt * (0.5 + (fish_part - dl) / maxf(1.0, fish_pull_lb) * 2.0)
	else:
		var gain := reel * reel_speed_m * (1.0 - 0.65 * fish_force / maxf(0.01, fish_force + reel_force))
		# Reeling as the rod comes down takes up the line the lift won.
		if rod_vel.y < -0.2:
			gain *= 1.4
		distance_m -= dt * gain
		# Lifting the rod drags the fish in a little: a pump.
		if rod_vel.y > 0.0:
			var give := fish_force / maxf(0.01, fish_force + rod_power * line_strength_lb)
			distance_m -= rod_vel.y * dt * PUMP_M * (1.0 - 0.7 * give)
	# A charging fish swims at you; a running one takes line off a lowered rod.
	if mode == Mode.CHARGE:
		distance_m -= dt * (0.8 + 1.4 * stamina)
	elif ease > 0.0 and heading.x > 0.2:
		distance_m += dt * ease * heading.x * 0.7

	# The fish tires from pulling against the line, and far faster when the rod
	# steers it against the way it wants to go. It recovers on slack, and sulking
	# on the bottom.
	var cap := minf(fish_pull_lb, line_strength_lb)
	var effort := 0.3 + tension_lb / maxf(0.5, cap)
	var steer := 1.0 + 3.2 * pressure
	if pm > 0.05 and against < -0.3:
		steer *= 0.6
	var drain := BASE_DRAIN * effort * steer * (1.4 if mode == Mode.RUN else 1.0) / stamina_mult
	if tension_lb < fish_pull_lb * 0.2:
		drain = -0.03
	if mode == Mode.DIVE and rod.y < 0.3:
		drain -= 0.025
	stamina = clampf(stamina - drain * dt, 0.0, 1.0)
	if pressure > 0.4:
		steer_t += dt
	# One last burst from a fish that looked beaten.
	if second_wind and stamina < 0.18:
		second_wind = false
		if rng.randf() < 0.65:
			stamina = 0.45
			mode = Mode.RUN
			mode_t = rng.randf_range(1.0, 1.8)
			_head_goal = Vector2(1.0, rng.randf_range(-0.4, 0.1)).normalized()
			event = "surge"

	# Jumps: lower the rod in time or the hook can be thrown.
	if mode == Mode.JUMP and jump_window > 0.0:
		if rod_action or rod.y < -0.4:
			jump_saved = true
		jump_window -= dt
		if jump_window <= 0.0 and not jump_saved:
			# a rod held high against a jumping fish gives it something to throw against
			if rng.randf() < (0.6 if rod.y > 0.5 else 0.4):
				return _finish("thrown")

	# Slack line lets the fish throw the hook.
	if tension_lb < line_strength_lb * SLACK_FRAC:
		slack_t += dt
	else:
		slack_t = maxf(0.0, slack_t - dt * 2.0)
	var slack_limit := 2.6 if hook == "circle" else 1.6
	if slack_t > slack_limit:
		return _finish("thrown")

	# Soft mouths tear when held too hard.
	if soft_mouth and tension_lb > line_strength_lb * 0.6:
		high_t += dt
		if high_t > 1.2:
			return _finish("torn")
	else:
		high_t = maxf(0.0, high_t - dt)

	if tension_lb > line_strength_lb:
		return _finish("snap")

	# Teeth: a head-shaking or running pickerel can saw through light line.
	if sharp_teeth and not bite_proof:
		var risk := 0.06 if mode == Mode.SHAKE else (0.02 if mode == Mode.RUN else 0.003)
		if rng.randf() < risk * dt:
			return _finish("bitten")

	if distance_m <= land_m + 0.6:
		if stamina > 0.3:
			# a fish with fight left bolts at the sight of the boat / bank
			distance_m = land_m + 1.2
			mode = Mode.RUN
			mode_t = 1.2
			_head_goal = Vector2(1.0, rng.randf_range(-0.6, 0.0)).normalized()
		else:
			return _finish("landed")
	distance_m = minf(distance_m, start_distance_m + 25.0)
	return event


func _finish(e: String) -> String:
	finished = true
	return e


func _mode_mult() -> float:
	match mode:
		Mode.RUN:
			return 1.7
		Mode.SHAKE:
			return 1.0 + 0.7 * sin(t * 20.0)
		Mode.JUMP:
			return 1.25
		Mode.DIVE:
			return 1.35
		Mode.CHARGE:
			return 0.2
	return 0.8


func _pick_mode() -> String:
	var e := ""
	var weights := {
		Mode.PULL: 0.8,
		Mode.RUN: run_chance * (0.5 + stamina) * 1.2,
		Mode.SHAKE: headshake * 0.8,
		Mode.JUMP: jump_chance * stamina if distance_m - land_m > 2.0 and not under_ice else 0.0,
		Mode.DIVE: dive * 0.9,
		Mode.CHARGE: (run_chance + 0.2) * 0.45 * stamina if distance_m - land_m > 3.0 else 0.0,
	}
	var total := 0.0
	for k in weights:
		total += weights[k]
	var r := rng.randf() * total
	for k in weights:
		r -= weights[k]
		if r <= 0.0:
			mode = k
			break
	# where it heads: x + away from the angler, y + up
	match mode:
		Mode.RUN:
			mode_t = rng.randf_range(0.9, 1.8)
			_head_goal = Vector2(1.0, rng.randf_range(-0.35, 0.15))
		Mode.SHAKE:
			mode_t = rng.randf_range(0.7, 1.3)
			_head_goal = Vector2(rng.randf_range(-0.2, 0.3), 0.5)
		Mode.JUMP:
			mode_t = 0.9
			jump_window = 0.65
			jump_saved = false
			e = "jump"
			_head_goal = Vector2(0.3, 1.0)
		Mode.DIVE:
			mode_t = rng.randf_range(1.0, 1.8)
			_head_goal = Vector2(0.35, -1.0)
		Mode.CHARGE:
			mode_t = rng.randf_range(0.8, 1.4)
			_head_goal = Vector2(-1.0, rng.randf_range(-0.1, 0.3))
			e = "charge"
		_:
			mode_t = rng.randf_range(0.6, 1.6)
			_head_goal = Vector2(rng.randf_range(-0.3, 1.0), rng.randf_range(-0.6, 0.5))
	_head_goal = _head_goal.normalized()
	return e
