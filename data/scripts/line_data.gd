class_name LineData
extends Resource
## Fishing line. Stronger is more visible, which wary fish notice in clear water.

@export var id: StringName
@export var display_name: String = ""
@export_enum("mono", "fluorocarbon", "braid") var line_type: String = "mono"
@export var price: int = 8
@export var strength_lb: float = 8.0
## 0..1. How easily fish see it.
@export var visibility: float = 0.5
## 0..1. Stretch softens tension spikes (mono stretches, braid doesn't).
@export var stretch: float = 0.5
## Story mode: on the shelf only once this Story flag is set ("" always).
@export var needs_flag: String = ""
