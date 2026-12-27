class_name FishPopulation
extends RefCounted
## The fish living in the lake, in map coordinates. Each day the lake is
## stocked from habitat (depth band and cover preference per species); the
## fish then stay put, drifting a little around a home spot, so casting the
## same way twice shows the same fish. A cast's side view shows the fish in a
## fixed band either side of the cast line. Wherever a fish ends up during a cast
## is written back (settle), so a cast a few degrees over shows it where it was;
## it then wanders back to its home spot over RETURN_MIN game minutes.

## Chance per water tile and species of a school, times spawn weight and habitat.
const SCHOOL_CHANCE := 0.12
const DRIFT_PX := 7.0          # how far a fish wanders from home
const SPOOK_PX := 40.0         # how far a spooked fish moves off
const RETURN_MIN := 30.0       # game minutes for a moved fish to drift back home

var fish: Array[Dictionary] = []   # {species, weight, home, depth, phase}
## Food in the lake, rolled each day like the fish: schools of baitfish (golden
## shiners, killifish) in open water and along weed edges, crayfish on rock and
## wood, bugs on the surface over lilies, weeds and the shallow edges.
var prey: Array[Dictionary] = []   # {kind, home, depth, n, phase}
const SHINER_CHANCE := 0.035       # per open or weedy tile
const CRAY_CHANCE := 0.3           # per rock or wood tile
## Smelt: baitfish of deep cold water, down where it stays cold in summer (kind "shiners",
## marked "smelt"; only the fish want them).
const SMELT_CHANCE := 0.03         # per tile this deep
const SMELT_MIN_M := 10.0
const BUG_CHANCE := 0.07           # per lily, weed or shallow tile
var day := -1


func generate(lake: LakeMap, data: MapData, p_day: int, season: int) -> void:
	day = p_day
	fish.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([String(data.id), p_day])
	var no_fish: Array = lake.spots.filter(func(sp): return String(sp.kind) == "wetland")   # (shallow, dries out: crayfish and shiners only)
	# the 'Gwam with its herring back (story mode): more fish, and bigger ones
	var boost: bool = Story.gwam_boost()
	var school_k := SCHOOL_CHANCE * (Story.BOOST_SCHOOLS if boost else 1.0)
	var weight_k: float = Story.BOOST_WEIGHT if boost else 1.0
	for y in lake.height:
		for x in lake.width:
			var t := Vector2i(x, y)
			if not lake.is_water(t):
				continue
			if no_fish.any(func(sp): return _in_ellipse(Vector2(t) + Vector2(0.5, 0.5), sp)):
				continue
			var d := lake.depth_at_tile(t)
			var cover := _cover_near(lake, t)
			for i in data.species.size():
				var sp: FishSpecies = data.species[i]
				var weight := data.spawn_weights[i] if i < data.spawn_weights.size() else 1.0
				if lake.state == "thin" and sp.id == &"northern_pike":
					weight *= Story.PIKE_BOOST   # (Onota's lanes open up once the weeds are knocked back)
				var band := sp.depth_band(season)
				if rng.randf() >= weight * habitat(sp, band, d, cover) * school_k:
					continue
				var n := rng.randi_range(sp.school_size.x, sp.school_size.y)
				for k in n:
					var home := LakeMap.tile_center(t) + Vector2(rng.randf_range(-7, 7), rng.randf_range(-7, 7))
					var dm := clampf(rng.randf_range(band.x, band.y), 0.4, maxf(0.5, d - 0.3))
					fish.append({
						"species": sp,
						"weight": sp.roll_weight(rng) * weight_k,
						"home": home,
						"depth": dm,
						"phase": rng.randf() * TAU,
					})
	_generate_prey(lake, rng)
	var hs: String = Story.herring_season()
	if hs != "":
		_add_herring(lake, data, rng, hs == "young", weight_k)
	if Story.charted_here():
		_add_rock_fish(lake, data, rng)
	# The map's legendary fish lives in its spot (until caught that day), once the story
	# lets it (Story.legend_here: never in Free Fish; the Grindle once the herring are back).
	if data.legend_species and Story.legend_here():
		fish.append({
			"species": data.legend_species,
			"weight": data.legend_weight_lb,
			"home": LakeMap.tile_center(data.legend_tile),
			"depth": data.legend_depth_m,
			"phase": 0.0,
			"legend": data.legend_name,
		})


## Where a fish is right now (slow drift around its home with the clock, or on
## its way back home from where a cast left it).
func pos_of(r: Dictionary) -> Vector2:
	var t := WorldClock.minutes / 40.0 + float(r.phase)
	var at_home := Vector2(r.home) + Vector2(sin(t * 1.3), cos(t * 0.9)) * DRIFT_PX
	if not r.has("spot"):
		return at_home
	return Vector2(r.spot).lerp(at_home, _return_k(r))


## How deep a fish is right now (meters), easing back to its usual depth.
func depth_of(r: Dictionary) -> float:
	if not r.has("spot"):
		return float(r.depth)
	return lerpf(float(r.spot_depth), float(r.depth), _return_k(r))


## Records where a fish was when a cast ended (map px and depth in meters).
func settle(r: Dictionary, pos: Vector2, depth_m: float) -> void:
	r.spot = pos
	r.spot_depth = depth_m
	r.spot_t = WorldClock.minutes


func _return_k(r: Dictionary) -> float:
	var since := WorldClock.minutes - float(r.spot_t)
	if since < 0.0:
		since += 24.0 * 60.0
	return smoothstep(0.0, 1.0, since / RETURN_MIN)


## Fish within half_width px of the line from `origin` along `dir` (unit), from
## min_px to max_px out. Returns [{rec, along, lateral}], nearest to the line first.
func in_corridor(origin: Vector2, dir: Vector2, min_px: float, max_px: float, half_width: float, cap: int) -> Array:
	var out: Array = []
	var side := Vector2(-dir.y, dir.x)
	for r in fish:
		var rel := pos_of(r) - origin
		var along := rel.dot(dir)
		var lateral := rel.dot(side)
		if along >= min_px and along <= max_px and absf(lateral) <= half_width:
			out.append({"rec": r, "along": along, "lateral": lateral})
	out.sort_custom(func(a, b): return absf(a.lateral) < absf(b.lateral))
	return out.slice(0, cap)


func _generate_prey(lake: LakeMap, rng: RandomNumberGenerator) -> void:
	prey.clear()
	for y in lake.height:
		for x in lake.width:
			var t := Vector2i(x, y)
			if not lake.is_water(t):
				continue
			var d := lake.depth_at_tile(t)
			var cv := lake.cover_at_tile(t)
			var c := LakeMap.tile_center(t)
			if d >= 0.9 and (cv == "" or cv == "weeds") and rng.randf() < SHINER_CHANCE:
				prey.append({"kind": "shiners", "home": c + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)),
					"depth": rng.randf_range(0.4, clampf(d - 0.4, 0.5, 2.5)), "n": rng.randi_range(6, 12), "phase": rng.randf() * TAU})
			if d >= SMELT_MIN_M and rng.randf() < SMELT_CHANCE:
				prey.append({"kind": "shiners", "smelt": true, "home": c + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)),
					"depth": rng.randf_range(8.0, minf(d - 0.6, 14.0)), "n": rng.randi_range(10, 16), "phase": rng.randf() * TAU})
			if ((cv == "rock" or cv == "wood") and rng.randf() < CRAY_CHANCE) or (cv == "" and d < 2.0 and rng.randf() < 0.01):
				prey.append({"kind": "crayfish", "home": c + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)),
					"depth": d, "n": rng.randi_range(1, 2), "phase": rng.randf() * TAU})
			if (cv == "lily" or cv == "weeds" or d <= 1.0) and rng.randf() < BUG_CHANCE:
				prey.append({"kind": "bugs", "home": c + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)),
					"depth": 0.0, "n": rng.randi_range(2, 4), "phase": rng.randf() * TAU})


## The 'Gwam's herring (Story.herring_season): big schools in the dam basin, at the herring
## spot and up the old channel in spring, smaller schools of the young ones in fall. They're
## baitfish to the fish (kind "shiners", marked "herring") but never bait or a bite, and the
## big fish crowd in after them: some schools bring a few predators along.
const HERRING_REACH := 14
const HERRING_CHANCE := {"run": 0.1, "young": 0.06}
const HERRING_PREDATORS := 0.35


func _add_herring(lake: LakeMap, data: MapData, rng: RandomNumberGenerator, young: bool, weight_k: float) -> void:
	var chance: float = HERRING_CHANCE["young" if young else "run"]
	var hunters: Array = []
	for i in data.species.size():
		var sp: FishSpecies = data.species[i]
		if float(FishActor.DIET.get(String(sp.id), {}).get("shiners", 0.0)) >= 0.8:
			hunters.append(sp)
	var done := {}
	for c in Story.HERRING_SPOTS:
		var ct := Vector2i(c)
		for y in range(ct.y - HERRING_REACH, ct.y + HERRING_REACH + 1):
			for x in range(ct.x - HERRING_REACH, ct.x + HERRING_REACH + 1):
				var t := Vector2i(x, y)
				if done.has(t) or not lake.in_bounds(t) or not lake.is_water(t):
					continue
				done[t] = true
				var d := lake.depth_at_tile(t)
				if d < 0.8 or Vector2(t).distance_to(Vector2(ct)) > HERRING_REACH or rng.randf() >= chance:
					continue
				var home := LakeMap.tile_center(t) + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
				var depth := rng.randf_range(0.4, clampf(d - 0.3, 0.5, 2.0))
				prey.append({"kind": "shiners", "herring": true, "young": young, "home": home, "depth": depth,
					"n": rng.randi_range(8, 14) if young else rng.randi_range(12, 18), "phase": rng.randf() * TAU})
				if hunters.is_empty() or rng.randf() >= HERRING_PREDATORS:
					continue
				var sp: FishSpecies = hunters[rng.randi() % hunters.size()]
				for k in rng.randi_range(1, 3):
					fish.append({
						"species": sp,
						"weight": sp.roll_weight(rng) * weight_k,
						"home": home + Vector2(rng.randf_range(-8, 8), rng.randf_range(-8, 8)),
						"depth": clampf(depth + rng.randf_range(-0.3, 0.5), 0.4, maxf(0.5, d - 0.3)),
						"phase": rng.randf() * TAU,
					})


## Long Pond once it's charted (Story.charted_here): the buoyed rocks hold extra schools,
## and the fish on them run bigger.
const ROCK_FISH := [&"largemouth", &"black_crappie", &"yellow_perch", &"white_perch", &"chain_pickerel"]
const ROCK_SCHOOLS := Vector2i(3, 5)
const ROCK_RING := 4.0         # tiles round the rock
const ROCK_WEIGHT := 1.18


func _add_rock_fish(lake: LakeMap, data: MapData, rng: RandomNumberGenerator) -> void:
	var kinds: Array = data.species.filter(func(sp): return StringName(sp.id) in ROCK_FISH)
	if kinds.is_empty():
		return
	for r in Story.lake_rocks:
		for i in rng.randi_range(ROCK_SCHOOLS.x, ROCK_SCHOOLS.y):
			var at: Vector2 = r[0] + Vector2.from_angle(rng.randf() * TAU) * (float(r[1]) + 0.4 + rng.randf() * ROCK_RING)
			var t := Vector2i(at.floor())
			var d := lake.depth_at_tile(t)
			if not lake.is_water(t) or d < 0.8:
				continue
			var sp: FishSpecies = kinds[rng.randi() % kinds.size()]
			for k in rng.randi_range(1, 3):
				fish.append({
					"species": sp,
					"weight": sp.roll_weight(rng) * ROCK_WEIGHT,
					"home": at * LakeMap.TILE + Vector2(rng.randf_range(-7, 7), rng.randf_range(-7, 7)),
					"depth": rng.randf_range(0.4, maxf(0.5, d - 0.3)),
					"phase": rng.randf() * TAU,
				})


## Where a bit of food is now: baitfish schools roam wide, the rest stay close.
func prey_pos_of(r: Dictionary) -> Vector2:
	var t := WorldClock.minutes / 25.0 + float(r.phase)
	var reach := 24.0 if r.kind == "shiners" else 5.0
	return Vector2(r.home) + Vector2(sin(t * 0.7), cos(t * 0.5)) * reach


## Bugs are thick on the water at dawn and dusk, thin at midday, few at night.
func bug_activity() -> float:
	var h := WorldClock.hour()
	if h < 4.5 or h > 21.5:
		return 0.15
	var dawn := 1.0 - clampf(absf(h - 6.5) / 2.0, 0.0, 1.0)
	var dusk := 1.0 - clampf(absf(h - 19.5) / 2.0, 0.0, 1.0)
	return maxf(0.4, maxf(dawn, dusk))


## Food within half_width px of the cast line, like in_corridor.
func prey_in_corridor(origin: Vector2, dir: Vector2, min_px: float, max_px: float, half_width: float) -> Array:
	var out: Array = []
	var side := Vector2(-dir.y, dir.x)
	for r in prey:
		if int(r.n) <= 0:
			continue
		var rel := prey_pos_of(r) - origin
		var along := rel.dot(dir)
		var lateral := rel.dot(side)
		if along >= min_px and along <= max_px and absf(lateral) <= half_width:
			out.append({"rec": r, "along": along, "lateral": lateral})
	return out


func eat_prey(r: Dictionary) -> void:
	r.n = maxi(0, int(r.n) - 1)


func remove(r: Dictionary) -> void:
	fish.erase(r)


## A spooked fish leaves for somewhere nearby, away from the angler.
func spook(r: Dictionary, away: Vector2, lake: LakeMap) -> void:
	var to := Vector2(r.home) + away.normalized() * SPOOK_PX
	if lake.is_water(LakeMap.to_tile(to)):
		r.home = to
	r.erase("spot")   # it bolts straight off rather than easing back


static func habitat(sp: FishSpecies, band: Vector2, depth_m: float, cover: String) -> float:
	if depth_m < 0.4:
		return 0.0
	var lo := 0.3
	var hi := depth_m - 0.2
	var overlap := minf(hi, band.y) - maxf(lo, band.x)
	var depth_fit := clampf(overlap / maxf(0.5, band.y - band.x), 0.0, 1.0)
	if depth_fit <= 0.0:
		if sp.keeps_deep:
			return 0.0
		depth_fit = 0.12
	var key := cover if cover != "" else "open"
	if key == "jeep":
		key = "wood"   # the sunken jeep holds fish like a big snag
	if key == "dock_edge":
		return depth_fit * float(sp.cover_prefs.get("dock", 0.3)) * 0.8
	return depth_fit * float(sp.cover_prefs.get(key, 0.3))


static func _cover_near(lake: LakeMap, t: Vector2i) -> String:
	var c := lake.cover_at_tile(t)
	if c == "":
		for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if lake.cover_at_tile(t + n) == "dock":
				return "dock_edge"
	return c


static func _in_ellipse(p: Vector2, sp: Dictionary) -> bool:
	var a: PackedFloat32Array = sp.args
	var rx := a[0] + 0.5 if a.size() > 0 else 2.0
	var ry := a[1] + 0.5 if a.size() > 1 else rx
	var d: Vector2 = (p - Vector2(sp.pos)) / Vector2(rx, ry)
	return d.length_squared() <= 1.0
