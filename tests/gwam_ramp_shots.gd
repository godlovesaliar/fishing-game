extends SceneTree
## The 'Gwam's ramp corner (lot, concrete ramp, boatyard, bus stop), laid out from Booker's
## zoomed shot. Saves tests/screenshots/gwam_ramp_*.png
##   godot -s tests/gwam_ramp_shots.gd

func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/gwam_ramp_" + n + ".png"))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	gs.map_id = &"agawam_mill_pond"
	gs.arrive_at = "bus"
	clock.minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.5)
	if main.help.visible:
		main.help.close()
	gs.cash = 50
	main.rent_boat(&"jon", 18)
	var p = main.overworld.player
	for v in [[Vector2(19, 229), 9.0, "lot"], [Vector2(23, 225.5), 7.0, "ramp"], [Vector2(15, 224), 16.0, "corner"], [Vector2(8, 220), 10.0, "boatyard"]]:
		p.position = v[0] * 16.0
		main.iso.zoom = v[1]
		await _wait(1.5)
		await _shot(v[2])
	print("ramp shots: %s at the stop, boat at %s" % [main._bus_stop_at(), main.overworld.boat.position / 16.0])
	quit()
