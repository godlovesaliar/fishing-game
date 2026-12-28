extends SceneTree
## Screenshots of the kept fish beside the same fish cooked, in the pack, and the cooking scene.
##   godot -s tests/cooked_fish_shots.gd      --fixed-fps 60      (add `-- scene` for the cooking scene; saves to tests/screenshots/cooked_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	# (nothing drawn while waiting: run with --fixed-fps 60. Remove if a shot ever needs GPU particles)
	RenderingServer.render_loop_enabled = false
	await create_timer(secs).timeout
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await process_frame


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("cooked_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var gs = root.get_node("GameState")
	var camp = root.get_node("Camp")
	var hb = root.get_node("HomeBase")
	var fish := [{"species": "largemouth", "weight": 3.0, "length": 17.0}, {"species": "yellow_perch", "weight": 0.6, "length": 11.0},
		{"species": "black_crappie", "weight": 0.9, "length": 12.0}, {"species": "bluegill", "weight": 0.5, "length": 8.5}]
	gs.creel = fish.duplicate(true)
	camp.cooked = fish.duplicate(true)
	gs.gear[&"cook_kit"] = 1
	camp.food = {&"cooked_fish": 4, &"fish_sandwich": 2, &"trail_mix": 1}
	hb.pack = {"stones": 0, "sticks": 0, "logs": 0}
	hb.has_axe = false
	if "scene" in OS.get_cmdline_user_args():
		await _scene(main, gs, camp, hb)
		quit()
		return
	var menu = main.pack_menu
	main._open_menu(menu)
	menu._sel = "food:cooked_fish"
	menu._update()
	await _wait(2.5)
	await _shot("pack")
	menu.close()
	hb.pack = {"stones": 12, "sticks": 12, "logs": 3}
	hb.has_axe = true
	hb.haul = []
	for k in ["tire", "boot", "bucket", "bottle", "board", "cart"]:
		hb.haul.append({"id": "t_" + k, "kind": k})
	gs.gear[&"sleeping_bag"] = 1
	main._open_menu(menu)
	await _wait(2.5)
	await _shot("pack_full")
	menu.close()
	quit()


func _scene(main, gs, camp, hb) -> void:
	gs.tackle[&"bread"] = 12
	root.get_node("WorldClock").minutes = 13.0 * 60.0
	hb.fire_tile = load("res://scripts/overworld/lake_map.gd").to_tile(main.overworld.player.position)
	hb.fire_until = camp.now_abs() + 600.0
	var cook = main.cook_menu
	cook.tile = hb.fire_tile
	cook.world = main.iso
	main._open_menu(cook)
	await _wait(1.5)
	await _shot("scene")
	cook._sel = "fish:0"
	cook._do(false)
	await _wait(1.0)
	await _shot("on_grate")
	await _wait(3.0)
	cook._sel = "cooked:0"
	cook._do(true)
	await _wait(0.6)
	await _shot("sandwich")
