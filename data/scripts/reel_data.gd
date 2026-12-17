class_name ReelData
extends Resource
## A spinning or baitcasting reel. It goes on a rod of the same type.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export_enum("spinning", "baitcaster", "spincast") var reel_type: String = "spinning"
@export var price: int = 40
## Multiplies the rod's retrieve speed (gear ratio).
@export var retrieve_mult: float = 1.0
## 0..1. A smooth drag lets less of a surge through when line slips.
@export var drag_quality: float = 0.5
## Comes free with a rod of its type.
@export var basic: bool = false
