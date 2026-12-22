extends SceneTree
## Long Pond's survey: asking Ralph, marking rocks from the boat, raking up clams in waders, what
## it changes, One Eyed Milton (PART=survey), the shells at Turner (PART=turner), and a
## look at Ralph (PART=ralph).
##   PART=survey godot -s tests/survey_test.gd   (screenshots: tests/screenshots/survey_*.png)

var fails := 0
var main: Node
var finished := false     # (a script error stops a part short without failing a check)


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/survey_" + n + ".png"))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _menu() -> String:
	var said := ""
	main.shop._make_choices()
	for c in main.shop._choices:
		said += String(c[0]) + " | "
	return said


## Picks a choice by its words and clicks through everything said.
func _pick(words: String) -> void:
	main.shop._make_choices()
	for c in main.shop._choices:
		if String(c[0]) == words:
			(c[1] as Callable).call()
			while not main.shop._lines.is_empty():
				var line: Array = main.shop._lines.pop_front()
				if line[2] is Callable:
					(line[2] as Callable).call()
			return
	check(false, "no choice: " + words)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var part := OS.get_environment("PART")
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	clock.minutes = 10.0 * 60.0
	gs.unlocked_maps.append(&"long_pond")
	gs.map_id = &"turner_pond" if part == "turner" else &"long_pond"
	gs.cash = 100
	if part == "turner":
		story.learn_tip("lp_shells")
		story.shells_dug = [0, 1, 2, 3]
		story.pails = 4
		story.tick_step("shells", "dig")
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	for i in 900:
		await process_frame
		if main.iso and main.iso.player_model and main.overworld and main.population:
			break
	await _wait(2.0)
	if main.help.visible:
		main.help.close()
	var p = main.overworld.player
	var b = main.overworld.boat
	if part == "survey":
		await _survey(gs, story, clock, p, b)
	elif part == "turner":
		await _turner(gs, story, clock, p)
	else:
		story.talks = true
		story.met_keeper = true
		main._open_menu(main.shop)
		await _wait(2.5)
		await _shot("ralph_talk")
		main.shop._end_talk()
		main.shop.go_to(0)
		await _wait(1.5)
		await _shot("ralph_shop")
		main.shop.pick("lure:jerkbait")
		main.shop.press()
		main.shop.to_register()
		await _wait(2.0)
		await _shot("ralph_register")
		main.shop.visible = false
		var v: Node = main.shop.find_children("*", "TextureRect", true, false).filter(func(n): return n.get("_cam") != null)[0]
		var cam: Camera3D = v._cam
		v.set_process(false)
		for ch in v._vp.get_children():
			if ch is Node3D and ch != v.keep and not ch is Light3D and not ch is Camera3D and ch.get_class() != "WorldEnvironment":
				ch.visible = false
		cam.global_position = v.keep.global_position + Vector3(0, 1.35, 1.05)
		cam.look_at(v.keep.global_position + Vector3(0, 1.28, 0))
		await _wait(0.5)
		await RenderingServer.frame_post_draw
		v._vp.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/survey_ralph_shirt.png"))
	if part != "ralph" and not finished:
		check(false, "ran to the end")
	print("survey %s: %d failed" % [part, fails])
	quit(1 if fails else 0)


func _survey(gs, story, clock, p, b) -> void:
	check(story.lake_rocks.size() == 19 and story.clam_beds.size() == 6, "the map's rocks and clam beds")
	check(not story.legend_here(), "no Milton yet")
	check(main.iso.anglers.npcs.filter(func(n): return n.local).size() == 1 and main.iso.anglers.npcs.size() == 5, "a local, one on the bank, three boats")
	main.shop.open()
	check(not _menu().contains("rocks and the clams"), "nothing to ask Ralph before you've seen anything")
	main.shop.close()
	p.position = Vector2(150.5, 340.5) * 16.0
	story.player_tile = p.position / 16.0
	story.poll()
	check(story.flag("lp_found") and "clams" in story.thoughts_had, "the clams by the ramp catch your eye")
	story.fines["long_pond"] = 40
	main.shop.open()
	_pick("Ask about the rocks and the clams")
	check(story.goal_open("survey") and story.fine_here() == 0, "Ralph gives you the survey, and the ticket goes")
	_pick("Ask where to look next")
	check(story.survey_hint_day == clock.day and story.survey_hint() == "survey_wait", "one hint a day")
	main.shop.close()
	# a clam bed on foot
	p.state = p.State.WALK
	p.position = Vector2(149.6, 340.5) * 16.0
	var t: Dictionary = p.world_action.call()
	check(String(t.get("kind", "")) == "clam_map", "Square rakes up clams")
	check(story.act(t) == "Need waders on", "not without waders")
	gs.gear[&"waders"] = 1
	gs.put_on("legs", &"waders")
	check(gs.wearing(&"waders"), "waders on")
	p.world_do.call(t)
	await _wait(3.5)
	check(story.clams_mapped == [5], "raked up")
	for i in 5:
		story.act({"kind": "clam_map", "id": str(i)})
	# the rocks, from the boat
	p.busy_t = 0.0   # (the clam rake plays out slower than real time on a slow machine)
	b.setup(&"jon")
	p.in_boat = true
	p.state = p.State.BOAT
	b.position = Vector2(91.43 + 3.2, 299.05) * 16.0
	b.speed = 0.0
	check(p.boat_action.call().is_empty(), "Acre Rock doesn't show from 3 tiles off")
	b.position = Vector2(91.43 + 2.2, 299.05) * 16.0
	b.speed = 60.0
	check(p.boat_action.call().is_empty(), "nor at speed")
	b.speed = 0.0
	t = p.boat_action.call()
	check(String(t.get("label", "")) == "Mark rock", "but right on it, slow, it does")
	p.position = b.position
	await _wait(0.3)
	await physics_frame
	Input.action_press("interact")
	for i in 3:
		await physics_frame
	Input.action_release("interact")
	check(p.in_boat and story.rocks_marked.size() == 1 and "acre_rock" in story.thoughts_had, "Square marks it, and you stay in the boat")
	main.iso.zoom = 7.0
	await _wait(1.5)
	await _shot("buoy")
	var presses := 1
	for i in 19:
		if not i in story.rocks_marked:
			var r: Array = story.lake_rocks[i]
			b.position = (r[0] + Vector2(r[1] + 1.0, 0)) * 16.0
			t = p.boat_action.call()
			if t.is_empty():
				check(false, "rock %d can't be marked" % i)
				continue
			p.world_do.call(t)
			presses += 1
	check(story.survey_ready(), "all charted (%d stops for the rocks)" % presses)
	b.position = Vector2(17.62 + 3.0, 162.38 + 1.5) * 16.0
	p.position = b.position
	await _wait(2.0)
	await _shot("west_bay")
	var before: int = main.population.fish.size()
	main.shop.open()
	var cash: int = gs.cash
	_pick("Show Ralph the chart")
	check(story.goal_done("survey") and gs.cash == cash + 150, "Ralph pays")
	main.population.generate(main.overworld.map, main.map_data, clock.day, clock.season)
	var after: int = main.population.fish.size()
	check(after > before + 40, "more fish by the rocks (%d to %d)" % [before, after])
	check(main.population.fish.any(func(f): return f.has("legend")), "Milton's in the lake")
	_pick("Any news?")
	check(story.rumors.has("milton1") and story.milton_next() == "", "the finger story")
	story.on_catch("chain_pickerel", "")
	_pick("Any news?")
	check(story.rumors.has("milton2"), "and where to look, after a pickerel")
	check(not story.legend_can_bite(), "not at 10 in the morning")
	clock.minutes = 6.0 * 60.0
	check(story.legend_can_bite(), "at 6 he can")
	story.on_catch("chain_pickerel", "One Eyed Milton")
	check(story.found.has("milton") and not story.found.has("grindle"), "Milton caught (not the Grindle)")
	main.shop.close()
	# the local's tip, and the shells
	check(story.local_tip() == "lp_shells", "the local has a tip")
	story.learn_tip("lp_shells")
	p.in_boat = false
	p.state = p.State.WALK
	p.position = Vector2(149.6, 340.5) * 16.0
	t = p.world_action.call()
	check(String(t.get("kind", "")) == "shell_dig", "shells to dig at a mapped bed")
	for i in 5:
		story.act({"kind": "shell_dig", "id": str(i)})
	check(story.pails == 4, "four pails is plenty")
	var d: Dictionary = JSON.parse_string(JSON.stringify(story.to_dict()))
	story.from_dict(d)
	check(story.rocks_marked.size() == 19 and 3 in story.shells_dug and story.pails == 4 and story.clams_mapped.has(5), "the save keeps it")
	finished = true


func _turner(gs, story, clock, p) -> void:
	for id in story.SHELL_BEDS:
		var at: Vector2 = story.SHELL_BEDS[id]
		var ok := false
		for k in 24:
			var q := at + Vector2.from_angle(TAU * k / 24.0) * 1.2
			if p._feet_ok(q * 16.0):
				ok = true
				p.position = q * 16.0
		check(ok, "you can stand by " + id)
		var t: Dictionary = p.world_action.call()
		check(String(t.get("kind", "")) == "shell_spread", "Spread shells at " + id)
		p.world_do.call(t)
		await _wait(3.4)
	check(story.shell_beds.size() == 4 and story.pails == 0, "all spread")
	main.iso.zoom = 6.0
	await _wait(4.0)
	await _shot("turner_shells")
	var n: int = story.treatments
	clock.day += 5
	story.poll()
	check(story.treatments == n + 1 and story.goal_done("shells"), "five days on, one more treatment")
	finished = true
