extends SceneTree
## Onota's deep water, its new fish and Wayne's tackle.
##   godot -s tests/onota_fish_test.gd      PART=deep (default), shop or log

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true   # (off the rest of the time: no GPU in the cloud)
	for i in 3:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/onota_" + n + ".png"))
	RenderingServer.render_loop_enabled = false


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	RenderingServer.render_loop_enabled = false
	var part := OS.get_environment("PART")
	match part:
		"log": await _log()
		"shop": await _main(true)
		_: await _main(false)
	print("onota fish %s: %d failed" % [part, fails])
	quit(1 if fails else 0)


func DB_rod() -> StringName:
	for r in root.get_node("DB").rods.values():
		if r.sold and r.rod_type == "spinning":
			return r.id
	return &""


func _log() -> void:
	var map: Resource = load("res://data/maps/onota_lake.tres")
	check(map.species.size() == map.spawn_weights.size(), "%d species, a weight each" % map.species.size())
	var fl = root.get_node("FishLog")
	for sp in map.species:
		check(sp.sprite != null and sp.hourly_activity.size() == 24, String(sp.id))
		fl.entries[sp.id] = {"caught": 1, "seen": true, "best_weight": 1.6, "best_length": 24.0, "best_lure": "Casting Spoon", "first_day": 3}
	var log_menu = load("res://scripts/ui/fish_log_menu.gd").new()
	log_menu.map_data = map
	root.add_child(log_menu)
	log_menu.open()
	await _wait(0.5)
	log_menu._show(map.species[11])
	await _wait(0.5)
	await _shot("fish_log")


func _main(shop: bool) -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	clock.season_override = 1
	clock.season = 1
	clock.minutes = 7.0 * 60.0
	story.set_flag("longpond_unlocked")
	story.set_flag("charted")
	story.on_asked_onota()
	gs.map_id = &"onota_lake"
	gs.cash = 500
	gs.add_tackle(&"casting_spoon", 3)
	var rod: StringName = DB_rod()
	gs.owned_rods.append(rod)
	gs.equipped_rod = rod
	gs.equipped_lure = &"casting_spoon"
	var main: Node = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 12000:
		await process_frame
		if main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(0.5)
	if main.help.visible:
		main.help.close()
		await _wait(0.3)
	if shop:
		main._open_menu(main.shop)
		await _wait(1.0)
		main.shop.mode = main.shop.WALL
		for k in ["lure:casting_spoon", "lure:bucktail_spinner", "lure:trout_dough", "gear:heavy_leader"]:
			check(main.shop._entries.has(k), k + " on the shelves")
		for k in ["lure:casting_spoon", "lure:trout_dough", "gear:heavy_leader"]:
			main.shop.pick(k)
			await _wait(1.2)
			await _shot("shelf_" + k.get_slice(":", 1))
		main.shop._buy(main.shop._entries["gear:heavy_leader"])
		check(gs.leader_id() == &"heavy_leader" and gs.leader_holds(20.0), "heavy leaders hold a big pike")
		gs.map_id = &"turner_pond"
		main.shop._stock_list()
		check(main.shop._entries.has("gear:heavy_leader") and not main.shop._entries.has("lure:casting_spoon"), "Bruce only stocks what you've bought there")
		return
	var pop = main.fish_population if "fish_population" in main else main.underwater.population
	var n := {}
	var shallow := 0
	for r in pop.fish:
		var id := String(r.species.id)
		n[id] = int(n.get(id, 0)) + 1
		if r.species.keeps_deep and float(r.depth) < 6.0:
			shallow += 1
	print("  fish today: ", n)
	check(shallow == 0, "no trout in the warm shallows in summer")
	print("  water: top %.0f F, 12 m down %.0f F" % [clock.water_temp_f(), clock.water_temp_f(12.0)])
	var map = main.overworld.map
	# out over the deepest water, by boat, toward a trout
	var best: Dictionary = {}
	for r in pop.fish:
		if r.species.keeps_deep and map.depth_at(r.home) > 14.0:
			best = r
			break
	check(not best.is_empty(), "trout over the deep hole")
	if best.is_empty():
		return
	var origin: Vector2 = Vector2(best.home) - Vector2(40, 0)
	main.underwater.render_3d = true
	main.mode = main.Mode.UNDERWATER
	main.overworld.set_active(false)
	main.underwater.fly_in = false
	main.underwater.start(map, main.map_data, origin, Vector2(best.home), true)
	main.slice.begin(main.underwater)
	main._apply_views()
	var uw = main.underwater
	check(uw.world_h > 300.0, "the slice is taller than the screen (%d px, bottom %.1f m)" % [uw.world_h, uw.depth_at_x(uw.lure_pos.x)])
	for f in uw.fish.duplicate():   # (leave the trout, or something takes the spoon on the way down)
		if not f.species.keeps_deep:
			uw.fish.erase(f)
			f.queue_free()
	await _wait(1.0)
	await _shot("deep_top")
	var t0 := Time.get_ticks_msec()
	while (uw.lure_pos.y - 70.0) / uw.vppm < 11.0 and Time.get_ticks_msec() - t0 < 30000:
		await process_frame
		if uw.phase != uw.Phase.RETRIEVE:
			break
	await _wait(0.8)
	print("  lure %.1f m, cam_y %.0f, phase %d" % [(uw.lure_pos.y - 70.0) / uw.vppm, uw.cam_y, uw.phase])
	check(uw.cam_y > 50.0, "the view follows the lure down")
	await _shot("deep_down")
	for f in uw.fish:
		print("   ", f.species.id, " %.1f m act %.2f" % [(f.position.y - 70.0) / uw.vppm, f.activity])
