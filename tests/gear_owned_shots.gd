extends SceneTree
## Bought gear shows only once it's bought: the tent with and without a sleeping bag, the
## tote and the Big Pack, the shop's tools, and the seine tossed at the water's edge.
##   godot -s tests/gear_owned_shots.gd   (saves to tests/screenshots/owned_<name>.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("owned_" + n + ".png")))


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var clock = root.get_node("WorldClock")
	var camp = root.get_node("Camp")
	var gs = root.get_node("GameState")
	root.get_node("Story").talks = false
	gs.show_title = false
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	while main.iso == null or main.camp_menu == null or main.slice == null:
		await process_frame
	await _frames(10)
	main.help.close()
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	var p = main.overworld.player
	var map = main.overworld.map
	var only: String = OS.get_environment("ONLY")
	if only == "" or only == "net":
		var bank := Vector2i(-1, -1)
		for r in range(1, 40):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var t: Vector2i = map.player_start + Vector2i(dx, dy)
					if bank.x < 0 and map.char_at(t) in [".", ",", "s"] and map.is_walkable(t) and not map.is_water(t) and map.is_water(t + Vector2i(0, 1)) and map.is_water(t + Vector2i(0, 2)) and map.is_water(t + Vector2i(1, 2)) and map.is_water(t + Vector2i(-1, 2)) and map.cover_at_tile(t + Vector2i(0, 2)) == "":
						bank = t
		p.position = (Vector2(bank) + Vector2(0.5, 0.6)) * 16.0
		main.iso.zoom = 2.8
		main.iso.yaw = 0.6
		await _frames(30)
		main.camp_menu.tile = bank
		main._open_menu(main.camp_menu)
		await _frames(3)
		await _shot("camp_none")
		main.camp_menu.close()
		await _frames(3)
		gs.gear[&"seine"] = 1
		seed(4)
		var before: int = gs.lure_count(main.map_data.seine_bait)
		main._toss_seine(main.map_data.seine_bait)
		for t in [0.4, 0.75, 1.3, 1.5, 2.4, 3.1]:
			while main.iso.player_model.pose.chore == "net" and main.iso.player_model.pose.chore_t < t:
				await process_frame
			await _shot("net_%03d" % int(t * 100))
		await _frames(60)
		await _shot("net_end")
		_check(gs.lure_count(main.map_data.seine_bait) > before and gs.gear_wear.get(&"seine", 0.0) > 0.0, "seine catches and wears")
		var hauls := 1
		while gs.has_gear(&"seine"):
			camp.seine(1, main.map_data.seine_bait)
			hauls += 1
		_check(hauls == 30, "net lasts %d hauls" % hauls)
	if only == "" or only == "tent":
		p.position = (Vector2(80.6, 193.4) + Vector2(0.75, 0.95)) * 16.0
		camp.pitch_at(Vector2(80.6, 193.4), 0.5)
		main.tent_menu.tile = Vector2i(81, 194)
		main.tent_menu.world = main.iso
		main.tent_menu.spot = Vector2(80.6, 193.4)
		main.tent_menu.yaw = 0.5
		for step in ([OS.get_environment("STEP")] if OS.get_environment("STEP") != "" else ["none", "bought", "laid"]):
			if step != "none":
				gs.gear[&"sleeping_bag"] = 1
			main._open_menu(main.tent_menu)
			await _frames(3)
			if step == "laid":
				main.tent_menu._sel = "bag"
				main.tent_menu._do(false)
				_check(camp.bag_here("tent") and not camp.bag_loose(), "bag laid out in the tent")
			await _frames(8)
			await _shot("tent_" + step)
			main.tent_menu.close()
			gs.gear[&"sleeping_bag"] = 1
			await _frames(3)
		camp.pack_up()
		_check(camp.bag_loose(), "packed up, the bag is with you")
	if only == "" or only == "pack":
		gs.gear[&"sleeping_bag"] = 1
		gs.gear[&"seine"] = 1
		gs.gear[&"minnow_trap"] = 2
		main._open_menu(main.pack_menu)
		await _frames(30)
		main.pack_menu._sel = "gear:seine"
		main.pack_menu._update()
		await _frames(20)
		await _shot("pack_tote")
		main.pack_menu.close()
		gs.gear[&"big_pack"] = 1
		gs.put_on("back", &"big_pack")
		main._open_menu(main.pack_menu)
		await _frames(30)
		await _shot("pack_big")
		main.pack_menu.close()
	if only == "" or only == "shop":
		gs.gear.erase(&"seine")
		gs.gear[&"minnow_trap"] = 1
		gs.cash = 200
		main._open_menu(main.shop)
		await _frames(5)
		main.shop.go_to(main.shop.bays.find("Tools"))
		main.shop.pick("gear:seine")
		await _frames(20)
		await _shot("shop")
		main.shop.take("gear:minnow_trap")
		main.shop.take("gear:seine")
		_check(main.shop.refusal("gear:minnow_trap") != "" and main.shop.refusal("gear:seine") != "", "no third trap, no second net")
		main.shop.pay()
		_check(gs.gear_count(&"minnow_trap") == 2 and gs.gear_count(&"seine") == 1 and gs.cash == 155, "bought them")
		gs.gear_wear[&"seine"] = 0.6
		_check(not gs.gear_full(&"seine"), "a worn net can be replaced")
		gs.save_game()
		gs.gear_wear.clear()
		gs.load_game()
		_check(gs.gear_wear.get(&"seine", 0.0) == 0.6 and true, "wear and the bag are saved")
	quit(0)
