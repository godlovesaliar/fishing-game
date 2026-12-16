class_name GearData
extends Resource
## Camp gear, electronics and terminal tackle. Each item's effect is keyed by its id
## in code (tent, sleeping_bag, cook_kit, headlamp, cooler, depth_finder, wire_leader).

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
## (the bait shop has a bay for each: "clothing" hangs on its own bay of wall)
@export_enum("camp", "electronics", "terminal", "clothing") var category: String = "camp"
@export var price: int = 20
## Consumables (wire leaders) come in packs and are used up; everything else is owned once.
@export var consumable: bool = false
@export var pack_count: int = 1
## Starting gear.
@export var starter: bool = false
