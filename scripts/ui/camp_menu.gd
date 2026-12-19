class_name CampMenu
extends MenuBase
## Camp and bait: make or pack up camp, sleep until dawn / noon / dusk / night, build a
## fire ring and keep a fire, cook a kept fish, make a home and build it up (HomeBase),
## eat a snack, dig worms, seine or trap baitfish. What shows depends on where you stand.
## The left page also keeps the pond cleanup's tally.

signal message(text: String)
signal slept(hours: float)
## Put something up where you choose: the menu closes and a ghost of it follows you
## (main.gd). kind: "tent" or "ring".
signal place(kind: String)

var map: LakeMap
var map_data: MapData
var tile := Vector2i.ZERO
var in_boat := false


var _acts: Array = []    # [text, callable, enabled]
var _notes: Array = []   # [text, heading?]
var _page := 0           # when there's more to do than one page holds
const PER_PAGE := 10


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
		if Camp.is_well_rested():
			Paper.on_line(canvas, left, i, 26, "Well rested: tiring less today", 8, Paper.GREEN)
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
	var pk := HomeBase.pack
	Paper.on_line(canvas, left, i, 26, "Stones %d   Sticks %d   Logs %d%s" % [pk.stones, pk.sticks, pk.logs, ("   Junk %d/%d" % [HomeBase.haul.size(), HomeBase.haul_max()]) if not HomeBase.haul.is_empty() else ""], 8, Paper.INK)
	i += 1
	if HomeBase.has_home() and HomeBase.near_home(tile):
		var pl := HomeBase.pile
		Paper.on_line(canvas, left, i, 26, "Woodpile: %d logs, %d sticks, %d stones" % [pl.logs, pl.sticks, pl.stones], 8, Paper.INK_SOFT)
		i += 1
	else:
		i += 1   # (a blank line before the notes)
	for n in _notes:
		var rows: int = 1 if n[1] else ceili(UiTheme.body_font().get_string_size(n[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x / 180.0)
		if i + rows > 12:
			break   # (the page is full)
		Paper.on_line(canvas, left, i, 26, n[0], 10 if n[1] else 8, Paper.INK if n[1] else Paper.INK_SOFT, n[1], 184)
		i += rows
	Paper.page_title(canvas, right, "Things to do")
	var acts := _acts
	if _acts.size() > PER_PAGE + 1:
		var n_pages := ceili(float(_acts.size()) / PER_PAGE)
		_page = _page % n_pages
		acts = _acts.slice(_page * PER_PAGE, _page * PER_PAGE + PER_PAGE)
		acts.append(["More (%d/%d)" % [_page + 1, n_pages], func(): _page += 1; refresh(), true])
	for k in mini(acts.size(), 11):
		var a: Array = acts[k]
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
		_pond_notes()
		_toggle_button()
		return
	var at_camp := Camp.near_camp(tile)
	if HomeBase.can_sleep_at(tile):
		_note(HomeBase.LEVELS[HomeBase.home_level].name if HomeBase.near_home(tile) else "At your camp", true)
		var shelter := HomeBase.sleep_mult(tile)
		for k in ["dawn", "noon", "dusk", "night"]:
			_act("Sleep until %s" % k, func(): _sleep(k, shelter))
	if GameState.at_home():   # (fires and the home are Turner Pond's)
		_fire_buttons()
		_home_buttons(at_camp)
	if not GameState.has_gear(&"tent"):
		_act("Pitch tent (needs a tent)", func(): pass, false)
	else:
		_act("Move tent" if Camp.has_camp() else "Pitch tent", _place.bind("tent"))
	if at_camp:
		_act("Pack up camp", func(): Camp.pack_up(); _say("Camp packed up."))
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
	if not any and not at_camp:
		_note("Dig on grass; seine and trap at the water's edge.")
	_pond_notes()
	_toggle_button()


## A fire ring here: light it, or keep it going. No ring: build one, if the ground will take it.
func _fire_buttons() -> void:
	var ring := HomeBase.ring_near(tile)
	if ring.x >= 0:
		if HomeBase.fire_near(tile):
			_note("Fire: %.0f h left" % HomeBase.fire_hours_left())
			_act("Add a log (+%d h)" % int(HomeBase.LOG_HOURS), func(): HomeBase.add_log(tile); refresh(), HomeBase.have("logs", tile) >= 1)
			_act("Add sticks (+%d h)" % int(HomeBase.STICK_HOURS), func(): HomeBase.light_fire(tile); refresh(), HomeBase.have("sticks", tile) >= HomeBase.FIRE_STICKS)
		else:
			_act("Light fire (%d sticks)" % HomeBase.FIRE_STICKS, func(): HomeBase.light_fire(tile); refresh(), HomeBase.have("sticks", tile) >= HomeBase.FIRE_STICKS)
	else:
		_act("Fire ring (%d stones)" % HomeBase.RING_STONES, _place.bind("ring"), HomeBase.have("stones", tile) >= HomeBase.RING_STONES)
	var kit := GameState.has_gear(&"cook_kit")
	var fire := HomeBase.fire_near(tile)
	for i in GameState.creel.size():
		if not fire and not Camp.near_camp(tile):
			break
		var c: Dictionary = GameState.creel[i]
		var sp: FishSpecies = DB.species.get(StringName(c.species))
		var need := "" if fire and kit else (" (needs a fire)" if kit else " (needs a cook kit)")
		_act("Cook the %.1f lb %s%s" % [float(c.weight), sp.display_name if sp else c.species, need], func(): _say(Camp.cook(i)), kit and fire)


## Making this camp home, and building the home up from the woodpile.
func _home_buttons(at_camp: bool) -> void:
	if not HomeBase.has_home():
		if at_camp:
			_act("Make home", func(): HomeBase.make_home(Camp.camp_tile); _say(HomeBase.TEXT.home))
		return
	if HomeBase.near_home(tile, 1):
		var nl := HomeBase.next_level()
		if not nl.is_empty():
			var cost: Array = []
			for k in ["logs", "sticks", "stones"]:
				if int(nl[k]) > 0:
					cost.append("%d %s" % [int(nl[k]), k])
			_act("Build %s (%s)" % [String(nl.name).to_lower(), ", ".join(cost)],
				_build_home, HomeBase.can_build(tile))
	elif at_camp and HomeBase.home_level == 0:
		_act("Move home here", func(): HomeBase.make_home(Camp.camp_tile); _say(HomeBase.TEXT.home))


func _place(kind: String) -> void:
	close()
	place.emit(kind)


func _build_home() -> void:
	if HomeBase.build(tile):
		_say(HomeBase.TEXT.built)


## The cleanup's tally, and the next thing to look for (Booker's words, when written).
func _pond_notes() -> void:
	if not GameState.at_home():
		return   # (the cleanup is Turner Pond's)
	_note("Pond cleanup", true)
	var total := HomeBase.water_junk_total + HomeBase.shore_junk.size()
	_note("Junk dumped %d of %d   ·   Culvert %s" % [HomeBase.dumped.size(), total, "clear" if HomeBase.culvert_clear else "jammed"])
	_note("Water %d%% clear" % int(round(HomeBase.health * 100.0)))
	if not HomeBase.has_axe:
		_note(HomeBase.TEXT.axe_hint)
	elif not HomeBase.culvert_clear:
		_note(HomeBase.TEXT.culvert)


func _status() -> String:
	if not Camp.enabled:
		return "Energy and hunger are off."
	var s := "Energy %d%%   Fed %d%%" % [int(round(Camp.energy)), int(round(Camp.fullness))]
	if Camp.is_well_rested():
		s += "   Well rested"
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
			_act("%s %s (%d in pack)" % ["Drink" if f.drink else "Eat", f.display_name.to_lower(), int(Camp.food[id])], func(): _say(Camp.eat(id)))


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


func _sleep(which: String, shelter := 1.0) -> void:
	var h := Camp.sleep_until(which, shelter)
	slept.emit(h)
	close()


func _say(text: String) -> void:
	message.emit(text)
	close()


func close() -> void:
	_page = 0
	super()
