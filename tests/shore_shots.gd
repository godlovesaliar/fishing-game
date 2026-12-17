extends SceneTree
## Screenshots of the fishing side view's far bank from a few casts, to check it
## shows the real shoreline and woods behind the cast.
##   godot -s tests/shore_shots.gd      (saves to tests/screenshots/shore_*.png)
## SHORE_SEASON=0..3 picks the season (default summer), SHORE_TAG tags the file names.

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var clock = root.get_node("WorldClock")
	if OS.get_environment("SHORE_SEASON") != "":
		clock.season = int(OS.get_environment("SHORE_SEASON"))
		clock.season_override = clock.season   # (main.gd keeps the season to the calendar otherwise)
	var tag := OS.get_environment("SHORE_TAG")
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	clock.minutes = 10.5 * 60.0
	main.set_look(1)
	var ow = main.overworld
	var uw = main.underwater
	var sname: String = ["spring", "summer", "fall", "winter"][clock.season]
	var out: Vector2 = ow.player.position + Vector2(40, -200)
	# out in the boat, casting four ways: each looks at a different bank
	for i in 4:
		main._on_cast_landed(out, out + Vector2(130, 0).rotated(i * PI / 2.0 + 0.3), true)
		await _frames(70)
		await _shot("shore%s_%s_boat%d" % [tag, sname, i])
		uw._end({"result": "cancel"})
		await _frames(5)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
