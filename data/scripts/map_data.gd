class_name MapData
extends Resource
## One open-world fishing map. The layout is an ASCII file so it is easy to edit;
## see the legend in the layout file header.

@export var id: StringName
@export var display_name: String = ""
@export_file("*.txt") var layout_path: String = ""
@export var species: Array[FishSpecies] = []
## Spawn weight per species, same order as `species`.
@export var spawn_weights: PackedFloat32Array = PackedFloat32Array()
## Weather id -> chance weight for a new day.
@export var weather_table: Dictionary = {"sunny": 3.0, "overcast": 2.0, "rain": 1.0, "cold_front": 0.7}
## Water clarity 0 (muddy) .. 1 (gin clear). Clear water favors natural colors
## and makes line visible.
@export var clarity: float = 0.75
@export var base_water_temp_f: PackedFloat32Array = PackedFloat32Array([58.0, 72.0, 60.0, 40.0])
