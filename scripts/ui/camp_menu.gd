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


func title() -> String:
	return "Camp and bait"


func build() -> void:
	body.add_child(UiTheme.label(_status(), UiTheme.MUTED))
	if in_boat:
		body.add_child(UiTheme.label("Step ashore to make camp or gather bait.", UiTheme.MUTED))
		_food_buttons()
		_toggle_button()
		return
	if Camp.near_camp(tile):
		body.add_child(UiTheme.label("At your camp", UiTheme.ACCENT))
		var row := HBoxContainer.new()
		body.add_child(row)
		row.add_child(UiTheme.label("Sleep until", UiTheme.TEXT))
		for k in ["dawn", "noon", "dusk", "night"]:
			add_button(k.capitalize(), func(): _sleep(k), row)
		var kit := GameState.has_gear(&"cook_kit")
		for i in GameState.creel.size():
			var c: Dictionary = GameState.creel[i]
			var sp: FishSpecies = DB.species.get(StringName(c.species))
			add_button("Cook the %.1f lb %s over the fire" % [float(c.weight), sp.display_name if sp else c.species], func(): _say(Camp.cook(i)), null, kit)
		if not kit and not GameState.creel.is_empty():
			body.add_child(UiTheme.label("You need a cook kit to cook fish (bait shack).", UiTheme.MUTED))
		_food_buttons()
		add_button("Pack up camp", func(): Camp.pack_up(); _say("Camp packed up."))
	elif not GameState.has_gear(&"tent"):
		body.add_child(UiTheme.label("You need a tent to make camp (bait shack).", UiTheme.MUTED))
		_food_buttons()
	elif Camp.can_camp_on(map, tile):
		var verb := "Move camp here" if Camp.has_camp() else "Make camp here"
		add_button(verb + " (tent and campfire)", func(): Camp.pitch(tile); _say("Tent up and a fire going. Sleep here to pass the time, or cook a fish you kept."))
		_food_buttons()
	else:
		body.add_child(UiTheme.label("Find flat, dry, open ground to make camp.", UiTheme.MUTED))
		_food_buttons()

	body.add_child(UiTheme.label("Bait", UiTheme.ACCENT))
	var any := false
	if map.char_at(tile) in [".", ",", "@"]:
		add_button("Dig for nightcrawlers (about an hour)", func(): _say(Camp.dig_worms()))
		any = true
	if _by_shallows():
		var bait: LureData = DB.lure(map_data.seine_bait)
		add_button("Seine the shallows for %s (half an hour)" % (bait.display_name.to_lower() if bait else "baitfish"),
			func(): _say(Camp.seine(map, tile, map_data.seine_bait)))
		any = true
	var ti := Camp.trap_near(tile)
	if ti >= 0:
		add_button("Check the minnow trap", func(): _say(Camp.check_trap(ti, map_data.trap_bait)))
		any = true
	elif _by_shallows():
		add_button("Set a minnow trap here (%d of %d out)" % [Camp.traps.size(), Camp.MAX_TRAPS], func(): _say(Camp.set_trap(tile)))
	if not any:
		body.add_child(UiTheme.label("Dig on grass; seine and trap at the water's edge.", UiTheme.MUTED))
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
			add_button("Eat %s (%d in pack)" % [f.display_name.to_lower(), int(Camp.food[id])], func(): _say(Camp.eat(id)))


func _toggle_button() -> void:
	add_button("Energy and hunger: %s" % ("On" if Camp.enabled else "Off"), func(): Camp.set_enabled(not Camp.enabled); refresh())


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
