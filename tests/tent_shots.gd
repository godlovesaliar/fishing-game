extends SceneTree
## Close-ups of the tent (tools/blender/build_tent.py) at camp and on the home platform.
##   godot -s tests/tent_shots.gd   (saves to tests/screenshots/tent_<name>.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var clock = root.get_node("WorldClock")
	var camp = root.get_node("Camp")
	var hb = root.get_node("HomeBase")
	root.get_node("GameState").show_title = false
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	main.set_look(1)
	var iso = main.iso
	var p = main.overworld.player
	var spot := Vector2(80.6, 193.4)
	camp.pitch_at(spot, 0.5)
	hb.rings.append(Vector2i(81, 195))
	hb.ring_spots["81,195"] = [81.9, 195.3, 0.3]
	hb.fire_tile = Vector2i(81, 195)
	hb.fire_until = 1e9
	hb.changed.emit()
	p.position = (spot + Vector2(0.75, 0.95)) * 16.0
	for spec in [["front", 2.6, 0.0, 11.0], ["side", 2.6, -1.4, 11.0], ["back", 3.2, 2.4, 11.0], ["dusk", 3.2, 0.3, 19.6]]:
		clock.minutes = float(spec[3]) * 60.0
		iso.zoom = spec[1]
		iso.yaw = spec[2]
		await _frames(40)
		await _shot("tent_" + spec[0])
	# on the home platform
	hb.make_home(Vector2i(floori(spot.x), floori(spot.y)))
	hb.pile = {"logs": 20, "sticks": 20, "stones": 20}
	hb.build(Vector2i(floori(spot.x), floori(spot.y)))
	clock.minutes = 11.0 * 60.0
	iso.zoom = 3.2
	iso.yaw = 0.0
	await _frames(40)
	await _shot("tent_platform")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var w := img.get_width()
	var h := img.get_height()
	img = img.get_region(Rect2i(w / 6, h / 10, w * 2 / 3, h * 4 / 5))
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
	print("shot ", name)
