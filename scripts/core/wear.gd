class_name Wear
extends RefCounted
## The gear you can wear: where each thing goes and what it does. The shop sells them as
## GearData (category "clothing"), GameState.worn keeps what's on, the pack menu's Gear
## view puts them on and takes them off, and WornGear (scripts/iso/worn_gear.gd) shows
## them on the angler. Models: tools/blender/build_wear.py.
##
##   waders       wade the shallows (Player._feet_ok)
##   rain_jacket  rain doesn't wear you down (Camp.drain)
##   rod_quiver   your other rods ride on your back: L2 on foot swaps to the next one
##   big_pack     carry half as much again (HomeBase.carry, haul_max)
##   fanny_pack   four more meals (Camp.food_capacity)

const SLOTS := [["back", "Back"], ["torso", "Torso"], ["waist", "Waist"], ["legs", "Legs"]]
## gear id -> slot, and for clothes what the angler's model wears over the saved look
const ITEMS := {
	&"rod_quiver": {"slot": "back"},
	&"big_pack": {"slot": "back"},
	&"rain_jacket": {"slot": "torso", "look": {"jacket": "Rain", "jacket_color": "Green"}},
	&"fanny_pack": {"slot": "waist"},
	&"waders": {"slot": "legs", "look": {"bottom": "Waders", "bottom_color": "Olive"}},
}
const WADE_DEPTH := 1.2         # metres: over the knees, under the bib
const WADE_MULT := 0.5          # walking speed in the water
const RAIN_DRAIN := 0.6         # energy used in the rain with the jacket on
const BIG_PACK := {"stones": 18, "sticks": 18, "logs": 5}
const BIG_HAUL := 9
const FANNY_MEALS := 4


static func slot_of(id: StringName) -> String:
	return ITEMS[id].slot if ITEMS.has(id) else ""


## What can go in a slot, of the gear given (GameState.gear).
static func choices(slot: String, gear: Dictionary) -> Array:
	return ITEMS.keys().filter(func(id): return ITEMS[id].slot == slot and int(gear.get(id, 0)) > 0)


## The clothes among what's worn, as Angler.restyle wants them.
static func look_gear(worn: Dictionary) -> Dictionary:
	var out := {}
	for slot in worn:
		var id := StringName(worn[slot])
		if ITEMS.has(id) and ITEMS[id].has("look"):
			out.merge(ITEMS[id].look)
	return out
