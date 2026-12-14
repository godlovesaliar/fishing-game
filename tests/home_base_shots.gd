extends SceneTree
## Screenshots of the home base loop: the island's axe and fire ring, gathering, a felled
## tree, the dumpster, the culvert jam, the home at each stage, and the water before and
## after the cleanup.
##   godot -s tests/home_base_shots.gd   (saves to tests/screenshots/home_<name>.png)

var shots_dir := "res://tests/screenshots"
var main
var hb
var clock
var iso


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	clock = root.get_node("WorldClock")
	hb = root.get_node("HomeBase")
	var gs = root.get_node("GameState")
	gs.show_title = false
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	main.set_look(1)
	iso = main.iso
	var p = main.overworld.player

	# the water before
	await _at(Vector2(62, 172), 20.0, 11.0, 0.0)
	await _shot("water_before")

	# the island: the axe in its stump by the old fire ring, a fire going
	hb.fire_tile = Vector2i(28, 169)
	hb.fire_until = 1e9
	hb.changed.emit()
	await _at(hb.axe_pos + Vector2(1.2, 1.4), 4.5, 17.5, 0.3)
	await _shot("island")

	# by the start: stones, sticks, a tree felled into two logs
	hb.has_axe = true
	var tree: Vector2 = hb.tree_near.call(Vector2(57.0, 162.0), 5.0)
	hb.chop(tree + Vector2(0.6, 0.3))
	clock.minutes = 11.0 * 60.0
	var near_st := _nearest(hb.stones, tree)
	var near_sk := _nearest(hb.sticks, tree)
	print("tree ", tree, " stones ", near_st, " sticks ", near_sk)
	await _at(tree + Vector2(1.6, 1.1), 4.0, 11.0, 0.0)
	await _shot("felled")

	# the dumpster with what's been hauled so far, and the culvert jam
	for i in 5:
		hb.dumped.append("w%d" % i)
	for i in 3:
		hb.haul.append({"id": "lj%d" % i, "kind": "tire"})
	hb.world_changed.emit()
	await _at(hb.dumpster_pos + Vector2(-0.6, 1.4), 4.5, 11.0, 0.0)
	await _shot("dumpster")
	await _at(hb.culvert_pos + Vector2(-1.3, 1.2), 5.0, 11.0, 0.6)
	await _shot("culvert")

	# home at the sand pit: tent and a new ring, then platform, shack and cabin
	var site := Vector2i(78, 191)
	main.overworld.player.position = (Vector2(site) + Vector2(2.2, 2.6)) * 16.0
	root.get_node("Camp").pitch(site)
	hb.rings.append(site + Vector2i(1, 1))
	hb.make_home(site)
	hb.pile = {"logs": 30, "sticks": 20, "stones": 24}
	hb.fire_tile = site + Vector2i(1, 1)
	hb.fire_until = 1e9
	hb.changed.emit()
	for lvl in 4:
		if lvl > 0:
			hb.pile = {"logs": 30, "sticks": 20, "stones": 24}
			print("built ", hb.build(site))
			hb.pile = {"logs": 9 - lvl * 2, "sticks": 8, "stones": 10 - lvl * 3}
			hb.fire_until = 1e9
			hb.changed.emit()
		clock.minutes = 17.5 * 60.0
		await _at(Vector2(site) + Vector2(1.3, 2.0), 4.2, 17.5, 0.0)
		await _shot("home_%d_%s" % [lvl, String(hb.LEVELS[lvl].name).to_lower()])
	await _at(Vector2(site) + Vector2(1.3, 2.0), 4.2, 21.5, 0.0)
	await _shot("home_cabin_night")
	# the camp journal at home: pack, woodpile, fire, the cleanup's tally
	hb.pack = {"stones": 4, "sticks": 6, "logs": 1}
	hb.haul = [{"id": "lj5", "kind": "tire"}, {"id": "w7", "kind": "boot"}]
	hb.dumped = ["w0", "w1", "w2", "lj1", "lj2"]
	hb.pile = {"logs": 6, "sticks": 9, "stones": 3}
	hb.health = 0.18
	hb.fire_until = root.get_node("Camp").now_abs() + 200.0
	root.get_node("GameState").creel.append({"species": "yellow_perch", "weight": 0.6, "length": 8.5, "lure": "Nightcrawlers", "caught_at": 0.0})
	root.get_node("GameState").gear[&"cook_kit"] = 1
	main.overworld.player.position = (Vector2(site) + Vector2(1.5, 1.5)) * 16.0
	clock.minutes = 19.0 * 60.0
	main.camp_menu.tile = site + Vector2i(1, 1)
	main.camp_menu.in_boat = false
	main._open_menu(main.camp_menu)
	await _frames(30)
	await _shot("journal")
	main.camp_menu.close()
	await _frames(5)

	# the water after the cleanup
	clock.set_weather(&"sunny")
	hb.health = 1.0
	iso.refresh_water()
	await _at(Vector2(62, 172), 20.0, 11.0, 0.0)
	await _shot("water_after")
	hb.health = 0.5
	iso.refresh_water()
	await _frames(10)
	await _shot("water_half")
	quit(0)


func _nearest(arr: Array, to: Vector2) -> Vector2:
	var best := Vector2.INF
	for e in arr:
		if (e.pos as Vector2).distance_to(to) < best.distance_to(to):
			best = e.pos
	return best


func _at(tile: Vector2, zoom: float, hour: float, yaw: float) -> void:
	clock.minutes = hour * 60.0
	main.overworld.player.position = tile * 16.0
	iso.zoom = zoom
	iso.yaw = yaw
	await _frames(45)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join("home_" + name + ".png")))
	print("shot ", name)
