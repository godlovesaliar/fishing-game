extends SceneTree
## Story mode, part 2: the canoe in the woods and carrying it, the dam jam, the
## SynergyCo barrel to the hazmat pickup, the water's stages and the bait shop fixing up.
##   godot -s tests/story_world_shots.gd      (saves to tests/screenshots/story2_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0
var cards: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("story2_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var hb = root.get_node("HomeBase")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var p = main.overworld.player
	var boat = main.overworld.boat
	story.on_rod_gift()
	story.met_keeper = true
	hb.water_changed.connect(func(): pass)
	hb.stage_card.connect(func(k): cards.append(k))
	# the run-down shop
	p.position = Vector2(72.0, 150.5) * 16.0
	await _wait(1.5)
	check(story.shop_level() == 0, "the bait shop starts run down")
	await _shot("1_shop_rundown")
	main.iso.zoom = 6.0
	# the canoe: hidden in the woods until found
	check(boat.ashore and boat.position.distance_to(story.CANOE_AT * 16.0) < 2.0, "the canoe starts ashore in the woods")
	check(not p.near_boat(), "and you can't board it there")
	story.on_asked_boat()
	check(story.rumors.has("canoe") and story.goal_open("canoe"), "asking about a boat: rumor + goal")
	check(main.explore.pins.any(func(pn): return pn.note == "Canoe?"), "and a pencil mark on the map")
	p.position = (story.CANOE_AT + Vector2(1.5, 0.5)) * 16.0
	await _wait(1.5)
	check(story.flag("canoe_found") and story.goal_done("canoe"), "walking up to it finds it")
	check(p.near_beached(), "it can be picked up")
	await _shot("2_canoe_found")
	p._lift_canoe()
	await _wait(0.2)
	check(p.carrying == "canoe" and boat.carried, "lifted onto your shoulders")
	p.position += Vector2(16.0, 8.0)
	await _wait(1.0)
	await _shot("3_canoe_carry")
	check(boat.position.distance_to(p.position) < 4.0, "it goes where you go")
	p._put_down_canoe()
	await _wait(0.3)
	check(p.carrying == "" and not boat.carried, "set back down")
	var d: Dictionary = story.to_dict()
	check((d.canoe as Array).size() == 4, "where you left it is saved")
	# the dam jam
	story.on_catch()
	story.on_asked_water()
	p.position = Vector2(37.5, 222.4) * 16.0
	await _wait(1.2)
	await _shot("4_dam_jammed")
	print("   at ", p.position / 16.0)
	var t: Dictionary = story.nearest(p.position / 16.0)
	check(not t.is_empty() and t.kind in ["dam_junk", "dam_log"], "the jam has things to clear (%s)" % t.get("kind", "-"))
	check(story.act({"kind": "dam_log", "id": "", "pos": story.DAM_LOG}) == "Need a pry bar", "the log needs a pry bar")
	for j in story.DAM_JUNK:
		hb.haul.clear()
		story.act({"kind": "dam_junk", "id": j[0], "pos": j[2]})
	hb.haul.clear()
	check(story.dam_junk_taken.size() == story.DAM_JUNK.size(), "the junk comes out")
	hb.has_axe = true
	story.act({"kind": "dam_tree", "id": "", "pos": story.DAM_TREE})
	check(story.flag("dam_tree"), "the fallen tree is cut")
	gs.gear[&"pry_bar"] = 1
	var said: String = story.act({"kind": "dam_log", "id": "", "pos": story.DAM_LOG})
	check(story.flag("dam_flowing") and story.goal_done("dam"), "the pry bar frees the log: %s" % said)
	check(story.water_stage() == 1, "water stage 1")
	await _wait(1.0)
	await _shot("5_dam_flowing")
	# the barrel
	p.position = (story.BARREL_AT + Vector2(-2.0, 2.5)) * 16.0
	await _wait(1.5)
	check(story.flag("barrel_found") and story.goal_open("barrel"), "walking near the inlet finds the barrel")
	await _shot("6_barrel_buried")
	check(story.act({"kind": "barrel_dig"}) == "Need a shovel", "digging needs a shovel")
	gs.gear[&"shovel"] = 1
	gs.gear[&"spill_kit"] = 1
	gs.gear[&"hand_cart"] = 1
	story.act({"kind": "barrel_dig"})
	story.act({"kind": "barrel_wrap"})
	await _wait(0.6)
	await _shot("7_barrel_wrapped")
	main._world_happen({"kind": "barrel_load", "id": "", "pos": story.BARREL_AT})
	check(story.barrel == "carried" and p.carrying == "barrel", "loaded on the cart")
	await _wait(0.6)
	await _shot("8_barrel_cart")
	p.position = story.PICKUP_AT * 16.0
	p._interact()
	check(story.barrel == "lot" and p.carrying == "", "set down at the shop lot for pickup")
	clock.day = 7
	clock.minutes = 9.0 * 60.0
	story._pickup_day()
	check(story.barrel == "gone" and story.goal_done("barrel"), "the hazmat pickup takes it")
	check(story.water_stage() == 2, "water stage 2")
	# the water comes back over the days, with Booker's stage lines
	for i in 4:
		clock.day += 1
		hb._heal()
	check(cards.size() >= 1 and cards[0] == 1, "stage card 1 shows (%s)" % str(cards))
	check(hb.stage() == 2, "the water reached stage 2 (health %.2f)" % hb.health)
	main.hud.stage_card(story.LINES.water[1][0], story.LINES.water[1][1])
	await _wait(2.0)
	await _shot("9_stage_card")
	main.iso.zoom = 12.0
	# the shop fixed up
	story.treatments = 6
	story.changed.emit()
	check(story.water_stage() == 5 and story.shop_level() == 3, "all stages: the shop at its best")
	p.position = Vector2(72.0, 150.5) * 16.0
	await _wait(1.5)
	await _shot("10_shop_nice")
	print("%d failed" % fails)
	quit()
