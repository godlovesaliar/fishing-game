extends SceneTree
## Square stows the rod (casting takes it out), a tap by a tree stows instead of
## chopping, a fish from the bank is landed at the water's edge, and the seasons
## follow the calendar.
##   godot -s tests/stow_season_test.gd

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _frames(2)
	main.help.close()
	await _frames(2)
	var clock = root.get_node("WorldClock")
	var hb = root.get_node("HomeBase")
	var p = main.overworld.player
	var am = main.iso.player_model
	var map = main.overworld.map

	# --- the rod: Square stows it, casting takes it back out
	p.position = Vector2(map.player_start) * 16.0 + Vector2(8, 8)
	await _frames(3)
	var start_stowed: bool = p.rod_stowed
	p.rod_stowed = false
	await _frames(10)
	check(not am.pose.stowed, "rod in hand")
	var labels: Array = main.overworld.prompts().map(func(x): return x[1])
	var near_thing: bool = not hb.nearest(p.position / 16.0).is_empty() or p.near_boat() or p.near_shop()
	if not near_thing:
		check(labels.has("Stow rod"), "Square offers Stow rod (%s)" % [labels])
		p._interact()
		await _frames(30)
		check(p.rod_stowed and am.pose.stowed, "Square slings the rod on the back")
		labels = main.overworld.prompts().map(func(x): return x[1])
		check(labels.has("Rod out"), "and then offers Rod out (%s)" % [labels])
	p.rod_stowed = true
	await _frames(5)
	am.state = "jog"
	await _frames(2)
	check(am.pose.stowed, "jogging doesn't take it out")
	p.rod_stowed = false
	am.state = "jog"
	await _frames(2)
	check(not am.pose.stowed, "nor stow it")
	p.rod_stowed = true
	p._cast_armed = true
	p._start_aim()
	check(not p.rod_stowed, "casting takes the rod out")
	p.state = p.State.WALK
	main.iso.player_model.play("idle", 0.0)
	await _frames(5)
	am.act("pickup")
	await _frames(5)
	check(am.pose.stowed, "a chore slings it on the back for a moment")
	await create_timer(1.2).timeout
	check(not am.pose.stowed, "and it comes back to hand after")
	check(start_stowed, "a new game starts with the rod on the back")

	# --- a tap by a tree stows the rod; it takes a hold to chop
	hb.has_axe = true
	var tree: Vector2 = hb.tree_near.call(Vector2(57.0, 162.0), 5.0)
	p.position = (tree + Vector2(0.6, 0.0)) * 16.0
	p.rod_stowed = false
	await _frames(3)
	var near: Dictionary = hb.nearest(p.position / 16.0)
	check(String(near.get("kind", "")) == "tree", "standing by a tree (%s)" % near.get("kind", "nothing"))
	labels = main.overworld.prompts().map(func(x): return x[1])
	check(labels.has("Hold: Chop tree"), "the prompt says to hold (%s)" % [labels])
	var n_felled: int = hb.felled.size()
	Input.action_press("interact")
	p._interact()
	Input.action_release("interact")   # (a tap: let go before the next tick)
	await _frames(3)
	check(p.rod_stowed and p.busy_t <= 0.0 and am.state != "chore", "a quick tap stows the rod, no chop")
	await create_timer(3.5).timeout
	check(hb.felled.size() == n_felled, "the tree is still up")

	# --- from the bank, a fish comes in to the water's edge, not over the land
	var uw = main.underwater
	var bank := Vector2.INF
	var aim := Vector2.ZERO
	for y in range(map.height):
		for x in range(map.width):
			var t := Vector2i(x, y)
			if not map.is_walkable(t) or map.char_at(t) == "D":
				continue
			for d in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)]:
				var mid: Vector2i = t + d / 3
				if not map.is_water(mid) and map.is_water(t + d) and map.is_water(t + d * 3):
					bank = Vector2(t) * 16.0 + Vector2(8, 8)
					aim = Vector2(d)
					break
			if bank != Vector2.INF:
				break
		if bank != Vector2.INF:
			break
	check(bank != Vector2.INF, "found a bank with dry ground before the water")
	main._on_cast_landed(bank, bank + aim * 16.0 * 4.0, false)
	await _frames(2)
	check(uw.edge_m > 0.5, "the slice knows the water starts %.1f m out" % uw.edge_m)
	var f = null
	for c in uw.fish:
		f = c
		break
	if f == null:
		var sp = load("res://data/species/largemouth_bass.tres")
		f = load("res://scripts/underwater/fish_actor.gd").new()
		f.view = uw
		f.setup(sp, 1.0, Vector2(uw.land_x, uw.bottom_y(uw.land_x) - 6.0), 1.0, 0.0)
		uw.fish_layer.add_child(f)
		uw.fish.append(f)
	f.position = Vector2(uw.land_x, uw.bottom_y(uw.land_x) - 6.0)
	uw.biter = f
	uw._start_fight()
	check(uw.fight.land_m == uw.edge_m, "the fight lands it at the edge")
	var result := {}
	uw.finished.connect(func(r): result.merge(r), CONNECT_ONE_SHOT)
	var closest := INF
	root.get_node("GameState").set_drag(0.5)
	Input.action_press("reel", 0.6)
	for i in 20000:
		if not result.is_empty():
			break
		uw.fight.stamina = minf(uw.fight.stamina, 0.3)
		uw._fight(1.0 / 60.0)
		if result.is_empty():
			closest = minf(closest, (f.position.x - uw.angler_x) * uw.dir / uw.hppm)
	Input.action_release("reel")
	check(String(result.get("result", "")) == "landed", "landed (%s)" % result.get("result", "nothing"))
	check(closest >= uw.edge_m, "the fish never came up on land (closest %.1f m, water at %.1f m)" % [closest, uw.edge_m])

	# --- seasons follow the calendar, every DAYS_PER_SEASON days
	var n: int = clock.DAYS_PER_SEASON
	clock.season_override = -1
	check(clock.season_for_day(1) == clock.START_SEASON, "day 1 is the starting season")
	check(clock.season_for_day(n) == clock.START_SEASON and clock.season_for_day(n + 1) == (clock.START_SEASON + 1) % 4, "it turns after %d days" % n)
	check(clock.season_for_day(4 * n + 1) == clock.START_SEASON, "and comes round in a year")
	clock.season_override = 3
	check(clock.season_for_day(n + 1) == 3 and clock.season_for_day(1) == 3, "Free Fish keeps its pick")
	clock.season_override = -1
	clock.day = n + 1
	check(clock.sync_season() and clock.season == (clock.START_SEASON + 1) % 4, "the world catches up at a sleep or a load")
	uw._end({"result": "cancel"})
	await _frames(2)
	main._wake_into_season()
	await _frames(30)
	check(main.fade.color.a < 1.0 and p.busy_t > 0.0, "waking into a new season fades in by the tent")
	print("stow/season test: %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(fails)
