extends SceneTree
## The town kit in place: the 'Gwam boatyard, houses facing their streets, bridge traffic,
## and Turner's hilltop houses. Saves tests/screenshots/town_*.png
##   godot -s tests/town_shots.gd

func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/town_" + n + ".png"))


func _load(map_id: StringName, arrive: String) -> Node:
	var gs = root.get_node("GameState")
	gs.new_game()
	gs.reset_progress()
	gs.map_id = map_id
	gs.arrive_at = arrive
	root.get_node("WorldClock").minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.5)
	if main.help.visible:
		main.help.close()
	return main


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var t0 := Time.get_ticks_msec()
	var turner := OS.get_environment("MAP") == "turner"
	var main = await _load(&"turner_pond" if turner else &"agawam_mill_pond", "" if turner else "bus")
	print("gwam loaded in ", Time.get_ticks_msec() - t0)
	var p = main.overworld.player
	var which := OS.get_environment("SHOTS")
	var views := [[Vector2(8, 222), 12.0, "yard"], [Vector2(10, 216), 6.0, "yard_close"], [Vector2(20, 212), 8.0, "yard2"], [Vector2(80, 200), 12.0, "street"], [Vector2(84, 190), 6.0, "house_close"], [Vector2(120, 107), 12.0, "street2"]]
	if turner:
		views = [[Vector2(99, 196), 10.0, "turner"], [Vector2(80, 210), 7.0, "turner2"]]
	elif which == "":
		views.append([Vector2(60, 186), 9.0, "bridge"])
	for v in views:
		if which != "" and not (v[2] in which.split(",")):
			continue
		p.position = v[0] * 16.0
		main.iso.zoom = v[1]
		await _wait(1.2)
		await _shot(v[2])
	quit()
