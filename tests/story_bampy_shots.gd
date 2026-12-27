extends SceneTree
## Story mode, part 3: Bruce's six Bampy rumors, Bampy biting only after the dam and the
## Jeep rumor, the catch moment (freeze frame, keep/release, trophy wall), and the
## cleanup paying off (summer oxygen, the riffle trap bonus, half-filling Turner fish).
##   godot -s tests/story_bampy_shots.gd      (saves to tests/screenshots/story3_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("story3_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var camp = root.get_node("Camp")
	var clock = root.get_node("WorldClock")
	var db = root.get_node("DB")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var p = main.overworld.player
	story.on_rod_gift()
	story.met_keeper = true
	var thoughts: Array = []
	story.thought.connect(func(t): thoughts.append(t))

	# --- the ladder
	check(story.bampy_next() == "", "no Bampy talk before anything's happened")
	story.set_flag("canoe_found")   # (Bampy waits for the boat)
	story.on_sold_fish()
	check(story.bampy_next() == "bampy1", "selling a fish readies rumor 1")
	story.talks = true
	main._open_menu(main.shop)
	await _wait(1.2)
	var shop = main.shop
	var ev := InputEventAction.new()
	ev.action = "ui_accept"
	ev.pressed = true
	for i in 6:   # (read through his hello first)
		if shop._lines.is_empty():
			break
		shop._talk_input(ev)
		await _wait(0.2)
	var labels: Array = shop._choices.map(func(c): return c[0])
	check("Any news?" in labels, "the shop talk offers it (%s)" % str(labels))
	shop._open_sub(shop.ASK)
	shop._choice = shop._rows().map(func(r): return r[0]).find("Any news?")
	shop._talk_input(ev)
	await _wait(0.4)
	await _shot("1_bruce_rumor")
	shop._talk_input(ev)
	await _wait(0.3)
	check(story.rumors.has("bampy1"), "rumor 1 heard")
	shop.close()
	await _wait(0.5)
	story.talks = false
	for i in 4:
		story.on_catch("largemouth")
	check(story.bampy_next() == "", "4 largemouth isn't enough")
	story.on_catch("largemouth")
	check(story.bampy_next() == "bampy2", "5 largemouth readies rumor 2")
	story.tell_bampy("bampy2")
	check(main.explore.pins.any(func(pn): return pn.note == "Old pit"), "rumor 2 circles the old pit on the map")
	p.position = (story.JEEP_AT + Vector2(1.5, 1.0)) * 16.0
	await _wait(1.2)
	check(story.found.has("jeep") and story.bampy_next() == "bampy3", "finding the Jeep readies rumor 3")
	story.tell_bampy("bampy3")
	check(main.explore.pins.any(func(pn): return pn.note == "?"), "rumor 3 marks the deep end")
	check(not story.bampy_can_bite(), "Bampy still won't bite: the dam's jammed")
	story.set_flag("dam_flowing")
	check(story.bampy_can_bite(), "dam running + rumor 3: he can bite")
	check(story.bampy_next() == "", "rumor 4 waits a day (the photo)")
	clock.day += 1
	check(story.bampy_next() == "bampy4", "next day: rumor 4")
	story.tell_bampy("bampy4")
	camp.traps.append({"tile": Vector2i(10, 10), "set_at": camp.now_abs() - 600.0})
	camp.check_trap(camp.traps.size() - 1, &"shiners")
	check(story.bampy_next() == "bampy5", "trapped baitfish readies rumor 5")
	story.tell_bampy("bampy5")
	story.on_snap(1.5)
	check(story.bampy_next() == "", "a small fish snapping off doesn't count")
	story.on_snap(4.2)
	check(story.bampy_next() == "bampy6", "a big one snapping off readies rumor 6")
	check(not story.flag("heavy_line"), "no heavy line yet")
	story.tell_bampy("bampy6")
	check(story.flag("heavy_line"), "rumor 6 puts heavier line on the shelf")
	shop._stock_list()
	check(shop._entries.values().any(func(e): return e.res.get("id") == &"mono_20"), "20 lb mono is for sale now")

	# --- the cleanup paying off
	clock.season = 1
	story.flags.erase("dam_flowing")
	var still: float = story.activity_mult()
	story.flags["dam_flowing"] = true
	var flowing: float = story.activity_mult()
	check(still < 1.0 and flowing > still, "summer fish perk up once the dam runs (%.2f -> %.2f)" % [still, flowing])
	clock.season = 0
	var rt := Vector2i(85, 3)
	check(camp.trap_mult(rt) == 1.0, "no riffle trap bonus while the barrel leaks")
	story.barrel = "gone"
	story.changed.emit()
	check(camp.trap_mult(rt) > 1.0, "the riffle bonus is back once the barrel's gone")
	await _wait(0.5)
	check(root.get_node("Ambience")._pools.has(story.INLET_FROGS), "frogs heard at the inlet again")
	gs.creel = [{"species": "yellow_perch", "weight": 1.0, "length": 9.0}]
	camp.fullness = 20.0
	camp.cook(0)
	check(absf(camp.fullness - (20.0 + 38.0 * 0.5)) < 0.01, "a Turner fish only half fills you (%.1f)" % camp.fullness)
	check(thoughts.size() == 1, "and you think about why, once")

	# --- Bampy
	p.position = Vector2(68.0, 151.0) * 16.0
	camp.pitch(Vector2i(68, 150))
	await _wait(1.0)
	var lm = db.species[&"largemouth"]
	var lure = db.lures[&"shiners"]
	main._on_underwater_finished({"result": "landed", "species": lm, "lure": lure, "weight": 11.4, "length": 25.0, "legend": "Bampy"})
	await _wait(2.6)
	await _shot("2_freeze_frame")
	await _wait(4.0)
	check(main.catch_popup.visible, "the catch card follows the photo")
	await _shot("3_bampy_card")
	main.catch_popup._release()
	await _wait(0.5)
	check(story.trophies.get("bampy", "") == "replica" and story.flag("bampy_caught"), "released: a replica mount")
	check(story.bampy_can_bite(), "let go, he's still out there")
	main.iso.zoom = 3.0
	p.position = Vector2(69.5, 151.0) * 16.0
	await _wait(1.5)
	await _shot("4_trophy_replica")
	story.trophies.bampy = "real"
	story.changed.emit()
	await _wait(0.8)
	await _shot("5_trophy_real")
	var d: Dictionary = story.to_dict()
	check(d.trophies.bampy == "real" and int(d.largemouth) == 5, "trophies and the count are saved")
	print("%d failed" % fails)
	quit()
