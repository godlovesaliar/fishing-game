extends SceneTree
## Screenshots of the isometric 3D prototype at several times of day and in
## each look, next to the 2D slice, for comparing the two directions.
##   godot -s tests/iso_shots.gd      (saves to tests/screenshots/)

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
	if OS.get_environment("ISO_NOPOST") != "":
		main.post.visible = false
	var only: String = OS.get_environment("ISO_LOOK")
	for look in [1, 2, 0]:
		if only != "" and int(only) != look:
			continue
		main.set_look(look)
		for h in [5.5, 6.5, 12.0, 19.5, 23.0]:
			clock.minutes = h * 60.0
			await _frames(6)
			await _shot("iso_%s_%04.1f" % [main.LOOK_NAMES[look].to_lower().replace(" ", "_"), h])
	main.set_view_3d(false)
	clock.minutes = 12.0 * 60.0
	await _frames(6)
	await _shot("iso_compare_2d_12.0")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
