extends SceneTree
## Things in reach of each other: the tent, the fire and the canoe on one bank. Square goes to
## what you face, the D-pad switches, holding Cross lifts the canoe and puts it down. The menu
## buttons, the headlamp on R3, and the hookset only on a pull up.
##   godot -s tests/controls_test.gd      (with a window it saves shots too)

var fails := 0
var main
var p


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _btn(b: int, secs := 0.1) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(secs)
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await _wait(0.15)


func _stick(y: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_RIGHT_Y
	e.axis_value = y
	Input.parse_input_event(e)
	await process_frame
	await process_frame


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 3:
		await process_frame
	DirAccess.make_dir_recursive_absolute("res://tests/screenshots")
	root.get_texture().get_image().save_png("res://tests/screenshots/controls_%s.png" % name)


func _kind() -> String:
	return String(main._pick().get("kind", "rod"))


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var home = root.get_node("HomeBase")
	var camp = root.get_node("Camp")
	gs.show_title = false
	gs.new_game()
	gs.reset_progress()
	story.auto_intro = false
	story.begin()
	gs.map_id = &"turner_pond"
	story.flags["canoe_found"] = true
	gs.gear[&"headlamp"] = 1
	gs.gear[&"tent"] = 1
	gs.owned_rods.append(&"ultralight_spinning")
	gs.equipped_rod = &"ultralight_spinning"
	gs.owned_rods.append(&"medium_spinning")
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	while main._loaded == null or main.lessons == null or main.iso == null or main.iso.player_model == null or not main.overworld.visible and main.mode != main.Mode.OVERWORLD:
		await process_frame
		if main.help != null and main.help.is_inside_tree():
			break
	await _wait(1.5)
	if main.help.visible:
		main.help.close()
	root.get_node("Settings").tips = false
	root.get_node("WorldClock").minutes = 11.0 * 60.0
	p = main.overworld.player
	var b = main.overworld.boat
	var map = main.overworld.map
	# a bank with the canoe floating off it, the tent and a fire ring behind
	var spot := Vector2.INF
	for y in range(170, 200):
		for x in range(40, 110):
			var t := Vector2i(x, y)
			if spot == Vector2.INF and map.is_walkable(t) and map.is_walkable(t + Vector2i(-1, 0)) and map.is_walkable(t + Vector2i(-2, 0)) \
					and map.is_walkable(t + Vector2i(0, 1)) and map.is_walkable(t + Vector2i(-1, 1)) and map.is_walkable(t + Vector2i(-1, -1)) and map.is_walkable(t + Vector2i(0, -1)) \
					and map.is_water(t + Vector2i(1, 0)) and map.is_water(t + Vector2i(2, 0)) and map.is_water(t + Vector2i(1, 1)) and map.is_water(t + Vector2i(1, -1)):
				spot = Vector2(t) + Vector2(0.5, 0.5)
	check(spot != Vector2.INF, "found a bank %s" % spot)
	b.position = (spot + Vector2(1.3, 0)) * 16.0
	b.heading = PI / 2.0
	b.ashore = false
	b.carried = false
	p.position = spot * 16.0
	home.pack.stones = 20
	home.build_ring_at(spot + Vector2(-0.3, 1.1), 0.0)
	camp.pitch_at(spot + Vector2(-1.2, -0.5), 0.0)
	await _wait(1.0)
	p.busy_t = 0.0
	p.facing = Vector2.RIGHT
	await _wait(0.2)
	print("    in reach: ", main._targets().map(func(t): return [t.kind, snappedf(t.d, 0.1)]))
	check(_kind() == "board", "facing the canoe: board (%s)" % _kind())
	main.iso.zoom = 7.0
	await _wait(1.0)
	await _shot("1_canoe")
	p.facing = Vector2(-1.2, -0.5).normalized()
	await _wait(0.2)
	check(_kind() == "tent", "facing the tent: Camp (%s)" % _kind())
	await _shot("2_tent")
	p.facing = Vector2(-0.3, 1.0).normalized()
	await _wait(0.2)
	check(_kind() in ["fire", "rest"], "facing the fire (%s)" % _kind())
	await _shot("3_fire")
	print("    prompts ", main.overworld.prompts())
	var seen := {}
	for i in main._choices().size():
		await _btn(JOY_BUTTON_DPAD_RIGHT)
		seen[_kind()] = true
	check(seen.has("board") and seen.has("tent") and seen.has("fire") and seen.has("rod"), "the D-pad goes through them all %s" % [seen.keys()])
	for i in 6:
		if _kind() == "rod":
			break
		await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _shot("4_rod")
	await _btn(JOY_BUTTON_X)
	check(p.rod_out(), "Square takes the rod out with the fire in reach")
	await _btn(JOY_BUTTON_X)
	check(p.rod_stowed, "and stows it")
	for i in 6:
		if _kind() == "tent":
			break
		await _btn(JOY_BUTTON_DPAD_LEFT)
	await _btn(JOY_BUTTON_X)
	check(main.tent_menu.visible, "Square opens the tent with the canoe alongside")
	main.tent_menu.close()
	await _wait(0.5)
	var drag: float = gs.drag
	await _btn(JOY_BUTTON_RIGHT_SHOULDER)
	check(gs.drag == drag, "R1 leaves the drag alone on foot")
	await _btn(JOY_BUTTON_A, 0.7)
	check(p.carrying == "canoe", "holding Cross lifts the canoe")
	await _wait(0.5)
	await _shot("5_carry")
	await _btn(JOY_BUTTON_X)
	check(p.carrying == "canoe", "Square doesn't put it down")
	await _btn(JOY_BUTTON_A, 0.7)
	check(p.carrying == "", "holding Cross puts it down")
	await _wait(0.5)
	# the same buttons open and close each menu
	for k in [[JOY_BUTTON_B, main.pack_menu, "Circle: pack"], [JOY_BUTTON_LEFT_STICK, main.journal, "L3: journal"], [JOY_BUTTON_Y, main.tackle, "Triangle: tackle"],
			[JOY_BUTTON_BACK, main.map_menu, "Create: map"], [JOY_BUTTON_TOUCHPAD, main.camp_menu, "touchpad: camp"], [JOY_BUTTON_START, main.help, "Options: pause"]]:
		await _btn(k[0])
		await _wait(0.5)
		var up: bool = k[1].visible
		if k[1] in [main.tackle, main.pack_menu]:
			await _shot("menu_" + String(k[2]).get_slice(": ", 1))
		await _btn(k[0])
		await _wait(0.5)
		check(up and not k[1].visible and main.mode == main.Mode.OVERWORLD, k[2] + " opens and closes")
	main._open_menu(main.help)
	await _wait(0.4)
	main.help._turn("controls")
	await _wait(0.4)
	await _shot("6_controls_page")
	main.help.close()
	await _wait(0.5)
	var on: bool = gs.headlamp_on
	await _btn(JOY_BUTTON_RIGHT_STICK)
	check(gs.headlamp_on != on, "R3 switches the headlamp")
	await _btn(JOY_BUTTON_RIGHT_STICK)
	# in the canoe, by the bank
	p.position = spot * 16.0
	b.position = (spot + Vector2(1.3, 0)) * 16.0
	b.ashore = false
	p._board()
	await _wait(0.4)
	print("    prompts ", main.overworld.prompts())
	await _shot("7_boat")
	# out fishing at night
	root.get_node("WorldClock").minutes = 23.0 * 60.0
	p.rod_stowed = false
	main._on_cast_landed(p.position, p.position + Vector2(90, 0), true)
	var uw = main.underwater
	for i in 400:
		await process_frame
		if uw.phase == uw.Phase.RETRIEVE:
			break
	await _wait(0.8)
	await _shot("8_night_lamp")
	drag = gs.drag
	await _btn(JOY_BUTTON_RIGHT_SHOULDER)
	check(gs.drag > drag, "R1 is the drag in the 2D view")
	gs.set_drag(drag)
	print("    phase ", uw.phase, " lamp ", gs.headlamp_on)
	await _btn(JOY_BUTTON_RIGHT_STICK)
	print("    phase ", uw.phase, " lamp ", gs.headlamp_on)
	check(not gs.headlamp_on, "R3 switches the headlamp there too")
	await _wait(0.6)
	await _shot("9_night_dark")
	var gi = root.get_node("GameInput")
	await _stick(1.0)
	var lifted := false
	for y in [0.0, 0.9, 0.0]:
		await _stick(y)
		lifted = lifted or gi.rod_lift_this_frame
	check(not lifted, "the stick pulled down doesn't set the hook")
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_RIGHT_Y
	e.axis_value = -1.0
	Input.parse_input_event(e)
	for i in 4:
		await process_frame
		lifted = lifted or gi.rod_lift_this_frame
	check(lifted, "pulled up it does")
	await _stick(0.0)
	print("controls: %d failed" % fails)
	quit(1 if fails > 0 else 0)
