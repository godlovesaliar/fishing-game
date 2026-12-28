extends SceneTree
## R2 with the rod out casts, with it stowed it sprints or drives the boat; holding R2 while the
## rod comes out never casts; boarding and stepping off stow the rod.
##   godot -s tests/r2_cast_test.gd

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _ticks(n: int) -> void:
	await process_frame   # (so the event just sent has gone through)
	for i in n:
		await physics_frame


func _axis(axis: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)


func _button(b: int, on: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	Input.parse_input_event(e)


func _tap_axis(a: int) -> void:
	_axis(a, 1.0)
	await _ticks(3)
	_axis(a, 0.0)
	await _ticks(3)


func _tap(b: int) -> void:
	_button(b, true)
	await _ticks(3)
	_button(b, false)
	await create_timer(0.4).timeout


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	DirAccess.make_dir_recursive_absolute("res://tests/screenshots")
	root.get_texture().get_image().save_png("res://tests/screenshots/%s.png" % name)


func _run() -> void:
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _ticks(5)
	main.help.close()
	await _ticks(30)
	var p = main.overworld.player
	var b = main.overworld.boat
	var map = main.overworld.map
	var R2 := JOY_AXIS_TRIGGER_RIGHT

	# --- on foot: Cross does nothing in the open, R2 takes the rod out and casts
	p.position = Vector2(map.player_start) * 16.0 + Vector2(8, 8)
	_button(JOY_BUTTON_A, true)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	await _ticks(4)
	check(not p.jogging and p.state == p.State.WALK, "Cross neither sprints nor casts")
	_button(JOY_BUTTON_A, false)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _ticks(4)
	_axis(R2, 1.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	await _ticks(4)
	check(p.jogging and p.state == p.State.WALK and p.rod_stowed, "rod stowed: R2 sprints, and leaves the rod alone")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _tap_axis(JOY_AXIS_TRIGGER_LEFT)
	check(p.rod_stowed, "L2 leaves the rod stowed")
	_button(JOY_BUTTON_X, true)
	await _ticks(3)
	_button(JOY_BUTTON_X, false)
	await _ticks(3)
	check(p.rod_out() and p.state == p.State.WALK, "Square takes the rod out, R2 still down: no cast")
	_axis(JOY_AXIS_LEFT_X, 1.0)
	await _ticks(4)
	check(not p.jogging, "rod out: R2 doesn't sprint")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(R2, 0.0)
	await _ticks(4)
	_axis(R2, 1.0)
	await _ticks(4)
	check(p.state == p.State.AIM, "a fresh pull of R2 aims")
	_button(JOY_BUTTON_B, true)
	await _ticks(2)
	_button(JOY_BUTTON_B, false)
	_axis(R2, 0.0)
	await _ticks(4)
	check(p.state == p.State.WALK and main.mode == main.Mode.OVERWORLD, "Circle cancels the cast (and only that)")

	# --- out on open water, far from any bank
	var spot := Vector2.INF
	for y in range(4, map.height - 4):
		for x in range(4, map.width - 4):
			var open := true
			for dy in range(-4, 5):
				for dx in range(-4, 5):
					var t := Vector2i(x + dx, y + dy)
					if not map.is_water(t) or map.depth_at_tile(t) < 1.0:
						open = false
			if open:
				spot = Vector2(x, y) * 16.0 + Vector2(8, 8)
	check(spot != Vector2.INF, "found open water")
	b.position = spot
	b.ashore = false
	b.carried = false
	p._board()
	await _ticks(5)
	check(p.rod_stowed, "boarding stows the rod")
	_axis(R2, 1.0)
	await _ticks(40)
	check(b.speed > 5.0 and p.state == p.State.BOAT, "rod stowed: R2 drives (%.1f)" % b.speed)
	_button(JOY_BUTTON_X, true)
	await _ticks(3)
	_button(JOY_BUTTON_X, false)
	await _ticks(40)
	check(p.rod_out() and p.state == p.State.BOAT, "rod out with R2 still down: no cast")
	var going: float = b.speed
	await _ticks(60)
	check(b.speed < going or b.speed == 0.0, "rod out: the boat drifts to a stop (%.1f)" % b.speed)
	await _shot("r2_boat_rod_out")
	_axis(R2, 0.0)
	await _ticks(4)
	_axis(R2, 1.0)
	await _ticks(20)
	check(p.state == p.State.AIM, "a fresh pull of R2 aims")
	_axis(R2, 0.0)
	await _ticks(3)
	check(p.state == p.State.FLIGHT, "letting go casts")
	await create_timer(2.5).timeout
	check(main.mode == main.Mode.UNDERWATER, "and the lure lands in the water")
	_button(JOY_BUTTON_B, true)
	await _ticks(2)
	_button(JOY_BUTTON_B, false)
	await create_timer(3.0).timeout
	check(p.state == p.State.BOAT and p.rod_out(), "back in the boat, rod still out")

	# --- the quiver works in the boat: L2 swaps with the rod out, and is reverse with it stowed
	var gs = root.get_node("GameState")
	if not &"ultralight_spinning" in gs.owned_rods:
		gs.owned_rods.append(&"ultralight_spinning")
	if not &"medium_spinning" in gs.owned_rods:
		gs.owned_rods.append(&"medium_spinning")
	await _tap_axis(JOY_AXIS_TRIGGER_LEFT)
	check(p.rod_out() and p.state == p.State.BOAT, "no quiver: L2 leaves the rod alone in the boat")
	gs.worn["back"] = &"rod_quiver"
	check(p.can_swap_rod(), "wearing the quiver, two rods or more")
	var was: StringName = gs.equipped_rod
	await _tap_axis(JOY_AXIS_TRIGGER_LEFT)
	check(gs.equipped_rod != was and p.rod_out(), "L2 swaps rods in the boat (%s to %s)" % [was, gs.equipped_rod])
	p.toggle_rod()
	was = gs.equipped_rod
	b.speed = 0.0
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await _ticks(30)
	check(b.speed < -1.0 and gs.equipped_rod == was and p.rod_stowed, "rod stowed: L2 is reverse (%.1f)" % b.speed)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await _ticks(4)
	p.toggle_rod()

	# --- by the bank: a tap works the rod, a hold steps ashore
	for y in range(3, map.height - 3):
		for x in range(3, map.width - 3):
			var t := Vector2i(x, y)
			if map.is_water(t) and map.is_walkable(t + Vector2i(1, 0)) and map.is_walkable(t + Vector2i(2, 0)) \
					and map.is_walkable(t + Vector2i(2, 1)) and map.is_walkable(t + Vector2i(1, 1)):
				spot = Vector2(t) * 16.0 + Vector2(8, 8)
	b.position = spot
	b.speed = 0.0
	p.position = spot
	await _ticks(5)
	check(p.boat_hold_label() == "Ashore", "by the bank")
	for out in [false, true]:
		_button(JOY_BUTTON_X, true)
		await _ticks(3)
		_button(JOY_BUTTON_X, false)
		await _ticks(4)
		check(p.in_boat and p.rod_out() == out, "a tap %s" % ("takes it out" if out else "stows the rod"))
	_button(JOY_BUTTON_X, true)
	await _ticks(30)
	check(not p.in_boat and p.rod_stowed, "holding Square steps ashore and stows the rod")
	await _ticks(90)
	check(not p.in_boat and p.carrying == "" and p.rod_stowed, "still holding: doesn't pick up the canoe or climb back in")
	_button(JOY_BUTTON_X, false)
	await _ticks(4)
	check(not p.in_boat and p.carrying == "" and p.rod_stowed, "nor does letting go")

	# --- driving: the map and pack open in the boat and the truck, R3 is the horn there
	p._board()
	await create_timer(0.3).timeout
	for k in [[JOY_BUTTON_B, main.pack_menu, "the pack opens in the boat"], [JOY_BUTTON_LEFT_STICK, main.journal, "and the journal"], [JOY_BUTTON_Y, main.tackle, "and the tackle box"], [JOY_BUTTON_TOUCHPAD, main.camp_menu, "and camp"], [JOY_BUTTON_BACK, main.map_menu, "so does the map"]]:
		await _tap(k[0])
		check(k[1].visible and main.mode == main.Mode.MENU, k[2])
		k[1].close()
		await create_timer(0.6).timeout
	p.in_boat = false
	var story = root.get_node("Story")
	story.truck = "ready"
	story.truck_at = root.get_node("GameState").map_id
	await create_timer(0.5).timeout
	check(p.truck != null, "the truck is here")
	p.get_in()
	await create_timer(0.3).timeout
	await _tap(JOY_BUTTON_RIGHT_STICK)
	check(main.mode == main.Mode.OVERWORLD and p.driving, "R3 in the truck only sounds the horn")
	for k in [[JOY_BUTTON_B, main.pack_menu, "Circle opens the pack in the truck"], [JOY_BUTTON_LEFT_STICK, main.journal, "L3 the journal"], [JOY_BUTTON_Y, main.tackle, "Triangle the tackle box"], [JOY_BUTTON_TOUCHPAD, main.camp_menu, "the touchpad camp"], [JOY_BUTTON_BACK, main.map_menu, "the map opens in the truck"]]:
		await _tap(k[0])
		check(k[1].visible and main.mode == main.Mode.MENU, k[2])
		k[1].close()
		await create_timer(0.6).timeout
	check(p.driving and p.state == p.State.DRIVE, "and you're still at the wheel after")
	var look: int = main.look
	await _tap(JOY_BUTTON_RIGHT_STICK)
	check(main.look == look and look == 3, "R3 leaves the look alone (Hybrid)")

	main._open_menu(main.help)
	await create_timer(0.6).timeout
	main.help._turn("controls")
	await create_timer(0.6).timeout
	await _shot("r2_controls_page")
	print("%d failed" % fails)
	quit(fails)
