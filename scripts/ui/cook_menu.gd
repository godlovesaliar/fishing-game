class_name CookMenu
extends MenuBase
## Cooking, at your fire ring (Square by it). A 3D scene down low by the fire, in the
## real world round it (CookView): your kept fish on a flat rock, cooked fish at its
## front edge, your bread and fish sandwiches beside it, your logs and sticks on the
## right. Cross on a raw fish cooks it: it goes in your pack as a cooked fish and back
## on the rock. Cross on a cooked fish eats it; Triangle lays it in bread for a fish
## sandwich (in your pack). Pick the logs to add one to the fire, the sticks to light it.
## Cooking needs the fire lit, a cook kit and a free meal slot in your pack.
## The watch in the corner shows energy and fed, as in the HUD.

signal message(text: String)

var tile := Vector2i.ZERO    # where you stand (set by main)
var world: IsoWorld          # the lake world, to draw the scene in (set by main)
var spot := Vector2.ZERO     # the ring, on the map (world x/z)
var from := Vector2.ZERO     # where you stand, on the map

var view: CookView
var _entries := {}           # key -> {name, sub, act, alt, ok, alt_ok, why}
var _sel := ""
var _said := ""              # the last thing that happened, on the note
var _note: Control
var _note_n := 0
var _marks: Control


func title() -> String:
	return "Cooking"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


func build() -> void:
	_said = ""
	view = CookView.new()
	view.world = world
	canvas.add_child(view)
	view.setup(page_size(), spot, from)
	_note = Control.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_note)
	_marks = Control.new()
	_marks.size = page_size()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	canvas.add_child(_marks)
	_lay_out()
	_sel = _first_fish()
	if _sel == "" and not _entries.is_empty():
		_sel = _entries.keys()[0]
	_update()


# ------------------------------------------------------------ what's here

func _fire() -> bool:
	return HomeBase.fire_near(tile)


func _kit() -> bool:
	return GameState.has_gear(&"cook_kit")


func _lay_out() -> void:
	_entries.clear()
	view.clear_things()
	view.set_fire(_fire(), HomeBase.have("logs", tile))
	var cook_ok := _fire() and _kit() and Camp.can_cook()
	var why := ""
	if not _kit():
		why = "Needs a cook kit"
	elif not _fire():
		why = "Light the fire first"
	elif not Camp.can_cook():
		why = "Pack full"
	# up to six kept fish on the back of the rock, two rows of three
	var n := mini(GameState.creel.size(), 6)
	for i in n:
		var c: Dictionary = GameState.creel[i]
		var sp: FishSpecies = DB.species.get(StringName(c.species))
		if sp == null:
			continue
		var key := "fish:%d" % i
		var long := clampf(0.12 + float(c.length) * 0.013, 0.16, 0.3)
		view.lay_on_rock(key, CookView.fish_model(sp, long), _slot(i % 3, i / 3), Vector2(long * 0.6, 0.08))
		_entries[key] = {"name": sp.display_name, "sub": "%.1f lb" % float(c.weight), "act": "cook", "alt": "",
			"ok": cook_ok, "alt_ok": false, "why": why}
	# cooked fish (in your pack) along the rock's front edge
	Camp._sync_cooked()
	var sand_ok := Camp.can_make_sandwich()
	for i in mini(Camp.cooked.size(), 3):
		var e: Dictionary = Camp.cooked[i]
		var sp := CookedFish.species(e)
		var w := float(e.get("weight", 0.6))
		var long := clampf(0.12 + CookedFish.length(e) * 0.013, 0.16, 0.3)   # (as big as it was raw)
		var key := "cooked:%d" % i
		view.lay_on_rock(key, CookView.cooked_model(sp, long), _slot(i, 2), Vector2(long * 0.6, 0.08))
		var nm: String = (DB.food[&"cooked_fish"] as FoodData).display_name
		_entries[key] = {"name": nm, "sub": (sp.display_name + "  " if e.get("species", "") != "" else "") + "%.1f lb" % w, "act": "eat", "alt": "sandwich",
			"ok": true, "alt_ok": sand_ok, "why": "" if sand_ok else "Sandwich: %d bread" % Camp.SANDWICH_BREAD}
	var fs_n := int(Camp.food.get(&"fish_sandwich", 0))
	if fs_n > 0:
		var f: FoodData = DB.food[&"fish_sandwich"]
		var stack := Node3D.new()
		for k in mini(fs_n, 3):
			var one := PackView.fitted(ItemView.model_for(f), Vector3(0.14, 0.06, 0.13))
			one.position = Vector3(0.01 * sin(k * 2.0), k * 0.047, 0.01 * cos(k * 2.0))
			one.rotation.y = k * 0.5
			stack.add_child(one)
		view.lay("sandwich", stack, Vector2(CookView.BREAD_AT.x, CookView.BREAD_AT.z), Vector2(0.09, 0.08))
		_entries["sandwich"] = {"name": f.display_name, "sub": "x%d" % fs_n, "act": "eat", "alt": "", "ok": true, "alt_ok": false, "why": ""}
	var bread := GameState.lure_count(&"bread")
	if bread > 0 and DB.lure(&"bread"):
		var loaf := PackView.fitted(BreadLoaf.make_open(), Vector3(0.30, 0.14, 0.26))
		loaf.rotation.y = 0.3
		view.lay("bread", loaf, Vector2(-0.41, 0.53), Vector2(0.17, 0.11))
		_entries["bread"] = {"name": DB.lure(&"bread").display_name, "sub": "x%d" % bread, "act": "", "alt": "", "ok": false, "alt_ok": false,
			"why": "Sandwich: %d bread" % Camp.SANDWICH_BREAD}
	_lay_coffee()
	var lg := HomeBase.have("logs", tile)
	if lg > 0:
		view.lay("logs", view.logs(lg), Vector2(0.64, -0.06), Vector2(0.17, 0.16))
		_entries["logs"] = {"name": "Logs", "sub": "x%d" % lg, "act": "log", "alt": "", "ok": true, "alt_ok": false, "why": ""}
	var fs := int(GameState.gear.get(&"firestarter", 0))
	if fs > 0 and DB.gear.has(&"firestarter"):
		var f := PackView.fitted(ItemView.model_for(DB.gear[&"firestarter"]), Vector3(0.16, 0.06, 0.06))
		f.rotation.y = -0.4
		view.lay("firestarter", f, Vector2(0.36, 0.58), Vector2(0.1, 0.07))
		_entries["firestarter"] = {"name": DB.gear[&"firestarter"].display_name, "sub": "x%d" % fs, "act": "firestarter", "alt": "", "ok": true, "alt_ok": false, "why": ""}
	var st := HomeBase.have("sticks", tile)
	if st > 0:
		view.lay("sticks", view.sticks(st), Vector2(0.62, 0.4), Vector2(0.14, 0.1))
		var enough := st >= HomeBase.FIRE_STICKS
		_entries["sticks"] = {"name": "Sticks", "sub": "x%d" % st, "act": "sticks", "alt": "", "ok": enough, "alt_ok": false,
			"why": "" if enough else "Needs %d sticks" % HomeBase.FIRE_STICKS}
	if not _entries.has(_sel):
		_sel = _entries.keys()[0] if not _entries.is_empty() else ""


## Your coffee pot and its mug, and the bag of grounds beside them.
func _lay_coffee() -> void:
	var left := Camp.coffee_left()
	var has_pot := GameState.has_gear(&"coffee_pot")
	var why := ""
	if not has_pot:
		why = "Needs a coffee pot"
	elif left <= 0:
		why = "Needs coffee grounds"
	elif not _fire():
		why = "Light the fire first"
	if has_pot:
		view.lay("coffee", CookView.coffee_things(), CookView.COFFEE_AT, Vector2(0.12, 0.08))
		_entries["coffee"] = {"name": DB.gear[&"coffee_pot"].display_name, "sub": "Cups left: %d" % left if left > 0 else "", "act": "coffee", "alt": "",
			"ok": why == "", "alt_ok": false, "why": why}
	if left > 0:
		view.lay("grounds", CoffeeKit.grounds(), CookView.GROUNDS_AT, Vector2(0.065, 0.055))
		_entries["grounds"] = {"name": DB.gear[&"coffee_grounds"].display_name, "sub": "Cups left: %d" % left, "act": "coffee" if has_pot else "", "alt": "",
			"ok": why == "", "alt_ok": false, "why": why}


## A spot on the rock: column 0-2, row 0-1 the raw fish at the back, row 2 cooked at the front.
func _slot(col: int, row: int) -> Vector2:
	return Vector2(CookView.ROCK_AT.x + (col - 1) * 0.23, CookView.ROCK_AT.z - 0.08 + row * 0.15)


func _first_fish() -> String:
	for pre in ["cooked:", "fish:"]:
		for k in _entries:
			if k.begins_with(pre):
				return k
	return ""


func _act_label(act: String) -> String:
	match act:
		"cook": return "cook"
		"eat": return "eat"
		"sandwich": return "sandwich"
		"coffee": return "make coffee"
		"log": return "add log" if _fire() else "light fire"
		"firestarter": return "add" if _fire() else "light fire"
		"sticks": return "add sticks" if _fire() else "light fire"
	return ""


# ------------------------------------------------------------ input

func _process(_dt: float) -> void:
	if visible and _marks:
		_marks.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if view and view.busy():
		if event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()   # (let the fish finish cooking first)
		return
	var dir := GameInput.nav_dir(event)
	if dir != Vector2i.ZERO:
		_move(dir)
	elif event.is_action_pressed("ui_accept"):
		_do(false)
	elif event.is_action_pressed("tackle"):
		_do(true)
	else:
		super._unhandled_input(event)
		return
	get_viewport().set_input_as_handled()


func _move(dir: Vector2i) -> void:
	if _sel == "" or not view.keys().has(_sel):
		return
	var from := view.place_of(_sel)
	var best := ""
	var best_d := INF
	for key in view.keys():
		var d: Vector2 = view.place_of(key) - from
		var ahead := d.dot(Vector2(dir))
		var off := absf(d.dot(Vector2(dir).orthogonal()))
		if ahead < 0.04 or off > ahead * 2.5:
			continue
		if ahead + off * 2.0 < best_d:
			best_d = ahead + off * 2.0
			best = key
	if best != "":
		_sel = best
		Sfx.play("ui_move_01", 0.25)
	_update()


func _do(alt: bool) -> void:
	if not _entries.has(_sel):
		return
	var e: Dictionary = _entries[_sel]
	var act: String = e.alt if alt else e.act
	if act != "" and not (e.alt_ok if alt else e.ok):
		Sfx.play("ui_deny_01", 0.35)
	if act == "" or not (e.alt_ok if alt else e.ok):
		return
	var lit := _fire()
	match act:
		"cook":
			Sfx.play_any("cook_sizzle", 0.5)
			var i := int(_sel.trim_prefix("fish:"))
			view.cook(_sel, _slot(mini(Camp.cooked.size(), 2), 2), func():
				_say(Camp.cook(i))
				_relay())
			_update()
		"eat":
			if _sel == "sandwich":
				view.eat(_sel, func():
					if Camp.hold(&"fish_sandwich"):
						close())
			else:
				var i := int(_sel.trim_prefix("cooked:"))
				view.eat(_sel, func():
					if Camp.hold_cooked(i):
						close())   # (eaten from the hand, sitting or walking: EatPose)
			_update()
		"sandwich":
			Sfx.play("ui_select_01", 0.35)
			var i := int(_sel.trim_prefix("cooked:"))
			view.sandwich(_sel, func():
				_say(Camp.make_fish_sandwich(i))
				_relay())
			_update()
		"coffee":
			Sfx.play("ui_select_01", 0.35)
			view.brew("coffee", func():
				if Camp.make_coffee():
					close())
			_update()
		"log":
			if (HomeBase.add_log(tile) if _fire() else HomeBase.light_with(tile, "logs")):
				_fire_sound(lit)
				_relay()
		"firestarter":
			if HomeBase.light_with(tile, "firestarter"):
				_fire_sound(lit)
				_relay()
		"sticks":
			if HomeBase.light_fire(tile):
				_fire_sound(lit)
				_relay()


## Wood on the fire, or the match that starts it.
func _fire_sound(was_lit: bool) -> void:
	if not was_lit:
		Sfx.play("camp_fire_light_01", 0.5)
	elif Sfx.has("camp_fire_build_01"):
		Sfx.play_any("camp_fire_build", 0.5)
	else:
		Sfx.play("rod_bail_close_01", 0.4)


func _say(text: String) -> void:
	_said = text
	if text != "":
		message.emit(text)


func _relay() -> void:
	var keep := _sel
	_lay_out()
	if _entries.has(keep):
		_sel = keep
	else:
		var f := _first_fish()
		if f != "":
			_sel = f
	_update()


# ------------------------------------------------------------ the note

func _update() -> void:
	view.selected = _sel
	_build_note()


func _build_note() -> void:
	_note_n += 1
	var mine := _note_n
	for ch in _note.get_children():
		ch.queue_free()
	_note.modulate.a = 0.0
	var w := 128.0
	var paper := Paper.panel(_note, Rect2(0, 0, w, 10), Paper.box(Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	var col := VBoxContainer.new()
	col.position = Vector2(8, 7)
	col.custom_minimum_size = Vector2(w - 16, 0)
	col.add_theme_constant_override("separation", 1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_child(col)
	var ink := Gauges.DARK
	var soft := Color("4f463a")
	if _entries.has(_sel) and not view.busy():
		var e: Dictionary = _entries[_sel]
		Paper.text(col, Vector2.ZERO, e.name, 11, ink, true, w - 16)
		if e.sub != "":
			Paper.text(col, Vector2.ZERO, e.sub, 9, soft, true, w - 16)
		if e.why != "":
			Paper.text(col, Vector2.ZERO, e.why, 8, Paper.RED if not e.ok else soft, false, w - 16)
		if _sel.begins_with("cooked:"):
			Paper.text(col, Vector2.ZERO, "Bread %d" % GameState.lure_count(&"bread"), 8, soft)
		if _sel.begins_with("fish:") or _sel.begins_with("cooked:") or _sel == "sandwich":
			Paper.text(col, Vector2.ZERO, "Meals %d / %d" % [Camp.food_count(), Camp.food_capacity()], 8, soft)
	elif view.busy():
		Paper.text(col, Vector2.ZERO, "Making coffee" if _sel in ["coffee", "grounds"] else "Cooking", 11, ink, true, w - 16)
	else:
		Paper.text(col, Vector2.ZERO, "Nothing to cook", 11, ink, true, w - 16)
	Paper.text(col, Vector2.ZERO, ("Fire: %.0f h left" % HomeBase.fire_hours_left()) if _fire() else "Fire out", 8, soft)
	if _said != "":
		Paper.text(col, Vector2.ZERO, _said, 7, soft, false, w - 16)
	await get_tree().process_frame
	if mine != _note_n or not is_instance_valid(col):
		return
	paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
	_note.position = Vector2(480 - w - 10, 12)
	_note.rotation = 0.015
	_note.modulate.a = 1.0
	var tape := ColorRect.new()
	tape.color = Color(0.86, 0.82, 0.69, 0.75)
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tape.position = Vector2(w * 0.5 - 16, -5)
	tape.size = Vector2(32, 10)
	tape.rotation = -0.05
	_note.add_child(tape)


func _draw_marks() -> void:
	if Camp.enabled:
		var ec := Gauges.SLATE if Camp.is_well_rested() else (Gauges.RUST if Camp.energy < Camp.ENERGY_LOW else Gauges.MOSS)
		Gauges.watch(_marks, Vector2(24, 233), WorldClock.minutes, WorldClock.day, Camp.energy / 100.0, Camp.fullness / 100.0,
			ec, Gauges.SLATE if Camp.is_well_fed() else Gauges.RUST)
	if view == null or view.busy():
		return
	var pairs := [["move", "pick"]]
	if _entries.has(_sel):
		var e: Dictionary = _entries[_sel]
		if e.act != "" and e.ok:
			pairs.append(["accept", _act_label(e.act)])
		if e.alt != "" and e.alt_ok:
			pairs.append(["tackle", _act_label(e.alt)])
	pairs.append(["cancel", "close"])
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	if view:
		view.stop()
	super.close()
