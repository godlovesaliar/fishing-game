extends SceneTree
## Wearable gear: buying puts it on, the effects work, the pack menu changes it, waders
## let you into the shallows and stay on while you're there, and it's all saved.
##   godot --headless -s tests/wear_test.gd

var _fails: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _tap(b: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		await _f(3)


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(10)
	main.help.close()
	await create_timer(0.5).timeout
	var gs = root.get_node("GameState")
	var hb = root.get_node("HomeBase")
	var camp = root.get_node("Camp")
	var clock = root.get_node("WorldClock")
	var p = main.overworld.player
	var map = main.overworld.map
	var LM = load("res://scripts/overworld/lake_map.gd")
	gs.worn = {}
	gs.cash = 1000
	for id in load("res://scripts/core/wear.gd").ITEMS:
		gs.gear.erase(id)
		_expect(root.get_node("DB").gear.has(id), "%s is in the shop's data" % id)
	_expect(main.iso.player_model.model.look.bottom != "Waders", "no waders to start with")
	# the shallows
	var wet := Vector2.INF
	var deep := Vector2.INF
	for y in range(1, map.height - 1):
		for x in range(1, map.width - 1):
			var around := ""
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					around += map.char_at(Vector2i(x + dx, y + dy))
			if around == "111111111":
				wet = LM.tile_center(Vector2i(x, y))
			elif around == "333333333":
				deep = LM.tile_center(Vector2i(x, y))
	_expect(not p._feet_ok(wet), "you can't walk into the water without waders")
	_expect(gs.buy_gear(&"waders") and gs.wearing(&"waders"), "buying waders puts them on")
	_expect(main.iso.player_model.model.look.bottom == "Waders", "and the angler shows them")
	_expect(main.slice.angler.model.look.bottom == "Waders", "in the side view too")
	_expect(p._feet_ok(wet), "waders let you into the shallows")
	_expect(not p._feet_ok(deep), "but not where it's deeper")
	# carrying
	_expect(hb.carry("logs") == 3 and hb.haul_max() == 6, "the plain pack's limits")
	gs.buy_gear(&"rod_quiver")
	_expect(gs.wearing(&"rod_quiver"), "the quiver goes on the empty back")
	gs.buy_gear(&"big_pack")
	_expect(gs.wearing(&"rod_quiver") and not gs.wearing(&"big_pack"), "the big pack waits: the back is taken")
	gs.put_on("back", &"big_pack")
	_expect(hb.carry("logs") == 5 and hb.haul_max() == 9, "the big pack carries more")
	hb.pack.stones = 18
	gs.put_on("back", &"rod_quiver")
	_expect(hb.space("stones") == 0 and hb.pack.stones == 18, "taking it off keeps what you have, with no room for more")
	var meals: int = camp.food_capacity()
	gs.buy_gear(&"fanny_pack")
	_expect(camp.food_capacity() == meals + 4, "the fanny pack holds four more meals")
	gs.buy_gear(&"rain_jacket")
	camp.enabled = true
	clock.weather = &"rain"
	camp.energy = 100.0
	camp.drain(10.0)
	_expect(is_equal_approx(camp.energy, 94.0), "the rain jacket saves energy in the rain")
	clock.weather = &"overcast"
	camp.energy = 100.0
	camp.drain(10.0)
	_expect(is_equal_approx(camp.energy, 90.0), "and makes no difference in the dry")
	# swapping rods
	gs.owned_rods.assign([&"medium_spinning", &"mh_baitcaster"])
	gs.equip_rod(&"medium_spinning")
	await _f(3)
	for down in [1.0, 0.0]:
		var e := InputEventJoypadMotion.new()
		e.axis = JOY_AXIS_TRIGGER_LEFT
		e.axis_value = down
		Input.parse_input_event(e)
		await _f(3)
	_expect(gs.equipped_rod == &"mh_baitcaster", "L2 swaps to the other rod")
	# the menu
	await _tap(JOY_BUTTON_B)
	await _tap(JOY_BUTTON_RIGHT_SHOULDER)
	var menu = main.pack_menu
	menu._slot = 3
	menu._update()
	await _tap(JOY_BUTTON_A)
	_expect(not gs.wearing(&"waders"), "Cross takes the waders off")
	_expect(menu.view.angler.model.look.bottom != "Waders", "the angler in the menu changes")
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_expect(gs.wearing(&"waders"), "Right puts them back on")
	menu.close()
	await create_timer(0.4).timeout
	p.position = wet
	_expect(p.wading(), "standing in the shallows counts as wading")
	main._open_menu(menu)
	await _f(3)
	menu.flip()
	menu._slot = 3
	menu._change(1)
	_expect(gs.wearing(&"waders"), "waders stay on in the water")
	menu.close()
	gs.save_game()
	gs.worn = {}
	gs.load_game()
	_expect(gs.wearing(&"waders") and gs.wearing(&"rod_quiver") and gs.wearing(&"rain_jacket") and gs.wearing(&"fanny_pack"), "what you wear is saved")
	gs.reset_progress()
	_expect(gs.worn.is_empty(), "a new game starts with none of it")
	gs.new_game()
	print("wear test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails.append(what)
