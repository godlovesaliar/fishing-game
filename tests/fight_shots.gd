extends SceneTree
## Screenshots of a hooked fish in each fight mode in the 3D side view.
##   godot -s tests/fight_shots.gd      (saves to tests/screenshots/)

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
	f.distance_m = 6.0
	var modes := {"pull": 0, "run": 1, "shake": 2, "jump": 3, "dive": 4}
	for name in modes:
		f.mode = modes[name]
		f.mode_t = 99.0
		f.stamina = 1.0
		f.finished = false
		if name == "jump":
			f.mode_t = 0.9
			f.jump_window = 0.0
		for i in (20 if name == "jump" else 40):
			f.mode = modes[name]
			if name != "jump":
				f.mode_t = 99.0
			f.distance_m = 6.0
			f.stamina = 1.0
			f.slack_t = 0.0
			f.high_t = 0.0
			f.jump_window = 0.0
			await process_frame
		await _shot("fight_%s" % name)
	# a spent fish near the boat
	f.mode = 0
	for i in 90:
		f.mode = 0
		f.mode_t = 99.0
		f.stamina = 0.1
		f.distance_m = 1.5
		f.slack_t = 0.0
		f.high_t = 0.0
		await process_frame
	await _shot("fight_tired")
	print("done")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
