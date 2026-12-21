class_name RodData
extends Resource
## Spinning or baitcasting rod (no fly rods in this game), or the kids' push-button
## spincast combo story mode starts with.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export_enum("spinning", "baitcaster", "spincast") var rod_type: String = "spinning"
@export var price: int = 40
## False keeps it off the shop wall (the princess rod: you only ever get the one).
@export var sold: bool = true
## Story mode only: Free Fish hands you its default rods instead.
@export var story_only: bool = false
## How hard the rod pulls when reeling, as a fraction of line strength.
@export var power: float = 0.5
## Max cast distance in overworld pixels with an ideal lure weight.
@export var cast_distance_px: float = 140.0
## Lure weights this rod throws well (oz). Outside it cast distance drops.
@export var lure_weight_min_oz: float = 0.06
@export var lure_weight_max_oz: float = 0.5
## Retrieve speed in meters per second at full reel.
@export var reel_speed: float = 1.8
## Bigger hookset window on bites.
@export var sensitivity: float = 0.5
## Hooks small enough for baitfish: bread on this rod catches shiners (or mummichogs)
## for live bait (the ultralight and the princess rod).
@export var catches_bait: bool = false


func cast_factor(lure_oz: float) -> float:
	if lure_oz < lure_weight_min_oz:
		return clampf(lure_oz / lure_weight_min_oz, 0.35, 1.0)
	if lure_oz > lure_weight_max_oz:
		return clampf(lure_weight_max_oz / lure_oz, 0.5, 1.0)
	return 1.0
