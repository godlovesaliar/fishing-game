class_name GearData
extends Resource
## Camp gear, electronics and terminal tackle. Each item's effect is keyed by its id
## in code (tent, sleeping_bag, cook_kit, headlamp, cooler, depth_finder, wire_leader).

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
## (the bait shop has a bay for each: "clothing" hangs on its own bay of wall)
@export_enum("camp", "electronics", "terminal", "clothing", "tool") var category: String = "camp"
@export var price: int = 20
## Consumables (wire leaders) come in packs and are used up; everything else is owned once.
## As LureData.home_shop.
@export var home_shop: StringName = &""
@export var consumable: bool = false
@export var pack_count: int = 1
## How many you can own at once (two minnow traps).
@export var max_owned: int = 1
## Starting gear.
@export var starter: bool = false
## Story mode only (the cleanup's tools); a Story flag that must be set before the shop
## stocks it ("" any time).
@export var story_only: bool = false
@export var needs_flag: String = ""
