extends Node
## Cash, gear, tackle box and save/load.

signal cash_changed(cash: int)
signal tackle_changed
signal equipment_changed
signal creel_changed

const SAVE_PATH := "user://save.json"
const START_CASH := 40
const CREEL_LIMIT := 8

var cash: int = START_CASH
var owned_rods: Array[StringName] = [&"medium_spinning"]
var rod_lines: Dictionary = {&"medium_spinning": &"mono_6"}   # rod id -> line id
var equipped_rod: StringName = &"medium_spinning"
var equipped_lure: StringName = &"nightcrawlers"
var tackle: Dictionary = {&"nightcrawlers": 12, &"inline_spinner": 2, &"texas_worm": 5}
var bobber_depth_m: float = 1.5
## Drag as a fraction of line strength. Above 1.0 the line can snap on a surge.
var drag: float = 0.7
var creel: Array = []   # {species, weight, length, lure}
var map_id: StringName = &"turner_pond"

# Recent loud noise (outboard) in overworld coordinates, for spooking.
var _noise: Array = []   # {pos: Vector2, t: float}
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	while not _noise.is_empty() and _time - float(_noise[0].t) > 20.0:
		_noise.pop_front()


func rod() -> RodData:
	return DB.rod(equipped_rod)


func line() -> LineData:
	return DB.line(rod_lines.get(equipped_rod, &"mono_6"))


func lure() -> LureData:
	return DB.lure(equipped_lure)


func lure_count(id: StringName) -> int:
	return int(tackle.get(id, 0))


func add_cash(n: int) -> void:
	cash += n
	cash_changed.emit(cash)


func spend(n: int) -> bool:
	if cash < n:
		return false
	cash -= n
	cash_changed.emit(cash)
	return true


func add_tackle(id: StringName, n: int) -> void:
	tackle[id] = lure_count(id) + n
	tackle_changed.emit()


## Uses up one of a lure or bait. Picks something else if it runs out.
func consume(id: StringName) -> void:
	tackle[id] = maxi(0, lure_count(id) - 1)
	if tackle[id] == 0:
		tackle.erase(id)
		if equipped_lure == id:
			var left := tackle.keys()
			if not left.is_empty():
				equipped_lure = left[0]
			equipment_changed.emit()
	tackle_changed.emit()


func equip_lure(id: StringName) -> void:
	if lure_count(id) > 0:
		equipped_lure = id
		var l := DB.lure(id)
		if l and l.uses_bobber:
			bobber_depth_m = l.default_bobber_depth_m
		equipment_changed.emit()


func equip_rod(id: StringName) -> void:
	if id in owned_rods:
		equipped_rod = id
		equipment_changed.emit()


func buy_rod(id: StringName) -> bool:
	var r := DB.rod(id)
	if r == null or id in owned_rods or not spend(r.price):
		return false
	owned_rods.append(id)
	if not rod_lines.has(id):
		rod_lines[id] = &"mono_6"
	equipped_rod = id
	equipment_changed.emit()
	return true


func spool_line(line_id: StringName) -> bool:
	var l := DB.line(line_id)
	if l == null or not spend(l.price):
		return false
	rod_lines[equipped_rod] = line_id
	equipment_changed.emit()
	return true


func set_drag(v: float) -> void:
	drag = clampf(v, 0.2, 1.3)
	equipment_changed.emit()


func fish_value(species: FishSpecies, weight: float) -> int:
	return maxi(1, int(round(species.price_per_lb * weight + 1.0)))


func add_to_creel(c: Dictionary) -> bool:
	if creel.size() >= CREEL_LIMIT:
		return false
	creel.append(c)
	creel_changed.emit()
	return true


func creel_value() -> int:
	var total := 0
	for c in creel:
		var sp: FishSpecies = DB.species.get(StringName(c.species))
		if sp:
			total += fish_value(sp, float(c.weight))
	return total


func sell_creel() -> int:
	var v := creel_value()
	creel.clear()
	add_cash(v)
	creel_changed.emit()
	return v


func add_noise(pos: Vector2) -> void:
	if not _noise.is_empty() and Vector2(_noise[-1].pos).distance_to(pos) < 24.0 and _time - float(_noise[-1].t) < 1.0:
		return
	_noise.append({"pos": pos, "t": _time})


## 0..1 how recently a loud motor ran near this overworld point.
func noise_near(pos: Vector2, radius: float = 96.0) -> float:
	var best := 0.0
	for n in _noise:
		var d: float = Vector2(n.pos).distance_to(pos)
		if d < radius:
			var age: float = _time - float(n.t)
			best = maxf(best, (1.0 - d / radius) * (1.0 - age / 20.0))
	return clampf(best, 0.0, 1.0)


func save_game() -> void:
	var data := {
		"version": 1,
		"cash": cash,
		"owned_rods": owned_rods.map(func(x): return String(x)),
		"rod_lines": _keys_to_str(rod_lines),
		"equipped_rod": String(equipped_rod),
		"equipped_lure": String(equipped_lure),
		"tackle": _keys_to_str(tackle),
		"bobber_depth_m": bobber_depth_m,
		"drag": drag,
		"creel": creel,
		"day": WorldClock.day,
		"minutes": WorldClock.minutes,
		"weather": String(WorldClock.weather),
		"log": FishLog.to_dict(),
		"camp": Camp.to_dict(),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		return false
	cash = int(data.get("cash", START_CASH))
	owned_rods.clear()
	for r in data.get("owned_rods", ["medium_spinning"]):
		owned_rods.append(StringName(r))
	rod_lines = _keys_to_sn(data.get("rod_lines", {}), true)
	equipped_rod = StringName(data.get("equipped_rod", "medium_spinning"))
	equipped_lure = StringName(data.get("equipped_lure", "nightcrawlers"))
	tackle = _keys_to_sn(data.get("tackle", {}), false)
	for k in tackle:
		tackle[k] = int(tackle[k])
	bobber_depth_m = float(data.get("bobber_depth_m", 1.5))
	drag = float(data.get("drag", 0.7))
	creel = data.get("creel", [])
	WorldClock.day = int(data.get("day", 1))
	WorldClock.minutes = float(data.get("minutes", 360.0))
	WorldClock.weather = StringName(data.get("weather", "overcast"))
	FishLog.from_dict(data.get("log", {}))
	Camp.from_dict(data.get("camp", {}))
	cash_changed.emit(cash)
	tackle_changed.emit()
	equipment_changed.emit()
	creel_changed.emit()
	return true


func new_game() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _keys_to_str(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[String(k)] = String(d[k]) if d[k] is StringName else d[k]
	return out


func _keys_to_sn(d: Dictionary, values_too: bool) -> Dictionary:
	var out := {}
	for k in d:
		out[StringName(k)] = StringName(d[k]) if values_too else d[k]
	return out
