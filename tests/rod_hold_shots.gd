extends SceneTree
## Screenshots of the held rod in a fight (right stick): neutral, high, swept back,
## low to the side, pointed at the fish, and lifting a diving fish off the bottom.
##   godot -s tests/rod_hold_shots.gd      (saves to tests/screenshots/rod_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	clock.minutes = 12.0 * 60.0
	main.set_look(1)
	var ow = main.overworld
	var out: Vector2 = ow.player.position + Vector2(40, -200)
	var uw = main.underwater
	for tries in 8:
		main._on_cast_landed(out, out + Vector2(-120, -60).rotated(tries * 0.4), true)
		await _frames(10)
		if not uw.fish.is_empty():
			break
		uw._end({"result": "cancel"})
		await _frames(3)
	if uw.fish.is_empty():
		print("no fish")
		quit(1)
		return
	uw.biter = uw.fish[0]
	uw._start_fight()
	var f = uw.fight
	# stick in screen terms (x right, y up as the player pushes it)
	var holds := {"neutral": Vector2.ZERO, "up": Vector2(0, 1), "back": Vector2(-uw.dir, 0.3), "down": Vector2(0, -1), "toward": Vector2(uw.dir, 0)}
	for name in holds:
		var st: Vector2 = holds[name]
		_stick(st)
		for i in 70:
			_hold_fish(f, 1, Vector2(1, 0))
			await process_frame
		print("%s: rod %s  pressure %.2f  ease %.2f  against %.2f" % [name, f.rod, f.pressure, f.ease, f.against])
		await _shot("rod_%s" % name)
	# a diving fish, rod held high: it comes up off the bottom
	_stick(Vector2(0, 1))
	for i in 90:
		_hold_fish(f, 4, Vector2(0.35, -1).normalized())
		await process_frame
	print("dive+up: pressure %.2f  fish y %.0f" % [f.pressure, uw.hooked.position.y])
	await _shot("rod_dive_lift")
	_stick(Vector2.ZERO)
	for i in 90:
		_hold_fish(f, 4, Vector2(0.35, -1).normalized())
		await process_frame
	print("dive+neutral: fish y %.0f" % uw.hooked.position.y)
	await _shot("rod_dive_neutral")
	print("done")
	quit(0)


func _hold_fish(f, mode: int, heading: Vector2) -> void:
	f.mode = mode
	f.mode_t = 99.0
	f.heading = heading
	f._head_goal = heading
	f.stamina = 0.8
	f.distance_m = 7.0
	f.slack_t = 0.0
	f.high_t = 0.0
	f.finished = false


func _stick(v: Vector2) -> void:
	for axis in [[JOY_AXIS_RIGHT_X, v.x], [JOY_AXIS_RIGHT_Y, -v.y]]:
		var e := InputEventJoypadMotion.new()
		e.device = 0
		e.axis = axis[0]
		e.axis_value = axis[1]
		Input.parse_input_event(e)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
