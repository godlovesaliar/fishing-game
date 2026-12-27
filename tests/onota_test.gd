extends SceneTree
## Onota Lake: the unlock at Ralph's, the Mass Pike drive, the ramp lot, the roads and the lake.
##   godot -s tests/onota_test.gd      PART=lake (default), route, home, ralph or wayne

var fails := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true   # (off the rest of the time: no GPU in the cloud)
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/onota_" + n + ".png"))
	RenderingServer.render_loop_enabled = false


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


## Can the truck get from one place to another, tile to tile?
func _reach(t, from: Vector2, to: Vector2) -> bool:
	var q := [Vector2i(from)]
	var seen := {q[0]: true}
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		if Vector2(c).distance_to(to) < 2.0:
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if seen.has(n) or not t.map.in_bounds(n):
				continue
			seen[n] = true
			var ok := true
			for k in 3:
				ok = ok and t.drivable((Vector2(c).lerp(Vector2(n), k / 2.0) + Vector2(0.5, 0.5)) * 16.0)
			if ok:
				q.append(n)
	return false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	RenderingServer.render_loop_enabled = false
	var part := OS.get_environment("PART")
	if part == "":
		part = "lake"
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	var BM = load("res://scripts/ui/bus_menu.gd")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	clock.minutes = 11.0 * 60.0
	story.truck = "ready"
	story.trailer = "ready"
	story.trailer_hitched = true
	story.jon = "trailer"
	gs.cash = 500
	# the unlock
	gs.map_id = &"long_pond"
	story.set_flag("longpond_unlocked")
	story.on_shop_open()
	check(not story.onota_ready(), "no pike before the chart's done")
	story.set_flag("charted")
	check(not story.onota_ready(), "nor on the same visit")
	story.on_shop_open()
	check(story.onota_ready(), "next time in, Ralph can be asked")
	if part != "ralph":
		story.on_asked_onota()
		check(&"onota_lake" in gs.unlocked_maps and story.goal_open("onota") and not story.onota_ready(), "asked: unlocked, goal open")
	gs.map_id = &"turner_pond"
	check(part == "ralph" or story.truck_route("west") == &"route_turner_onota", "Turner's west road goes to the Pike")
	check(BM.line_of(&"turner_pond", &"onota_lake")[3] == "Pittsfield" and BM.ride_min(&"turner_pond", &"onota_lake") > 200.0, "the bus runs out to Pittsfield")
	gs.map_id = {"route": &"route_turner_onota", "home": &"turner_pond", "ralph": &"long_pond"}.get(part, &"onota_lake")
	story.truck_at = gs.map_id
	story.truck_parked[String(gs.map_id)] = [story.TRUCK_PARK[gs.map_id][0], story.TRUCK_PARK[gs.map_id][1]]
	if part in ["ralph", "wayne"]:
		await _counter(gs, story, part)
		return
	gs.save_game()
	var t0 := Time.get_ticks_msec()
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 12000:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
		if i % 200 == 199:
			print("  ... frame ", i + 1, " ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	print("  loaded in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	await _wait(1.0)
	var t = main.truck
	var p = main.overworld.player
	var map = main.overworld.map
	if t == null:
		print("  map ", gs.map_id, " truck ", story.truck, " at ", story.truck_at, " loaded ", main._loaded, " iso ", main.iso, " model ", main.iso.player_model if main.iso else null)
	check(t != null, "truck on the map")
	if t == null:
		quit(1)
		return
	var gates: Dictionary = story.TRUCK_GATES.get(gs.map_id, {})
	for g in gates:
		check(t.drivable(gates[g][0] * 16.0) and t.on_road(gates[g][0] * 16.0), "the %s road in is drivable" % g)
	var shots := []
	if part == "route":
		check(_reach(t, gates.east[0], gates.west[0]), "the Pike runs end to end")
		t.position = gates.east[0] * 16.0
		check(main._along_route() < 10.0, "the east end is the start")
		shots = [["pike", Vector2(560.5, 24.0)], ["ct_river", Vector2(334, 26)], ["berkshires", Vector2(194, 26)]]
	elif part == "home":
		check(_reach(t, t.position / 16.0, gates.west[0]), "the bait shop reaches the west road")
	else:
		var rs: Array = load("res://scripts/core/ramp_lot.gd").ramps(map)
		check(rs.size() == 1, "one ramp")
		check(t.fits(story.TRUCK_PARK[gs.map_id][0] * 16.0, t.heading), "the truck's parking spot fits")
		check(_reach(t, gates.east[0], story.TRUCK_PARK[gs.map_id][0]), "Lakeway Drive reaches the lot")
		check(_reach(t, gates.east[0], rs[0].pos), "and the ramp")
		check(_reach(t, gates.east[0], Vector2(176, 11)), "and the Dan Casey causeway")
		check(_reach(t, gates.east[0], Vector2(113, 113)), "and the old road's west end")
		check(story.counter(story.GLEN).keeper == "Wayne", "Wayne's behind the counter")
		check(not story.legend_here(), "no legendary here yet")
		var b = main.overworld.boat
		var near := false
		for y in range(-3, 4):
			for x in range(-3, 4):
				var c: Vector2i = map.boat_start + Vector2i(x, y)
				near = near or (Vector2(x, y).length() <= 2.5 and map.is_walkable(c) and not map.is_water(c))
		check(near and b != null, "the rental can be boarded from the dock")
		shots = [["ramp", Vector2(133.5, 198.0)], ["pier", Vector2(125.5, 190.5)], ["shop", Vector2(142, 208)], ["dam", Vector2(206.5, 105.5)],
			["old_road", Vector2(112.5, 113.5)], ["causeway", Vector2(176, 17.5)], ["wayne", Vector2(46.5, 211.5)]]
	for s in shots:
		p.position = s[1] * 16.0
		if main.help.visible:
			main.help.close()
		main.iso.zoom = 9.0
		await _wait(1.6)
		await _shot(s[0])
	print("onota %s: %d failed" % [part, fails])
	quit(1 if fails else 0)


## The shop counter by itself: who's behind it and what you can say.
func _counter(gs, story, part: String) -> void:
	main = load("res://scenes/main/main.tscn").instantiate()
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
	main._open_menu(main.shop)
	await _wait(1.0)
	main.shop.mode = main.shop.WALL
	await _shot(part + "_shop")
	main.shop._make_choices()
	var said: Array = main.shop._choices.map(func(c): return c[0])
	print("  choices: ", said, " ready ", story.onota_ready(), " flags ", story.flags)
	check(("Ask about the mounted pike" in said) == (part == "ralph"), "the pike question is only at Ralph's")
	print("onota %s: %d failed" % [part, fails])
	quit(1 if fails else 0)
