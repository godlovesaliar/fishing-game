extends SceneTree
## Loading puts you back where you saved: on foot (the canoe left where it was) or out
## in the canoe. Also: the paper map knows the boat, coffee at the shop, the well-rested
## buff, no Stow rod prompt.
##   godot -s tests/save_spot_test.gd

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _next_main(old) -> Node:
	for i in 300:
		await process_frame
		if current_scene != null and current_scene != old and is_instance_valid(current_scene) and current_scene.is_node_ready():
			break
	await _wait(1.0)
	return current_scene


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	var camp = root.get_node("Camp")
	var db = root.get_node("DB")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 9.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.met_keeper = true
	story._found_canoe()
	var p = main.overworld.player
	var b = main.overworld.boat
	var map = main.overworld.map

	# out on the water, some way from the dock
	var bs: Vector2i = map.boat_start
	var spot := Vector2i(-1, -1)
	for r in range(10, 2, -1):
		for d in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r), Vector2i(r, r), Vector2i(-r, -r)]:
			var t: Vector2i = bs + d
			if map.in_bounds(t) and map.is_water(t) and map.depth_at_tile(t) >= b.draft_m:
				spot = t
				break
		if spot.x >= 0:
			break
	check(spot.x >= 0, "found open water away from the dock")
	b.position = LakeMap.tile_center(spot)
	b.ashore = false
	p.position = b.position
	p._board()
	gs.save_game()
	main.get_tree().reload_current_scene()
	main = await _next_main(main)
	p = main.overworld.player
	b = main.overworld.boat
	check(p.in_boat, "loaded still in the canoe")
	check(b.position.distance_to(LakeMap.tile_center(spot)) < 2.0, "the canoe is where it was saved")
	check(p.position.distance_to(b.position) < 2.0, "and you're in it")

	# on foot by the bait shop, the canoe left out on the water
	p.in_boat = false
	p.state = 0
	var shop: Vector2 = LakeMap.tile_center(map.shop_door) + Vector2(0, 12)
	p.position = shop
	gs.save_game()
	main.get_tree().reload_current_scene()
	main = await _next_main(main)
	p = main.overworld.player
	b = main.overworld.boat
	check(not p.in_boat, "loaded on foot")
	check(p.position.distance_to(shop) < 2.0, "by the bait shop, where you were")
	check(b.position.distance_to(LakeMap.tile_center(spot)) < 2.0 or b.position.distance_to(LakeMap.tile_center(map.boat_start)) < 2.0,
			"the canoe stayed out (or came back to the dock if you can't reach it)")
	check(main.map_menu.boat == b, "the paper map knows where the boat is")

	# no Stow rod prompt on its own
	var labels := []
	for pr in main.overworld.prompts():
		labels.append(pr[1])
	check(not labels.has("Stow rod") and not labels.has("Rod out"), "no Stow rod / Rod out prompt")

	# coffee
	check(db.food.has(&"coffee"), "coffee is on sale")
	camp.energy = 40.0
	camp.fullness = 60.0
	camp.add_food(&"coffee")
	var said: String = camp.eat(&"coffee")
	check(is_equal_approx(camp.energy, 70.0) and is_equal_approx(camp.fullness, 48.0), "coffee: energy +30, hunger +12 (%s)" % said)

	# well rested: a night's sleep, not a nap
	camp.well_rested_day = -1
	clock.minutes = 12.0 * 60.0
	camp.sleep_until("dusk")
	check(not camp.is_well_rested(), "a nap doesn't count")
	clock.minutes = 22.0 * 60.0
	camp.sleep_until("dawn")
	check(camp.is_well_rested(), "a night's sleep: well rested")
	camp.energy = 50.0
	camp.drain(10.0)
	check(is_equal_approx(camp.energy, 50.0 - 10.0 * camp.WELL_RESTED_DRAIN), "well rested: energy costs cut")
	var saved: Dictionary = camp.to_dict()
	check(int(saved.get("well_rested_day", -1)) == clock.day, "saved with the game")

	print("save spot: %d failed" % fails)
	quit(1 if fails > 0 else 0)
