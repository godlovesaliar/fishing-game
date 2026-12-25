extends SceneTree
## The pack menu with a controller: L3 opens it, the D-pad goes from thing to thing and
## reaches all of them, Cross eats, Triangle flips to the gear side and back, Circle closes
## and the angler can walk again without casting or opening the fish log.
##   godot --headless -s tests/pack_test.gd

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
	var menu = main.pack_menu
	var camp = root.get_node("Camp")
	var hb = root.get_node("HomeBase")
	var gs = root.get_node("GameState")
	camp.food = {&"sandwich": 2}
	hb.pack = {"stones": 0, "sticks": 0, "logs": 0}
	hb.has_axe = false
	hb.haul = []
	gs.gear = {}
	gs.creel = []
	gs.finds = []
	await _tap(JOY_BUTTON_LEFT_STICK)
	_expect(menu.visible, "L3 opens the pack")
	_expect(main.overworld.player.locked, "the angler stands still meanwhile")
	_expect(menu._entries.keys() == ["food:sandwich"], "only what you carry is laid out")
	await _tap(JOY_BUTTON_A)
	_expect(camp.food.get(&"sandwich", 0) == 1 and menu._entries.size() == 1, "Cross eats one")
	await _tap(JOY_BUTTON_A)
	_expect(not camp.food.has(&"sandwich") and menu._entries.is_empty() and menu._sel == "", "eating the last one clears it away")
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await _tap(JOY_BUTTON_Y)
	_expect(menu.view.gear, "an empty pack still flips to the gear side")
	await _tap(JOY_BUTTON_LEFT_STICK)
	_expect(not menu.visible, "L3 closes it")
	await create_timer(0.5).timeout
	_expect(not menu.visible, "and it stays closed")
	# a full pack
	hb.pack = {"stones": 12, "sticks": 12, "logs": 3}
	hb.has_axe = true
	for k in ["tire", "boot", "bucket", "bottle", "board", "cart"]:
		hb.haul.append({"id": "t_" + k, "kind": k})
	camp.food = {&"sandwich": 2, &"trail_mix": 2, &"canned_stew": 1}
	for g in root.get_node("DB").gear:
		gs.gear[g] = 1
	gs.creel = [{"species": "largemouth", "weight": 3.0, "length": 17.0}]
	gs.finds = ["antler"]
	await _tap(JOY_BUTTON_LEFT_STICK)
	_expect(menu._entries.size() == 20, "everything carried is laid out (%d things)" % menu._entries.size())
	_expect(menu._entries.size() == menu.view.keys().size(), "each with its model")
	# every thing can be reached with the D-pad from where it starts
	var seen := {menu._sel: true}
	var todo := [menu._sel]
	while not todo.is_empty():
		var at: String = todo.pop_back()
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			menu._sel = at
			menu._move(d)
			if not seen.has(menu._sel):
				seen[menu._sel] = true
				todo.append(menu._sel)
	var missed: Array = menu._entries.keys().filter(func(k): return not seen.has(k))
	_expect(missed.is_empty(), "the D-pad reaches everything %s" % ", ".join(missed))
	menu._sel = "gear:headlamp"
	var was: bool = gs.headlamp_on
	await _tap(JOY_BUTTON_A)
	_expect(gs.headlamp_on != was, "Cross switches the headlamp")
	await _tap(JOY_BUTTON_Y)
	_expect(menu.view.gear, "Triangle goes to the gear side")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_expect(menu.view.slot == "waist", "the D-pad picks a slot")
	await _tap(JOY_BUTTON_Y)
	_expect(not menu.view.gear, "Triangle comes back")
	await _tap(JOY_BUTTON_B)
	await create_timer(0.6).timeout
	_expect(not menu.visible and not main.fish_log.visible, "Circle closes it without opening the fish log")
	_expect(main.overworld.player.state == main.overworld.player.State.WALK and not main.overworld.player.locked, "the angler can walk")
	print("pack test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails.append(what)
