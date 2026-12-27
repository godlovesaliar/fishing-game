extends SceneTree
## The bait shops' daily wanted fish (Bounty): the picks, the extra money, the limit, the save.
##   godot --headless -s tests/bounty_test.gd
## With a display it also saves tests/screenshots/bounty_*.png.

var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failed += 1


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.render_loop_enabled = false   # (nothing drawn while it waits)
	await create_timer(1.6).timeout
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/bounty_%s.png" % n))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	if main.help.visible:
		main.help.close()
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	var story = root.get_node("Story")
	var db = root.get_node("DB")
	var bounty = load("res://scripts/core/bounty.gd")
	clock.paused = true
	story.met_keeper = false
	_expect(bounty.fish() == null, "nothing wanted before you've met Bruce")
	story.met_keeper = true
	gs.bounty_seed = 12345
	gs.bounty_sold = {}
	for id in [&"turner_pond", &"agawam_mill_pond", &"long_pond"]:
		var last := ""
		var repeats := 0
		var bass := 0
		var by_season := [{}, {}, {}, {}]
		for d in range(1, 41):
			var sp = bounty.pick(db.maps[id], d)
			if String(sp.id) == last and (d - 1) % 10 != 0:
				repeats += 1
			last = String(sp.id)
			if last in ["largemouth", "smallmouth"]:
				bass += 1
			by_season[clock.season_for_day(d)]["%s +$%d" % [sp.display_name, bounty.extra(sp)]] = true
		for s in 4:
			print("  %s, %s: %s" % [id, clock.SEASON_NAMES[s], ", ".join(by_season[s].keys())])
		_expect(repeats == 0 and bass == 0, "%s: no repeats, no bass" % id)
	var sp = bounty.fish()
	var one: int = gs.fish_value(sp, 1.0)
	_expect(bounty.extra_for(sp) == bounty.extra(sp), "a fresh one pays extra")
	gs.creel = []
	for i in 5:
		gs.add_to_creel({"species": String(sp.id), "weight": 1.0, "length": 9.0, "lure": "Nightcrawlers"})
	_expect(gs.creel_value() == one * 5 + bounty.extra(sp) * 3, "only 3 of 5 pay extra")
	_expect(bounty.extra_for(sp) == 0, "with 3 kept, the next one pays the usual")
	gs.creel = gs.creel.slice(0, 2)
	var cash: int = gs.cash
	gs.sell_creel()
	_expect(gs.cash == cash + (one + bounty.extra(sp)) * 2 and bounty.sold() == 2, "sold 2 with the extra")
	gs.save_game()
	gs.bounty_seed = 0
	gs.bounty_sold = {}
	gs.load_game()
	_expect(bounty.fish().id == sp.id and bounty.sold() == 2, "the save remembers")
	root.get_node("GameInput").using_pad = true
	main.hud.toast("You sleep 8 hours. It's 6:00 AM, day 2." + bounty.line(), 6.0)
	await _shot("morning")
	main.catch_popup.species = sp
	main.catch_popup.weight = sp.max_weight_lb * 0.6
	main.catch_popup.length = 8.0
	main.catch_popup.lure_name = "Nightcrawlers"
	main.catch_popup.personal_best = true
	main._open_menu(main.catch_popup)
	await _shot("catch")
	main.catch_popup.close()
	await create_timer(0.3).timeout
	story.talks = true
	main._open_menu(main.shop)
	await _shot("talk")
	main.shop._end_talk()
	await _shot("wall")
	main.shop.close()
	main._open_menu(main.journal)
	main.journal.open_at("Fish log")
	await _shot("log")
	main.journal.close()
	clock.day += 1
	_expect(bounty.sold() == 0 and bounty.fish().id != sp.id, "a new fish the next day")
	print("%d failed" % failed)
	quit(1 if failed else 0)
