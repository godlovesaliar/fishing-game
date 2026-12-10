class_name FishPopulation
extends RefCounted
## The fish living in the lake, in map coordinates. Each day the lake is
## stocked from habitat (depth band and cover preference per species); the
## fish then stay put, drifting a little around a home spot, so casting the
## same way twice shows the same fish. A cast's side view shows the fish in a
## narrow corridor along the cast line.

## Chance per water tile and species of a school, times spawn weight and habitat.
const SCHOOL_CHANCE := 0.12
const DRIFT_PX := 7.0          # how far a fish wanders from home
const SPOOK_PX := 40.0         # how far a spooked fish moves off

var fish: Array[Dictionary] = []   # {species, weight, home, depth, phase}
var day := -1


func generate(lake: LakeMap, data: MapData, p_day: int, season: int) -> void:
	day = p_day
	fish.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([String(data.id), p_day])
	for y in lake.height:
		for x in lake.width:
			var t := Vector2i(x, y)
			if not lake.is_water(t):
				continue
			var d := lake.depth_at_tile(t)
			var cover := _cover_near(lake, t)
			for i in data.species.size():
				var sp: FishSpecies = data.species[i]
				var weight := data.spawn_weights[i] if i < data.spawn_weights.size() else 1.0
				var band := sp.depth_band(season)
				if rng.randf() >= weight * habitat(sp, band, d, cover) * SCHOOL_CHANCE:
					continue
				var n := rng.randi_range(sp.school_size.x, sp.school_size.y)
				for k in n:
					var home := LakeMap.tile_center(t) + Vector2(rng.randf_range(-7, 7), rng.randf_range(-7, 7))
					var dm := clampf(rng.randf_range(band.x, band.y), 0.4, maxf(0.5, d - 0.3))
					fish.append({
						"species": sp,
						"weight": sp.roll_weight(rng),
						"home": home,
						"depth": dm,
						"phase": rng.randf() * TAU,
					})
	# The map's legendary fish always lives in its spot (until caught that day).
	if data.legend_species:
		fish.append({
			"species": data.legend_species,
			"weight": data.legend_weight_lb,
			"home": LakeMap.tile_center(data.legend_tile),
			"depth": data.legend_depth_m,
			"phase": 0.0,
			"legend": data.legend_name,
		})


## Where a fish is right now (slow drift around its home with the clock).
func pos_of(r: Dictionary) -> Vector2:
	var t := WorldClock.minutes / 40.0 + float(r.phase)
	return Vector2(r.home) + Vector2(sin(t * 1.3), cos(t * 0.9)) * DRIFT_PX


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


func remove(r: Dictionary) -> void:
	fish.erase(r)


## A spooked fish leaves for somewhere nearby, away from the angler.
func spook(r: Dictionary, away: Vector2, lake: LakeMap) -> void:
	var to := Vector2(r.home) + away.normalized() * SPOOK_PX
	if lake.is_water(LakeMap.to_tile(to)):
		r.home = to


static func habitat(sp: FishSpecies, band: Vector2, depth_m: float, cover: String) -> float:
	if depth_m < 0.4:
		return 0.0
	var lo := 0.3
	var hi := depth_m - 0.2
	var overlap := minf(hi, band.y) - maxf(lo, band.x)
	var depth_fit := clampf(overlap / maxf(0.5, band.y - band.x), 0.0, 1.0)
	if depth_fit <= 0.0:
		depth_fit = 0.12
	var key := cover if cover != "" else "open"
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
