extends SceneTree
## Close-ups of the angler's chores worked out in AnglerPose: chopping (wind-up, the
## strike) and picking up.
##   godot -s tests/chore_shots.gd   (saves to tests/screenshots/chore_<name>.png)
## CHORE_YAW turns the camera (radians).

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var clock = root.get_node("WorldClock")
	root.get_node("GameState").show_title = false
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	main.set_look(1)
	var iso = main.iso
	var p = main.overworld.player
	# an open spot on the sand pit, facing along +x
	p.position = Vector2(80.5, 193.5) * 16.0
	p.facing = Vector2(1, 0)
	iso.zoom = 2.6
	iso.yaw = float(OS.get_environment("CHORE_YAW")) if OS.get_environment("CHORE_YAW") != "" else 0.5
	await _frames(40)
	var am = iso.player_model
	for spec in [["chop", [0.2, 0.5, 0.62, 0.69, 0.8, 1.6]], ["pickup", [0.15, 0.3, 0.42, 0.55, 0.7]]]:
		am.act(spec[0])
		for t in spec[1]:
			while am.pose.chore_t < t and am.pose.chore != "":
				await process_frame
			await _shot("chore_%s_%02d" % [spec[0], int(t * 100)])
		while am.busy():
			await process_frame
		await _frames(20)
	# the placement ghost: a tent where it fits, then a fire ring too close to it
	var gs = root.get_node("GameState")
	root.get_node("HomeBase").pack.stones = 8
	iso.zoom = 4.0
	main._start_placing("tent")
	main._place_yaw = 1.0
	await _frames(20)
	await _shot("chore_ghost_tent")
	main.place_here(main.place_spot())
	p.position += Vector2(-6, 10)
	main._start_placing("ring")
	await _frames(20)
	await _shot("chore_ghost_ring_bad")
	p.position += Vector2(-12, 22)
	await _frames(20)
	await _shot("chore_ghost_ring_ok")
	main.place_here(main.place_spot())
	await _frames(20)
	await _shot("chore_placed")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var w := img.get_width()
	var h := img.get_height()
	img = img.get_region(Rect2i(w / 4, h / 8, w / 2, h * 3 / 4))
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
	print("shot ", name)
