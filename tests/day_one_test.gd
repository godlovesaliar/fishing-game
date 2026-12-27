extends SceneTree
## Day one of a new story: you start at the bus stop with the bait shop on the map, the
## button cards come up one at a time and go once you've done them, and the first time at
## the campfire sends you to Bruce about an axe.
##   godot --fixed-fps 60 -s tests/day_one_test.gd      (saves to tests/screenshots/day1_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0
var gs: Node
var st: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("day1_" + n + ".png")))
	RenderingServer.render_loop_enabled = false


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


## Pick one of Bruce's choices by name.
func _ask(main, label: String) -> void:
	main.shop._lines.clear()
	main.shop._make_choices()
	for c in main.shop._choices:
		if c[0] == label:
			c[1].call()
			return
	check(false, "Bruce has the choice: " + label)


func _hold(action: String, secs: float) -> void:
	Input.action_press(action)
	await _wait(secs)
	Input.action_release(action)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	gs = root.get_node("GameState")
	st = root.get_node("Story")
	var hb = root.get_node("HomeBase")
	for n in range(1, gs.FILES + 1):
		gs.erase_file(n)
	gs.new_game()
	gs.use_file(1)
	gs.show_title = false
	st.auto_intro = true
	st.talks = true
	RenderingServer.render_loop_enabled = false   # (drawn only for the shots; run with --fixed-fps 60)
	change_scene_to_file("res://scenes/main/main.tscn")
	for i in 900:
		await process_frame
		if current_scene and current_scene.get("opening") != null:
			break
	var main = current_scene
	main.opening.skip()
	await _wait(0.8)
	var ed = main.ui_root.get_node_or_null("AnglerEditor")
	ed.closed.emit()
	ed.queue_free()
	await _wait(0.5)
	main.opening.next()
	await _wait(2.5)
	var p = main.overworld.player
	var at: Vector2 = p.position / 16.0
	check(at.distance_to(st.BUS_STOP_AT) < 3.0, "a new story starts at the bus stop %s" % at)
	check(main.explore.pins.any(func(x): return x.note == "Bait shop"), "the bait shop is pinned on the map")
	var les = main.lessons
	check(les._now == "walk", "first card: walk (%s)" % les._now)
	await _shot("1_walk")
	await _hold("move_left", 0.7)
	await _hold("move_right", 1.4)
	await _wait(2.4)
	check(les._now == "sprint", "then sprint (%s)" % les._now)
	les.learn("sprint")
	les.learn("camera")
	await _wait(2.3)
	check(les._now == "map", "then the map (%s)" % les._now)
	await _shot("2_map_card")
	main._open_menu(main.map_menu)
	await _wait(0.6)
	await _shot("3_map")
	main.map_menu.close()
	check(les.learned("map"), "opening the map is learning it")
	# Bruce gives you the rod
	p.position = Vector2(70.5, 148.6) * 16.0
	st.on_rod_gift()
	await _wait(2.4)
	check(les._now == "rod", "with a rod: rod out (%s)" % les._now)
	await _shot("4_rod")
	await _wait(9.0)
	p.rod_stowed = false
	p.position = Vector2(67.5, 140.5) * 16.0
	await _wait(2.4)
	check(les._now == "cast", "by the water: cast (%s)" % les._now)
	await _shot("5_cast")
	main._on_cast_landed(p.position, p.position + Vector2(-60, 0), false)
	await _wait(4.5)
	check(les.learned("cast"), "casting is learned")
	check(les._now == "reel" or main.underwater.phase != 0, "in the water: reel (%s)" % les._now)
	await _shot("6_reel")
	main.underwater.finished.emit({"result": "none"})
	main.underwater.visible = false
	# a few fish, then a bass past the lure makes you want a boat
	check(not st.goals.has("camp"), "making camp isn't a goal yet")
	check(not st.boat_ask_ready() and not st.far_bass_due(), "no boat question yet")
	for i in 3:
		st.on_catch("yellow_perch")
	check(st.far_bass_due(), "three fish: the bass is due")
	p.position = Vector2(67.5, 140.5) * 16.0
	var reach: float = p.cast_distance(1.0)
	main._on_cast_landed(p.position, p.position + Vector2(-reach * 0.3, 0), false)
	check(main.underwater.far_bass == null, "not on a short cast")
	main.underwater.finished.emit({"result": "none"})
	await _wait(0.3)
	main._on_cast_landed(p.position, p.position + Vector2(-reach, 0), false)
	var bass = main.underwater.far_bass
	check(bass != null, "a long cast shows it")
	await _wait(3.6)
	await _shot("6b_far_bass")
	check(st.flag("boat_want") and st.goal_open("boat") and st.boat_ask_ready(), "seeing it: you want a boat, and can ask")
	main.underwater.finished.emit({"result": "none"})
	main.underwater.visible = false
	# the campfire, toward evening
	st.poll()
	check(not st.goals.has("camp"), "still no camp goal in the morning")
	root.get_node("WorldClock").minutes = 17 * 60 + 5.0
	st.poll()
	check(st.goal_open("camp"), "toward evening: make camp")
	p.rod_stowed = true
	check(not st.goals.has("axe"), "no axe goal before the campfire")
	main._open_menu(main.cook_menu)
	await _wait(0.4)
	main.cook_menu.close()
	check(st.goal_open("axe") and st.axe_ask_ready(), "the first time at the campfire opens the axe goal")
	await _wait(1.0)
	for i in 250:
		if main.hud.toast_label.text.contains("axe") or main.hud.toast_label.text.contains("Axe"):
			break
		await _wait(0.1)
	check(main.hud.toast_label.text.contains("Ask Bruce"), "and says so: " + main.hud.toast_label.text)
	await _shot("7_axe_goal")
	main._open_menu(main.shop)
	await _wait(0.6)
	main.shop._lines.clear()
	main.shop._make_choices()
	main.shop._update()
	check(main.shop._choices.any(func(c): return c[0] == "Ask about an axe"), "Bruce can be asked about it")
	await _shot("8_shop")
	# one big lead a day
	check(st.bampy_next() == "", "Bampy waits for the boat")
	st.on_asked_boat()
	check(st.goal_done("boat"), "asking finishes the boat goal")
	check(not st.lead_free() and st.goal_next("axe").ends_with("tomorrow"), "after the canoe, the axe waits for tomorrow")
	_ask(main, "Ask about an axe")
	check(main.shop._lines[-1][1] == st.SHOP.lead_wait, "and Bruce says so")
	_ask(main, "Ask about a boat")
	check(main.shop._lines[-1][1] == st.SHOP.boat_reply, "the canoe can be asked about again")
	st.from_dict(st.to_dict())
	check(not st.lead_free(), "saved")
	st.set_flag("saw_jon_boat")
	st.set_flag("sold_fish")
	_ask(main, "Any news?")
	check(main.shop._lines[-1][1] == st.SHOP.bampy_none, "no Bampy story the same day")
	root.get_node("WorldClock").day += 1
	_ask(main, "Ask about the trashed jon boat")
	check(main.shop._lines[-1][1] == st.SHOP.jon_jammed, "the 'Gwam waits for the culvert")
	hb.culvert_clear = true
	_ask(main, "Ask about the trashed jon boat")
	check(main.shop._lines.size() == 3, "and opens once it's clear")
	_ask(main, "Ask about an axe")
	check(main.shop._lines[-1][1] == st.SHOP.axe_reply, "next day: the axe")
	main.shop._lines.clear()
	st.on_asked_axe()
	main.shop._make_choices()
	check(not main.shop._choices.any(func(c): return c[0] == "Ask about an axe"), "once")
	check(main.explore.pins.any(func(x): return x.note == "Axe?"), "the island is marked")
	main.shop.close()
	hb.has_axe = true
	st.poll()
	check(st.goal_done("axe") and not main.explore.pins.any(func(x): return x.note == "Axe?"), "taking the axe finishes it and clears the mark")
	# an older story never sees the cards
	st.flags.erase("tips")
	await _wait(0.3)
	check(les._alpha == 0.0, "no cards in a story from before them")
	for n in range(1, gs.FILES + 1):
		gs.erase_file(n)
	print("day one: %d failed" % fails)
	quit(1 if fails else 0)
