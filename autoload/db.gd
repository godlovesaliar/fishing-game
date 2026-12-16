extends Node
## Loads every data Resource once so the rest of the game looks things up by id.
## Drop a new .tres into a data folder and it shows up in game.

var species: Dictionary = {}   # id -> FishSpecies
var lures: Dictionary = {}     # id -> LureData
var rods: Dictionary = {}      # id -> RodData
var lines: Dictionary = {}     # id -> LineData
var maps: Dictionary = {}      # id -> MapData
var reels: Dictionary = {}     # id -> ReelData
var gear: Dictionary = {}      # id -> GearData (camp gear, electronics, terminal tackle)
var food: Dictionary = {}      # id -> FoodData

const DIRS := {
	"species": "res://data/species",
	"lures": "res://data/lures",
	"rods": "res://data/rods",
	"lines": "res://data/lines",
	"maps": "res://data/maps",
	"reels": "res://data/reels",
	"gear": "res://data/gear",
	"food": "res://data/food",
}


func _init() -> void:
	for key in DIRS:
		var target: Dictionary = get(key)
		for res in _load_dir(DIRS[key]):
			target[res.get("id")] = res


func _load_dir(path: String) -> Array:
	var out: Array = []
	var files := ResourceLoader.list_directory(path) if ResourceLoader.has_method("list_directory") else DirAccess.get_files_at(path)
	var names: Array = Array(files)
	names.sort()
	for f in names:
		var file := String(f).trim_suffix(".remap")
		if not file.ends_with(".tres"):
			continue
		var res := load(path.path_join(file))
		if res:
			out.append(res)
	return out


func lure(id: StringName) -> LureData:
	return lures.get(id)


func rod(id: StringName) -> RodData:
	return rods.get(id)


func line(id: StringName) -> LineData:
	return lines.get(id)


func reel(id: StringName) -> ReelData:
	return reels.get(id)


## The reel that comes with a rod of this type.
func basic_reel(rod_type: String) -> ReelData:
	for r in reels.values():
		if r.basic and r.reel_type == rod_type:
			return r
	return null


func by_price(dict: Dictionary) -> Array:
	var arr: Array = dict.values()
	arr.sort_custom(func(a, b): return [a.price, a.display_name] < [b.price, b.display_name])
	return arr


func sorted_lures() -> Array:
	var arr: Array = lures.values()
	arr.sort_custom(func(a, b): return [a.is_live_bait, a.price, a.display_name] < [b.is_live_bait, b.price, b.display_name])
	return arr
