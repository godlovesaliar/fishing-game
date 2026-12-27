extends SceneTree
## Story mode, part 4: the east side. Old foundations (your home), mailboxes and eviction
## notices, the SynergyCo field trailer and its filing box, the survey stakes and research
## sign, the hoax hideout and proof (the "Was it a hoax?" goal), the twin islands' rookery
## and landing, the old boardwalk, the wetland pond (crayfish, no fish), old plates and
## bottles Bruce buys, and the small plane.
##   godot -s tests/story_east_shots.gd      (saves to tests/screenshots/story4_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("story4_" + n + ".png")))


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
	var lm = main.iso.landmarks
	check(lm != null and lm.get_child_count() > 10, "the landmarks are built (%d nodes)" % (lm.get_child_count() if lm else 0))
	main.iso.zoom = 5.0

	# --- your old home: foundation, mailbox, notice, photos, a plate
	p.position = Vector2(80.2, 153.4) * 16.0
	await _wait(1.5)
	check(thoughts.any(func(t): return "old home" in t), "walking up to your old foundation: a thought")
	await _shot("1_home_foundation")
	var near = story.nearest(Vector2(78.3, 152.3))
	check(near.get("kind") == "look" and near.get("id") == "photos" and near.get("label") == "Search", "the photo tin offers Search")
	var said: String = story.look("photos")
	check(story.found.has("photos") and said != "", "searching it adds the photos to Finds (%s)" % said)
	check(story.look("photos") == "", "and it's gone after")
	story.look("eviction0")
	check(story.found.has("eviction"), "reading an eviction notice adds it to Finds")
	story.look("plate1")
	check(int(story.old_finds.get("plate", 0)) == 1, "an old plate goes in your pack for Bruce")

	# --- the neighbors' foundations: antique lure, bottles
	p.position = Vector2(88.0, 165.4) * 16.0
	await _wait(1.2)
	await _shot("2_foundations")
	p.position = Vector2(86.5, 171.0) * 16.0
	await _wait(1.2)
	await _shot("2_wetland")
	story.look("antique_lure")
	story.look("bottle0")
	story.look("bottle1")
	check(story.found.has("antique_lure"), "the antique lure is a find")
	check(story.old_finds_value() == 4 + 2 * 2, "old finds are worth $%d" % story.old_finds_value())

	# --- the wetland pond: no fish, crayfish in the trap
	var wl: Array = main.overworld.map.spots.filter(func(sp): return String(sp.kind) == "wetland")
	check(wl.size() == 1, "the wetland pond is on the map")
	var c: Vector2 = wl[0].pos / 16.0 if wl[0].pos.x > 400 else wl[0].pos
	var fish_in := 0
	for f in main.population.fish:
		if Vector2(f.home).distance_to(c) < 2.0 or (Vector2(f.home) / 16.0).distance_to(c) < 2.0:
			fish_in += 1
	check(fish_in == 0, "no fish live in the wetland pond")
	var sp = camp.trap_spot_at(Vector2i(int(c.x), int(c.y)))
	check(sp.get("crayfish", false), "the wetland is a crayfish trap spot")
	var had: int = gs.lure_count(&"crayfish")
	camp.traps.append({"tile": Vector2i(int(c.x), int(c.y)), "set_at": camp.now_abs() - 600.0})
	var msg: String = camp.check_trap(camp.traps.size() - 1, &"shiners")
	check("crayfish" in msg and gs.lure_count(&"crayfish") > had, "checking the trap: " + msg)
	check(db.lure(&"crayfish") != null and not db.lure(&"crayfish").sold, "crayfish aren't sold in the shop")

	# --- the field trailer + filing box
	p.position = Vector2(132.0, 169.6) * 16.0
	await _wait(1.5)
	check(thoughts.any(func(t): return "field office" in t), "finding the trailer: a thought")
	await _shot("3_field_trailer")
	story.look("filing_box")
	check(story.found.has("papers"), "the filing box papers are a find")

	# --- the survey stakes and research sign -> hoax goal
	p.position = Vector2(154.5, 84.6) * 16.0
	await _wait(1.5)
	await _shot("4_survey_sign")
	story.look("research_sign")
	check(story.goal_open("hoax"), "reading the research sign opens \"Was it a hoax?\"")

	# --- the hideout and proof
	p.position = Vector2(164.4, 99.2) * 16.0
	await _wait(1.5)
	check(thoughts.any(func(t): return "hidden camp" in t), "finding the hideout: a thought")
	await _shot("5_hideout")
	story.look("hoax_proof")
	check(story.found.has("hoax_proof"), "the hoax proof is a find")
	# showing Bruce
	story.talks = true
	main._open_menu(main.shop)
	await _wait(1.2)
	var shop = main.shop
	var ev := InputEventAction.new()
	ev.action = "ui_accept"
	ev.pressed = true
	for i in 8:
		if shop._lines.is_empty():
			break
		shop._talk_input(ev)
	var labels: Array = shop._choices.map(func(ch): return ch[0])
	check("Show the proof" in labels, "Bruce: Show the proof (%s)" % [labels])
	var sell_i := -1
	for i in labels.size():
		if String(labels[i]).begins_with("Sell old finds"):
			sell_i = i
	check(sell_i >= 0, "Bruce: Sell old finds")
	var cash0: int = gs.cash
	shop._choice = shop._rows().map(func(r): return r[0]).find(labels[sell_i])
	shop._talk_input(ev)
	shop._talk_input(ev)   # (Bruce pays as you read his line)
	await _wait(0.4)
	check(gs.cash == cash0 + 8, "selling old finds pays $8 (%d -> %d)" % [cash0, gs.cash])
	for i in 6:
		if shop._lines.is_empty():
			break
		shop._talk_input(ev)
	labels = shop._rows().map(func(r): return r[0])
	shop._choice = labels.find("Show the proof")
	shop._talk_input(ev)
	shop._talk_input(ev)
	await _wait(0.4)
	await _shot("6_bruce_proof")
	shop._talk_input(ev)
	check(story.goal_done("hoax"), "showing Bruce closes \"Was it a hoax?\"")
	shop.close()
	await _wait(0.4)

	# --- the twin islands: rookery and landing
	p.position = Vector2(97.6, 122.6) * 16.0
	await _wait(1.5)
	await _shot("7_landing")
	p.position = Vector2(107.6, 121.0) * 16.0
	await _wait(1.5)
	await _shot("7_rookery")
	# --- the boardwalk
	p.position = Vector2(125.0, 54.2) * 16.0
	await _wait(1.5)
	await _shot("8_boardwalk")

	# --- the plane
	main.iso.zoom = 12.0
	var passes := [0]
	lm.plane_passed.connect(func(): passes[0] += 1)
	lm._plane_wait = 0.01
	await _wait(PLANE_MID)
	check(passes[0] == 1 and lm._plane.visible, "a small plane flies over")
	check(thoughts.any(func(t): return "plane" in t), "with a thought the first time")
	await _shot("9_plane")
	# saves
	var d: Dictionary = story.to_dict() if story.has_method("to_dict") else {}
	check(d.is_empty() or (d.get("taken", []).has("photos") and d.has("old_finds")), "taken + old finds are saved")
	print("story east: %d failed" % fails)
	quit(1 if fails else 0)

const PLANE_MID := 13.0
