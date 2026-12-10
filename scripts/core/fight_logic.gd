class_name FightLogic
extends RefCounted
## The tug of war after a hookset. Pure logic: feed it input every frame and
## read back tension, distance and events. No nodes, so it is easy to test.
##
## Tension is in pounds against the line's strength. Drag caps tension by
## letting line slip, so the fish takes line instead of breaking it. If drag is
## set above the line's strength, a hard surge can snap it.

enum Mode { PULL, RUN, SHAKE, JUMP, DIVE }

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

const SLACK_FRAC := 0.08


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
	_pick_mode()


func drag_lb() -> float:
	return drag_frac * line_strength_lb


func tension_frac() -> float:
	return tension_lb / line_strength_lb


func is_jumping() -> bool:
	return mode == Mode.JUMP


## reel: 0..1. rod_action: the player pressed the rod button this frame.
## Returns "", "jump", "snap", "thrown", "torn", "bitten" or "landed".
func step(dt: float, reel: float, rod_action: bool) -> String:
	if finished:
		return ""
	t += dt
	var event := ""
	mode_t -= dt
	if mode_t <= 0.0:
		event = _pick_mode()

	var fish_force := fish_pull_lb * (0.1 + 0.9 * stamina) * _mode_mult()
	var reel_force := reel * rod_power * line_strength_lb * 1.1
	# The fish's share of the load rises a little when you reel against it.
	var fish_part := fish_force * (0.55 + 0.25 * reel)
	var target := fish_part + reel_force
	# Stretchy line smooths spikes; braid passes them straight through.
	var response := 5.0 + (1.0 - line_stretch) * 12.0
	tension_lb = lerpf(tension_lb, target, clampf(dt * response, 0.0, 1.0))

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
		distance_m -= dt * gain

	# The fish tires from pulling against the line; it recovers on slack.
	var cap := minf(fish_pull_lb, line_strength_lb)
	var effort := 0.4 + tension_lb / maxf(0.5, cap)
	var drain := 0.06 * effort * (1.5 if mode == Mode.RUN else 1.0) / stamina_mult
	if tension_lb < fish_pull_lb * 0.2:
		drain = -0.02
	stamina = clampf(stamina - drain * dt, 0.0, 1.0)

	# Jumps: lower the rod in time or the hook can be thrown.
	if mode == Mode.JUMP and jump_window > 0.0:
		if rod_action:
			jump_saved = true
		jump_window -= dt
		if jump_window <= 0.0 and not jump_saved:
			if rng.randf() < 0.4:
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

	if distance_m <= 0.6:
		if stamina > 0.45:
			distance_m = 1.2
			mode = Mode.RUN
			mode_t = 1.2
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
	return 0.8


func _pick_mode() -> String:
	var e := ""
	var weights := {
		Mode.PULL: 1.0,
		Mode.RUN: run_chance * (0.4 + stamina),
		Mode.SHAKE: headshake * 0.8,
		Mode.JUMP: jump_chance * stamina if distance_m > 2.0 else 0.0,
		Mode.DIVE: dive * 0.8,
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
	match mode:
		Mode.RUN:
			mode_t = rng.randf_range(0.9, 1.8)
		Mode.SHAKE:
			mode_t = rng.randf_range(0.7, 1.3)
		Mode.JUMP:
			mode_t = 0.9
			jump_window = 0.65
			jump_saved = false
			e = "jump"
		Mode.DIVE:
			mode_t = rng.randf_range(1.0, 1.8)
		_:
			mode_t = rng.randf_range(0.8, 2.2)
	return e
