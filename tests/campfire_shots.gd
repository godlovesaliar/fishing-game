extends SceneTree
## The campfire by day and by night, in the world and in the cooking scene.
##   godot -s tests/campfire_shots.gd   (saves to tests/screenshots/campfire_<name>.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var clock = root.get_node("WorldClock")
	var hb = root.get_node("HomeBase")
	root.get_node("GameState").show_title = false
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	while main.iso == null or main.iso.home == null or main.iso.player_model == null:
		await process_frame
	await _frames(5)
	main.help.close()
	clock.paused = true
	var at := Vector2(81.9, 195.3)
	hb.rings.append(Vector2i(81, 195))
	hb.ring_spots["81,195"] = [at.x, at.y, 0.3]
	main.overworld.player.position = (at + Vector2(-0.6, 0.35)) * 16.0
	for look in [0, 3]:
		main.set_look(look)
		if look == 3:   # (with the grate)
			root.get_node("GameState").gear[&"cook_kit"] = 1
		for spec in [["day", 12.0], ["night", 22.0]]:
			clock.minutes = float(spec[1]) * 60.0
			hb.fire_tile = Vector2i(81, 195)
			hb.fire_until = root.get_node("Camp").now_abs() + 300.0
			hb.changed.emit()
			main.iso.zoom = 3.0
			main.iso.yaw = 2.4
			await _frames(12)
			await _shot("campfire_%s_%d" % [spec[0], look])
			var cook = main.cook_menu
			cook.tile = Vector2i(81, 195)
			cook.world = main.iso
			cook.spot = at
			cook.from = at + Vector2(0, 1)
			main._open_menu(cook)
			await _frames(12)
			await _shot("campfire_cook_%s_%d" % [spec[0], look])
			cook.close()
			await _frames(3)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
	print("shot ", name)
