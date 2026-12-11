class_name CampMenu
extends MenuBase
## Camp and bait: make or pack up camp, sleep until dawn / noon / dusk / night, cook a
## kept fish, eat a snack, dig worms, seine or trap baitfish. What shows depends on
## where you stand.

signal message(text: String)
signal slept(hours: float)

var map: LakeMap
var map_data: MapData
var tile := Vector2i.ZERO
var in_boat := false


var _acts: Array = []    # [text, callable, enabled]
var _notes: Array = []   # [text, heading?]


func title() -> String:
	return "Camp and bait"


func page_size() -> Vector2:
	return Vector2(452, 240)


## The camp journal: how you're doing and what's around on the left page, the things
## you can do here on the right, one per line.
func build() -> void:
	_acts.clear()
	_notes.clear()
	_gather()
	var pages := Paper.journal(canvas)
	var left: Rect2 = pages[0]
	var right: Rect2 = pages[1]
	Paper.text(canvas, left.position + Vector2(26, 4), "Camp journal", 14, Paper.INK, true)
	var y := left.position.y + 30.0
	Paper.text(canvas, Vector2(left.position.x + 26, y), "Day %d,  %s" % [WorldClock.day, WorldClock.time_text()], 9, Paper.INK)
	y += 16.0
	for line in _status().split("   "):
		Paper.text(canvas, Vector2(left.position.x + 26, y), line, 9, Paper.GREEN if line == "Well fed" else (Paper.RED if line.begins_with("Tired") else Paper.INK))
		y += 16.0
	if Camp.enabled:
		Paper.text(canvas, Vector2(left.position.x + 26, y), "Pack: %d of %d meals" % [Camp.food_count(), Camp.food_capacity()], 9, Paper.INK)
		y += 16.0
	y += 6.0
	for n in _notes:
		var l := Paper.text(canvas, Vector2(left.position.x + 26, y), n[0], 10 if n[1] else 8, Paper.INK if n[1] else Paper.INK_SOFT, n[1], 180)
		y += 16.0 if n[1] else 12.0 * maxf(1.0, ceilf(String(n[0]).length() / 34.0))
	Paper.text(canvas, right.position + Vector2(26, 4), "Things to do", 14, Paper.INK, true)
	var ay := right.position.y + 30.0
	for a in _acts:
		var b := Paper.line_button(canvas, Rect2(right.position.x + 22, ay, 188, 15), a[0], a[2])
		b.add_theme_font_size_override("font_size", 8)
		b.pressed.connect(a[1])
		ay += 16.0
	Paper.text(canvas, right.position + Vector2(26, 210), "%s do   ·   %s close" % [GameInput.name_of("accept"), GameInput.name_of("cancel")], 7, Paper.INK_SOFT)


func _act(text: String, cb: Callable, enabled := true) -> void:
	_acts.append([text, cb, enabled])


func _note(text: String, heading := false) -> void:
	_notes.append([text, heading])


func _gather() -> void:
	if in_boat:
		_note("Step ashore to make camp or gather bait.")
		_food_buttons()
		_toggle_button()
		return
	if Camp.near_camp(tile):
		_note("At your camp", true)
		for k in ["dawn", "noon", "dusk", "night"]:
			_act("Sleep until %s" % k, func(): _sleep(k))
		var kit := GameState.has_gear(&"cook_kit")
		for i in GameState.creel.size():
			var c: Dictionary = GameState.creel[i]
			var sp: FishSpecies = DB.species.get(StringName(c.species))
			_act("Cook the %.1f lb %s" % [float(c.weight), sp.display_name if sp else c.species], func(): _say(Camp.cook(i)), kit)
		if not kit and not GameState.creel.is_empty():
			_note("You need a cook kit to cook fish (bait shack).")
		_food_buttons()
		_act("Pack up camp", func(): Camp.pack_up(); _say("Camp packed up."))
	elif not GameState.has_gear(&"tent"):
		_note("You need a tent to make camp (bait shack).")
		_food_buttons()
	elif Camp.can_camp_on(map, tile):
		var verb := "Move camp here" if Camp.has_camp() else "Make camp here"
		_act(verb, func(): Camp.pitch(tile); _say("Tent up and a fire going. Sleep here to pass the time, or cook a fish you kept."))
		_food_buttons()
	else:
		_note("Find flat, dry, open ground to make camp.")
		_food_buttons()

	var any := false
	if map.char_at(tile) in [".", ",", "@"]:
		_act("Dig for nightcrawlers (1 h)", func(): _say(Camp.dig_worms()))
		any = true
	if _by_shallows():
		var bait: LureData = DB.lure(map_data.seine_bait)
		_act("Seine for %s (30 min)" % (bait.display_name.to_lower() if bait else "baitfish"),
			func(): _say(Camp.seine(map, tile, map_data.seine_bait)))
		any = true
	var ti := Camp.trap_near(tile)
	if ti >= 0:
		_act("Check the minnow trap", func(): _say(Camp.check_trap(ti, map_data.trap_bait)))
		any = true
	elif _by_shallows():
		_act("Set a minnow trap (%d of %d out)" % [Camp.traps.size(), Camp.MAX_TRAPS], func(): _say(Camp.set_trap(tile)))
	if not any:
		_note("Dig on grass; seine and trap at the water's edge.")
	_toggle_button()


func _status() -> String:
	if not Camp.enabled:
		return "Energy and hunger are off."
	var s := "Energy %d%%   Fed %d%%" % [int(round(Camp.energy)), int(round(Camp.fullness))]
	if Camp.is_well_fed():
		s += "   Well fed"
	elif Camp.energy < Camp.ENERGY_LOW:
		s += "   Tired: shorter casts, weaker reeling"
	return s


func _food_buttons() -> void:
	if not Camp.enabled:
		return
	for id in Camp.food:
		var f: FoodData = DB.food.get(id)
		if f and int(Camp.food[id]) > 0:
			_act("Eat %s (%d in pack)" % [f.display_name.to_lower(), int(Camp.food[id])], func(): _say(Camp.eat(id)))


func _toggle_button() -> void:
	_act("Energy and hunger: %s" % ("On" if Camp.enabled else "Off"), func(): Camp.set_enabled(not Camp.enabled); refresh())


## Standing at the water's edge by shallow water.
func _by_shallows() -> bool:
	if map.is_water(tile):
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var t: Vector2i = tile + d
		if map.is_water(t) and map.depth_at_tile(t) <= 1.8:
			return true
	return false


func _sleep(which: String) -> void:
	var h := Camp.sleep_until(which)
	slept.emit(h)
	close()


func _say(text: String) -> void:
	message.emit(text)
	close()
