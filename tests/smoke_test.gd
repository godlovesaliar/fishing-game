extends SceneTree
## Plays through the slice with scripted input: menus, walking to the dock,
## casting, a bite, a full fight, keeping the fish, the shop and the boat.
## Saves screenshots to tests/screenshots/ when run with a display:
##   godot -s tests/smoke_test.gd            (screenshots)
##   godot --headless -s tests/smoke_test.gd (logic only)

var main
var shots_dir := "res://tests/screenshots"
var headless := false
var errors: Array[String] = []


func _initialize() -> void:
	headless = DisplayServer.get_name() == "headless"
	Engine.max_fps = 60   # keep physics and idle frames in step
	_run.call_deferred()


func _run() -> void:
	var save := ProjectSettings.globalize_path("user://test_save.json")
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(save)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	main.set_view_3d(false)   # the scripted walk below is laid out for the 2D map
	var clock = root.get_node("WorldClock")
	var gs = root.get_node("GameState")
	clock.minutes = 6.5 * 60.0
	clock.set_weather(&"overcast")
	await _frames(10)
	_expect(main.help.visible, "help opens on a new game")
	var cross := InputEventJoypadButton.new()
	cross.button_index = JOY_BUTTON_A
	var circle := InputEventJoypadButton.new()
	circle.button_index = JOY_BUTTON_B
	_expect(InputMap.action_has_event("ui_accept", cross) and InputMap.action_has_event("ui_cancel", circle), "Cross and Circle drive menus")
	await _shot("01_help")
	main.help.close()
	await _frames(15)
	await _shot("02_overworld_start")

	var ow = main.overworld
	var p = ow.player
	var map = ow.map
	# walk a few frames to prove movement works
	var start: Vector2 = p.position
	await _hold("move_left", 20)
	_expect(p.position.x < start.x, "player walks left")

	# find the end of the dock
	var dock_end: Vector2i = map.player_start   # the shore start, next to open water
	var water_dir := _water_dir(map, dock_end)
	p.position = LakeMap.tile_center(dock_end)
	await _frames(20)
	await _shot("03_dock")

	var caught := false
	for attempt in 8:
		var dirs := [water_dir, water_dir.rotated(0.4), water_dir.rotated(-0.4), water_dir.rotated(0.8), water_dir.rotated(-0.8)]
		p._start_aim()
		p.aim_dir = dirs[attempt % dirs.size()]
		p.power = 0.75
		p._power_dir = 0.0
		await _frames(3)
		if attempt == 0:
			await _shot("04_aim")
		p.aim_dir = dirs[attempt % dirs.size()]
		p.power = 0.75
		p._release_cast()
		await _frames(45)
		var uw = main.underwater
		if not uw.visible:
			print("  cast %d did not reach water, retrying" % attempt)
			continue
		await _frames(30)
		if attempt == 0:
			await _shot("05_underwater_bobber")
		if uw.fish.is_empty():
			print("  cast %d: no fish here, reeling in" % attempt)
			await _tap_action("cancel")
			await _frames(10)
			continue
		var f = uw.fish[0]
		print("  cast %d: %d fish (%s)" % [attempt, uw.fish.size(), ", ".join(uw.fish.map(func(x): return x.species.display_name))])
		if uw.phase == uw.Phase.DONE:   # a fish already hit and the cast ended while we waited
			print("  cast %d ended on its own, casting again" % attempt)
			await _frames(30)
			continue
		if uw.phase == uw.Phase.RETRIEVE:
			uw.on_bite(f)
		await _frames(5)
		_expect(uw.phase == uw.Phase.BITE, "bite phase starts")
		# circle hook: start reeling to set it
		Input.action_press("reel", 0.6)
		await _frames(3)
		_expect(uw.phase == uw.Phase.FIGHT, "reeling sets a circle hook")
		var shot_taken := false
		var frames := 0
		while uw.phase == uw.Phase.FIGHT and frames < 60 * 120:
			var fl = uw.fight
			var tf: float = fl.tension_frac()
			var reel := 0.8 if tf < 0.5 else (0.3 if tf < 0.7 else 0.0)
			Input.action_press("reel", reel) if reel > 0.0 else Input.action_release("reel")
			if fl.is_jumping() and fl.jump_window > 0.0 and fl.jump_window < 0.45 and not fl.jump_saved:
				Input.action_press("rod")
				await _frames(1)
				Input.action_release("rod")
			await _frames(1)
			frames += 1
			if not shot_taken and frames > 90:
				shot_taken = true
				await _shot("06_fight")
		Input.action_release("reel")
		await _frames(5)
		if main.catch_popup.visible:
			caught = true
			await _shot("07_catch")
			# press Cross on the focused Keep button, like a controller would
			var down := InputEventJoypadButton.new()
			down.button_index = JOY_BUTTON_A
			down.pressed = true
			Input.parse_input_event(down)
			await _frames(2)
			var up := InputEventJoypadButton.new()
			up.button_index = JOY_BUTTON_A
			up.pressed = false
			Input.parse_input_event(up)
			await _frames(5)
			_expect(not main.catch_popup.visible, "Cross selects Keep on the catch popup")
			break
		else:
			print("  fight ended without a catch, cash $%d" % gs.cash)
	_expect(caught, "landed a fish")
	_expect(gs.creel.size() == (1 if caught else 0), "kept fish is in the creel")

	# lure retrieve with a crankbait from the dock
	gs.add_tackle(&"squarebill_crank", 1)
	gs.equip_lure(&"squarebill_crank")
	p._start_aim()
	p.aim_dir = Vector2.UP
	p.power = 0.8
	p._release_cast()
	await _frames(45)
	if main.underwater.visible:
		Input.action_press("reel", 0.7)
		await _frames(90)
		await _shot("08_crankbait")
		Input.action_release("reel")
		await _tap_action("cancel")
		await _frames(10)
		_expect(not main.underwater.visible, "cancel reels in and returns to the overworld")

	main._open_menu(main.shop)
	await _frames(10)
	await _shot("09_shop")
	main.shop.close()
	await _frames(5)
	main._open_menu(main.tackle)
	await _frames(10)
	await _shot("10_tackle")
	main.tackle.close()
	await _frames(5)
	main._open_menu(main.fish_log)
	await _frames(10)
	await _shot("11_fish_log")
	main.fish_log.close()
	await _frames(15)

	# board the boat and drive
	p.position = ow.boat.position + Vector2(0, 18)
	if not map.is_walkable(LakeMap.to_tile(p.position)):
		p.position = ow.boat.position + Vector2(18, 0)
	p._interact()
	_expect(p.in_boat, "boarded the boat")
	Input.action_press("move_up")
	await _frames(70)
	Input.action_release("move_up")
	Input.action_press("move_left")
	await _frames(40)
	var boat = ow.boat
	var before_speed: float = boat.speed
	var before_pos: Vector2 = boat.position
	Input.action_release("move_left")
	await _frames(1)
	_expect(boat.speed <= before_speed and boat.position.distance_to(before_pos) <= before_speed / 60.0 * 1.5 + 0.5, "no boost when letting go of the stick")
	await _frames(10)
	await _shot("12_boat")
	clock.minutes = 20.0 * 60.0
	await _frames(5)
	await _shot("13_dusk")
	await _iso_checks(clock)

	print("\nsmoke test: %s" % ("PASS" if errors.is_empty() else "FAIL: " + ", ".join(errors)))
	quit(0 if errors.is_empty() else 1)


## The isometric 3D view: screen-relative movement, looks
## and lighting through the day.
func _iso_checks(clock) -> void:
	main.set_view_3d(true)   # back to the real game view after the scripted 2D walk
	await _frames(5)
	_expect(main.view_3d and main.iso.visible and not main.overworld.visible, "3D view is showing")
	var p = main.overworld.player
	if p.in_boat:
		await _tap_action("interact")
		await _frames(5)
	var before: Vector2 = p.position
	await _hold("move_up", 20)
	var moved: Vector2 = p.position - before
	_expect(moved.length() > 4.0 and moved.normalized().dot(Vector2(-1, -1).normalized()) > 0.7, "stick up walks up the screen in 3D (%s)" % moved)
	# cast in 3D: the fishing view becomes a slice of the 3D lake
	main._on_cast_landed(p.position, p.position + Vector2(0, -120), p.in_boat)
	await _frames(30)
	var uw = main.underwater
	if uw.visible:
		_expect(main.slice.active and not main.iso.camera.current and uw.render_3d, "3D cast opens the lake slice")
		_expect(main.slice.fish_models.size() == uw.fish.size(), "every fish has a 3D model (%d)" % uw.fish.size())
		await _shot("iso_fishing")
		await _tap_action("cancel")
		await _frames(10)
		_expect(not uw.visible and main.iso.camera.current and not main.slice.active, "reeling in returns to the 3D lake")
	for look in [1, 0]:
		main.set_look(look)
		for h in [6.0, 12.0, 19.5, 23.0]:
			clock.minutes = h * 60.0
			await _frames(4)
			await _shot("iso_%s_%02d" % [main.LOOK_NAMES[look].to_lower().replace(" ", "_"), int(h)])
	main.set_look(1)


## Holds an action for n frames. Re-pressed every frame because a windowed run
## that loses focus releases held actions.
func _hold(action: String, n: int) -> void:
	for i in n:
		Input.action_press(action)
		await process_frame
	Input.action_release(action)


func _tap_action(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _frames(2)
	var r := InputEventAction.new()
	r.action = action
	r.pressed = false
	Input.parse_input_event(r)
	await _frames(1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if headless:
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		errors.append(what)


## The open water direction from a shore tile: toward the deepest water within reach.
func _water_dir(map, from_tile: Vector2i) -> Vector2:
	var best := Vector2.UP
	var best_d := -1.0
	for dy in range(-9, 10):
		for dx in range(-9, 10):
			var t := from_tile + Vector2i(dx, dy)
			var r := Vector2(dx, dy).length()
			if r < 4.0 or r > 9.0 or not map.is_water(t):
				continue
			var d: float = map.depth_at_tile(t) - r * 0.05
			if d > best_d:
				best_d = d
				best = Vector2(dx, dy).normalized()
	return best
