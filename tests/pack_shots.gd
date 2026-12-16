extends SceneTree
## Screenshots of the pack menu: a light pack, a full one, coming out of the bag, and
## the angler on the Gear side.
##   godot -s tests/pack_shots.gd      (saves to tests/screenshots/pack_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("pack_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	await _wait(0.5)
	var menu = main.pack_menu
	main._open_menu(menu)
	await _wait(2.0)
	await _shot("start")
	menu.close()
	await _wait(0.3)
	var hb = root.get_node("HomeBase")
	var gs = root.get_node("GameState")
	hb.pack = {"stones": 12, "sticks": 12, "logs": 3}
	hb.has_axe = true
	hb.haul = []
	for k in ["tire", "boot", "bucket", "bottle", "board", "cart"]:
		hb.haul.append({"id": "t_" + k, "kind": k})
	for g in ["sleeping_bag", "cook_kit", "headlamp", "cooler", "depth_finder"]:
		gs.gear[StringName(g)] = 1
	gs.gear[&"wire_leader"] = 5
	gs.finds = ["antler"]
	root.get_node("Camp").food = {&"sandwich": 2, &"trail_mix": 2, &"canned_stew": 1}
	gs.creel = [{"species": "largemouth", "weight": 3.0, "length": 17.0}, {"species": "yellow_perch", "weight": 0.4, "length": 9.0}, {"species": "black_crappie", "weight": 0.8, "length": 11.0}]
	main._open_menu(menu)
	await _wait(0.55)
	await _shot("opening")
	await _wait(2.0)
	await _shot("full")
	menu._sel = "junk"
	menu._update()
	await _wait(0.8)
	await _shot("junk")
	menu.flip()
	await _wait(0.35)
	await _shot("rising")
	await _wait(2.0)
	await _shot("gear_torso")
	for s in [[0, "back"], [2, "waist"], [3, "legs"]]:
		menu._slot = s[0]
		menu._update()
		await _wait(1.4)
		await _shot("gear_" + s[1])
	quit()
