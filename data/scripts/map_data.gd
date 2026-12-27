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
@export var weather_table: Dictionary = {"sunny": 3.0, "overcast": 2.0, "rain": 1.0, "cold_front": 0.7, "foggy": 0.8}
## Water clarity 0 (muddy) .. 1 (gin clear). Clear water favors natural colors
## and makes line visible.
@export var clarity: float = 0.75
## Deeper than 25 ft: bobber rigs can be set down to 15 m.
@export var deep: bool = false
@export var base_water_temp_f: PackedFloat32Array = PackedFloat32Array([58.0, 72.0, 60.0, 40.0])

## The boat waiting at this map's landing: a key of Boat.KINDS ("jon", "canoe").
@export var boat_kind: StringName = &"jon"

@export_group("Bait")
## What a minnow trap and a seine net bring up here (lure ids). Mumpers on brackish
## water; golden shiners in a freshwater pond.
@export var trap_bait: StringName = &"mumpers"
@export var seine_bait: StringName = &"shiners"

@export_group("Water look")
## Water color in the shallows and the deeps (3D lake, side view). Swamp ponds run tea-red.
@export var water_shallow: Color = Color(0.42, 0.54, 0.48)
@export var water_deep: Color = Color(0.2, 0.31, 0.33)
## How much of the bottom the surface hides even in the shallows (0 = from clarity).
## Tea-stained swamp water is nearly opaque from above.
@export var surface_opacity: float = 0.0

@export_group("Legendary fish")
## One special fish that always lives in the same spot (none if species is empty).
@export var legend_species: FishSpecies
@export var legend_name: String = ""
@export var legend_weight_lb: float = 0.0
@export var legend_tile: Vector2i = Vector2i.ZERO
@export var legend_depth_m: float = 3.0
