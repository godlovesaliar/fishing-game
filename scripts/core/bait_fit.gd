class_name BaitFit
extends RefCounted
## How well a lure or bait matches what a fish wants right now (0..1).
## Pure functions so they are easy to tune and test.

## speed_norm: the lure's current speed, 0 (still) .. 1 (burned).
## depth_gap_m: vertical distance between the fish and the lure.
static func score(sp: FishSpecies, lure: LureData, line: LineData, activity: float,
		clarity: float, speed_norm: float, depth_gap_m: float, bait_alive: bool = true, leader: bool = false) -> float:
	var prey := float(sp.diet.get(lure.prey, 0.0))
	var size := float(sp.size_prefs.get(lure.size, 0.3))
	var color := _color_fit(sp, lure.color_tag, clarity)
	var action := 0.0
	if lure.is_live_bait:
		# Live bait is strongest when fish are sluggish.
		action = (0.95 - activity * 0.15) if bait_alive else 0.55
	else:
		var wanted := 0.15 + activity * 0.75
		action = 1.0 - clampf(absf(speed_norm - wanted) * 1.3, 0.0, 1.0)
		if lure.depth_zone == "topwater" and activity < 0.4:
			action *= 0.6
	var fit := prey * 0.4 + size * 0.25 + action * 0.25 + color * 0.1
	if lure.is_live_bait:
		fit += 0.08
	# Fish will rise or drop a few meters for a meal, farther when active.
	var reach := 1.5 + activity * 3.0
	fit *= clampf(1.0 - (absf(depth_gap_m) - 0.5) / reach, 0.0, 1.0)
	# Visible line in clear water puts wary fish off.
	if line:
		fit -= (line.visibility + (0.25 if leader else 0.0)) * sp.wariness * clarity * 0.3   # a wire leader shows too
	return clampf(fit, 0.0, 1.0)


static func _color_fit(sp: FishSpecies, color: String, clarity: float) -> float:
	var base := float(sp.color_prefs.get(color, 0.5))
	# Clear water favors natural and metallic; stained favors bright and dark.
	var water := 0.5
	match color:
		"natural", "metallic":
			water = lerpf(0.5, 1.0, clarity)
		"bright", "dark":
			water = lerpf(1.0, 0.6, clarity)
	return base * water


## Chance (per decision tick) that an interested fish commits to a strike.
static func strike_chance(fit: float, activity: float, paused: bool, twitched: bool, live_panic: bool) -> float:
	var p := fit * fit * (0.25 + activity * 0.35)
	if paused:
		p += 0.12 * (1.0 - activity) * fit   # sluggish fish hit a lure that stops
	if twitched:
		p += 0.18 * fit                       # reaction strike
	if live_panic:
		p += 0.15 * fit
	return clampf(p, 0.0, 0.9)
