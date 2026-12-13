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
	Paper.page_title(canvas, left, "Camp journal")
	var i := 0
	Paper.on_line(canvas, left, i, 26, "Day %d,  %s" % [WorldClock.day, WorldClock.time_text()], 9, Paper.INK)
	i += 1
	if Camp.enabled:
		_meter_line(left, i, "Energy", Camp.energy / 100.0, Gauges.RUST if Camp.energy < Camp.ENERGY_LOW else Color("5f7a50"))
		i += 1
		_meter_line(left, i, "Fed", Camp.fullness / 100.0, Gauges.SLATE if Camp.is_well_fed() else Color("9a5a42"))
		i += 1
		if Camp.is_well_fed():
			Paper.on_line(canvas, left, i, 26, "Well fed: longer casts", 8, Paper.GREEN)
			i += 1
		elif Camp.energy < Camp.ENERGY_LOW:
			Paper.on_line(canvas, left, i, 26, "Tired: shorter casts, weaker reeling", 8, Paper.RED)
			i += 1
		Paper.on_line(canvas, left, i, 26, "Pack: %d of %d meals" % [Camp.food_count(), Camp.food_capacity()], 9, Paper.INK)
		i += 1
	else:
		Paper.on_line(canvas, left, i, 26, "Energy and hunger are off.", 9, Paper.INK_SOFT)
		i += 1
	i += 1
	for n in _notes:
		if i > 11:
			break
		var l := Paper.on_line(canvas, left, i, 26, n[0], 10 if n[1] else 8, Paper.INK if n[1] else Paper.INK_SOFT, n[1], 184)
		i += 1 if n[1] else ceili(UiTheme.body_font().get_string_size(n[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x / 180.0)
	Paper.page_title(canvas, right, "Things to do")
	for k in mini(_acts.size(), 11):
		var a: Array = _acts[k]
		var b := Paper.journal_button(canvas, right, k, 22, 188, a[0], a[2], 8)
		b.pressed.connect(a[1])
	Paper.on_line(canvas, right, 11, 26, "%s do   ·   %s close" % [GameInput.name_of("accept"), GameInput.name_of("cancel")], 7, Paper.INK_SOFT)


func _meter_line(page: Rect2, i: int, name: String, v: float, col: Color) -> void:
	Paper.on_line(canvas, page, i, 26, name, 9, Paper.INK)
	var m := Hud.Meter.new()
	m.value = v
	m.color = col
	m.position = Vector2(page.position.x + 80, Paper.rule_y(page, i) - 9)
	m.size = Vector2(110, 7)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(m)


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
	if GameState.has_gear(&"headlamp"):
		_act("Headlamp: %s" % ("on at night" if GameState.headlamp_on else "off"), func(): GameState.headlamp_on = not GameState.headlamp_on; refresh())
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
