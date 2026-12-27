class_name FishSpecies
extends Resource
## One fish species. Every number the fish AI and the fight use lives here,
## so adding a species is a new .tres file and no new code.

@export var id: StringName
@export var display_name: String = ""
@export var scientific_name: String = ""
@export_multiline var log_notes: String = ""
@export var sprite: Texture2D
## A baitfish (golden shiner, mummichog): landed, it goes in the bait bucket as this
## live bait instead of the creel, and it stays out of the fish log.
@export var bait_lure: StringName = &""
## Model to swim in the side view, under assets/models/items/ ("" = species/<file name>).
@export var model: String = ""

@export_group("Size and value")
@export var min_weight_lb: float = 0.5
@export var max_weight_lb: float = 5.0
## Most fish are small. Higher skew = trophies are rarer.
@export var size_skew: float = 2.2
@export var min_length_in: float = 8.0
@export var max_length_in: float = 22.0
@export var price_per_lb: float = 4.0
@export var release_credit: float = 2.0

@export_group("Habitat")
## Preferred depth band in meters for summer. The seasonal offset shifts it.
@export var depth_min_m: float = 1.0
@export var depth_max_m: float = 4.0
## Spring, summer, fall, winter offsets added to the depth band (meters).
@export var seasonal_depth_offset: PackedFloat32Array = PackedFloat32Array([-1.0, 0.0, 0.5, 2.0])
## Never found where its depth band doesn't reach (trout, down in the cold water in summer).
@export var keeps_deep: bool = false
## Cover type -> preference 0..1. Keys: weeds, lily, wood, rock, dock, open.
@export var cover_prefs: Dictionary = {"weeds": 0.5, "lily": 0.5, "wood": 0.5, "rock": 0.5, "dock": 0.5, "open": 0.3}
@export var temp_min_f: float = 60.0
@export var temp_max_f: float = 80.0
## Relative spawn weight on a map before habitat is applied.
@export var school_size: Vector2i = Vector2i(1, 2)

@export_group("Mood")
## 24 hourly activity values 0..1 (index 0 = midnight).
@export var hourly_activity: PackedFloat32Array = PackedFloat32Array()
## Weather id -> activity modifier added to the hourly value.
@export var weather_mods: Dictionary = {"sunny": -0.1, "overcast": 0.1, "rain": 0.15, "cold_front": -0.3}
## 0..1. Wary fish notice visible line and get cautious after pressure.
@export var wariness: float = 0.4
## Pixels (underwater view) at which the fish notices a lure.
@export var sight_range: float = 70.0

@export_group("Diet (bait fit)")
## Prey type -> weight 0..1. Keys: baitfish, crawfish, worm, insect, frog.
@export var diet: Dictionary = {"baitfish": 0.5, "crawfish": 0.5, "worm": 0.5, "insect": 0.3, "frog": 0.3}
## Lure size -> weight 0..1. Keys: tiny, small, medium, large.
@export var size_prefs: Dictionary = {"tiny": 0.3, "small": 0.7, "medium": 0.8, "large": 0.4}
## Color -> weight 0..1 in clear water. Keys: natural, bright, dark, metallic.
@export var color_prefs: Dictionary = {"natural": 0.8, "bright": 0.5, "dark": 0.6, "metallic": 0.6}

@export_group("Fight")
## Pull in pounds for an average fish of this species; scales with weight.
@export var pull_lb: float = 4.0
@export var stamina: float = 1.0
@export var jump_chance: float = 0.0
@export var headshake: float = 0.3
@export var run_chance: float = 0.3
## Bulldog toward the bottom (catfish-like). 0..1.
@export var dive: float = 0.2
## Soft mouths (crappie) tear free when tension stays high.
@export var soft_mouth: bool = false
## Toothy fish (pickerel, pike) can bite through light line unless you use a wire leader.
@export var sharp_teeth: bool = false

@export_group("Placeholder look")
@export var swim_speed: float = 28.0
## How much the whole body snakes as it swims (eels). 0 = only the tail beats.
@export_range(0.0, 1.0) var snake: float = 0.0


func roll_weight(rng: RandomNumberGenerator) -> float:
	var t := pow(rng.randf(), size_skew)
	return lerpf(min_weight_lb, max_weight_lb, t)


func length_for_weight(w: float) -> float:
	# Fish weight grows about with length cubed.
	var t := (w - min_weight_lb) / maxf(0.001, max_weight_lb - min_weight_lb)
	return lerpf(min_length_in, max_length_in, pow(clampf(t, 0.0, 1.0), 1.0 / 3.0))


func activity_at(hour: float, weather: StringName, water_temp_f: float) -> float:
	var a := 0.5
	if hourly_activity.size() == 24:
		var h0 := int(floor(hour)) % 24
		var h1 := (h0 + 1) % 24
		a = lerpf(hourly_activity[h0], hourly_activity[h1], hour - floor(hour))
	var w := String(weather)
	if w == "foggy" and not weather_mods.has(w):
		w = "overcast"   # fog dims the light like a grey day
	a += float(weather_mods.get(w, 0.0))
	if water_temp_f < temp_min_f:
		a -= (temp_min_f - water_temp_f) * 0.03
	elif water_temp_f > temp_max_f:
		a -= (water_temp_f - temp_max_f) * 0.03
	return clampf(a, 0.05, 1.0)


func depth_band(season: int) -> Vector2:
	var off := 0.0
	if season >= 0 and season < seasonal_depth_offset.size():
		off = seasonal_depth_offset[season]
	return Vector2(maxf(0.3, depth_min_m + off), maxf(0.8, depth_max_m + off))
