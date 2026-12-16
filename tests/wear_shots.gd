extends SceneTree
## Screenshots of the wearable gear: each piece in the pack menu's Gear view, on thin and
## heavy builds, out in the world, wading, and fishing from the shallows.
##   godot -s tests/wear_shots.gd      (saves to tests/screenshots/wear_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("wear_" + n + ".png")))


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	await _wait(0.4)
	var gs = root.get_node("GameState")
	var hb = root.get_node("HomeBase")
	for id in load("res://scripts/core/wear.gd").ITEMS:
		gs.gear[id] = 1
	gs.owned_rods.assign([&"medium_spinning", &"mh_baitcaster", &"ultralight_spinning"])
	for id in gs.owned_rods:
		gs.rod_lines[id] = &"mono_6"
	var menu = main.pack_menu
	var looks = load("res://scripts/iso/angler_look.gd")
	var sets := [["quiver", {"back": &"rod_quiver"}, 0, {}], ["big_pack", {"back": &"big_pack"}, 0, {}], ["fanny", {"waist": &"fanny_pack"}, 2, {}],
		["all", {"back": &"rod_quiver", "torso": &"rain_jacket", "waist": &"fanny_pack", "legs": &"waders"}, 1, {}],
		["heavy", {"back": &"big_pack", "waist": &"fanny_pack"}, 1, {"build": "heavy", "top": "Tee"}],
		["thin_f", {"back": &"rod_quiver", "waist": &"fanny_pack", "legs": &"waders"}, 1, {"body": "f", "build": "thin"}]]
	for s in sets:
		looks.save(s[3])
		gs.worn = s[1]
		main._dress_anglers()
		main._open_menu(menu)
		await _wait(0.4)
		menu.flip()
		menu._slot = s[2]
		menu._update()
		await _wait(1.6)
		await _shot(s[0])
		if s[0] in ["heavy", "big_pack"]:
			menu.view.turn = 2.4 if s[0] == "big_pack" else 1.3
			await _wait(0.8)
			await _shot(s[0] + "_side")
		menu.close()
		await _wait(0.3)
	looks.save({})
	gs.worn = {"back": &"big_pack"}
	hb.pack = {"stones": 18, "sticks": 18, "logs": 5}
	for i in 9:
		hb.haul.append({"id": "t%d" % i, "kind": ["tire", "boot", "bucket", "bottle", "board", "cart"][i % 6]})
	main._open_menu(menu)
	await _wait(2.2)
	await _shot("big_load")
	menu.close()
	# out in the world, then in the water
	gs.worn = {"back": &"rod_quiver", "waist": &"fanny_pack", "legs": &"waders"}
	main._dress_anglers()
	main.iso.zoom = 6.0
	await _wait(1.0)
	await _shot("world")
	var p = main.overworld.player
	var best := Vector2.INF
	var lm = load("res://scripts/overworld/lake_map.gd")
	for y in main.overworld.map.height:
		for x in main.overworld.map.width:
			var c = lm.tile_center(Vector2i(x, y))
			if main.overworld.map.char_at(Vector2i(x, y)) == "1" and p._feet_ok(c) and main.overworld.map.is_water(Vector2i(x - 5, y)) and c.distance_to(p.position) < best.distance_to(p.position):
				best = c
	p.position = best
	p.facing = Vector2.LEFT
	root.get_node("WorldClock").minutes = 660.0
	await _wait(1.5)
	print("wading ", p.wading())
	await _shot("wading")
	p.cast_landed.emit(p.position, p.position + Vector2(-46, 0), false)
	await _wait(2.0)
	await _shot("wading_fish")
	main.underwater.finished.emit({"result": "none"})
	main.underwater.visible = false
	await _wait(0.6)
	gs.cash = 500
	for id in load("res://scripts/core/wear.gd").ITEMS:
		gs.gear.erase(id)
	main._open_menu(main.shop)
	await _wait(2.0)
	for k in 8:
		if main.shop.bays[main.shop._bay] == "Clothing":
			break
		var e := InputEventAction.new()
		e.action = "drag_up"
		e.pressed = true
		main.shop._unhandled_input(e)
		await _wait(0.2)
	await _wait(1.5)
	await _shot("shop")
	quit()
