extends Node
## Per-species discovery and records.

signal entry_changed(species_id: StringName)

# id -> {seen, caught, best_weight, best_length, best_lure, first_day}
var entries: Dictionary = {}


func _entry(id: StringName) -> Dictionary:
	if not entries.has(id):
		entries[id] = {"seen": false, "caught": 0, "best_weight": 0.0, "best_length": 0.0, "best_lure": "", "first_day": 0}
	return entries[id]


func mark_seen(id: StringName) -> void:
	var e := _entry(id)
	if not e.seen:
		e.seen = true
		entry_changed.emit(id)


## Returns true when this catch is a new personal best by weight.
func record_catch(id: StringName, weight: float, length: float, lure_name: String) -> bool:
	var e := _entry(id)
	e.seen = true
	e.caught += 1
	if e.first_day == 0:
		e.first_day = WorldClock.day
	var pb := weight > float(e.best_weight)
	if pb:
		e.best_weight = weight
		e.best_lure = lure_name
	e.best_length = maxf(float(e.best_length), length)
	entry_changed.emit(id)
	return pb


func is_seen(id: StringName) -> bool:
	return entries.has(id) and entries[id].seen


func caught_count(id: StringName) -> int:
	return int(entries[id].caught) if entries.has(id) else 0


func completion(map: MapData) -> float:
	if map == null or map.species.is_empty():
		return 0.0
	var n := 0
	for s in map.species:
		if caught_count(s.id) > 0:
			n += 1
	return float(n) / map.species.size()


## Size badge from the best weight: bronze, silver, gold tiers of the max size.
func badge(sp: FishSpecies) -> String:
	if not entries.has(sp.id):
		return ""
	var w := float(entries[sp.id].best_weight)
	var span := sp.max_weight_lb - sp.min_weight_lb
	if w >= sp.min_weight_lb + span * 0.6:
		return "Gold"
	if w >= sp.min_weight_lb + span * 0.35:
		return "Silver"
	if w >= sp.min_weight_lb + span * 0.15:
		return "Bronze"
	return ""


func to_dict() -> Dictionary:
	var out := {}
	for k in entries:
		out[String(k)] = entries[k]
	return out


func from_dict(d: Dictionary) -> void:
	entries.clear()
	for k in d:
		entries[StringName(k)] = d[k]
