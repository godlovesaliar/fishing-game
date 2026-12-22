extends SceneTree
## Long Pond: the unlock, the Route 18 drive, the ramp lot's gates, and the ramps and roads.
##   godot -s tests/longpond_test.gd      PART=lake (default), gates, route or home

var fails := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/longpond_" + n + ".png"))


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
			for k in 5:   # (fine steps, so a thin gate counts)
				ok = ok and t.drivable((Vector2(c).lerp(Vector2(n), k / 4.0) + Vector2(0.5, 0.5)) * 16.0)
			if ok:
				q.append(n)
	return false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var part := OS.get_environment("PART")
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	var RL = load("res://scripts/core/ramp_lot.gd")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	clock.minutes = 10.0 * 60.0
	story.truck = "ready"
	story.trailer = "ready"
	story.trailer_hitched = true
	story.jon = "trailer"
	gs.cash = 500
	gs.unlocked_maps.append(&"agawam_mill_pond")
	# the unlock
	gs.map_id = &"agawam_mill_pond"
	check(not story.long_pond_ready(), "nothing about Long Pond before the herring run")
	story.set_flag("herring_run")
	check(not story.long_pond_ready() and story.bass_for_sale(), "after it, the bass boat goes up for sale")
	story.look("bass_boat")
	check(story.long_pond_ready(), "seen it: Harry can be asked")
	story.on_asked_long_pond()
	check(&"long_pond" in gs.unlocked_maps and story.goal_open("longpond") and not story.long_pond_ready(), "asked: unlocked, goal open")
	gs.map_id = &"turner_pond"
	check(story.truck_route("north") == &"route_turner_longpond", "Turner's north road goes to Route 18")
	gs.map_id = &"route_turner_longpond" if part == "route" else &"turner_pond" if part == "home" else &"long_pond"
	check(story.truck_route("south") == {"route": &"turner_pond", "home": &""}.get(part, &"route_turner_longpond"), "the south road")
	story.truck_at = gs.map_id
	if story.TRUCK_PARK.has(gs.map_id):
		story.truck_parked[String(gs.map_id)] = [story.TRUCK_PARK[gs.map_id][0], story.TRUCK_PARK[gs.map_id][1]]
	gs.save_game()
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 4000:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(1.0)
	var t = main.truck
	var p = main.overworld.player
	var map = main.overworld.map
	check(t != null, "truck on the map")
	if t == null:
		quit(1)
		return
	var gates: Dictionary = story.TRUCK_GATES.get(gs.map_id, {})
	for g in gates:
		check(t.drivable(gates[g][0] * 16.0) and t.on_road(gates[g][0] * 16.0), "the %s road in is drivable" % g)
	if part == "route":
		check(_reach(t, gates.south[0], gates.north[0]), "Route 18 runs end to end")
		t.position = gates.south[0] * 16.0
		check(main._along_route() < 10.0, "the south end is the start")
		p.position = Vector2(43, 388) * 16.0
	elif part == "home":
		check(_reach(t, t.position / 16.0, gates.north[0]), "the bait shop reaches the north road")
	else:
		var gate: Vector2 = RL.gate(map)
		var rs: Array = RL.ramps(map)
		check(rs.size() == 2 and rs[1].old and not rs[0].old, "two ramps, one forgotten")
		var inside := gate + Vector2(-4, 0)
		check(t.fits(story.TRUCK_PARK[gs.map_id][0] * 16.0, t.heading), "the truck's parking spot fits")
		if part == "gates":
			clock.minutes = 21.0 * 60.0
			check(story.lot_shut(), "shut at 9 PM")
			check(not _reach(t, gates.south[0], inside), "can't drive in")
			check(not _reach(t, inside, gates.south[0]), "or out")
			check(_reach(t, gates.south[0], rs[1].pos), "the old ramp's still open")
			story.fines.clear()
			story.ticket = false
			t.position = inside * 16.0
			story.park_truck(inside, 0.0)
			story.parked_min = story._abs_min()
			p.position = (gate + Vector2(3, 3)) * 16.0
			await _wait(0.6)
			check(story.ticket and story.fine_here() == int(story.FINE.lot), "locked in: a ticket")
			main.iso.zoom = 5.0
			await _wait(1.5)
			await _shot("gates_shut")
			clock.minutes = 9.0 * 60.0
			await _wait(2.5)
			check(_reach(t, inside, gates.south[0]), "open again in the morning")
			await _shot("gates_open")
		else:
			check(_reach(t, gates.south[0], inside), "Route 18 reaches the lot")
			check(_reach(t, gates.south[0], rs[0].pos), "and the ramp")
			check(_reach(t, gates.south[0], rs[1].pos), "and the old ramp")
			check(RL.verdict(map, rs[1].pos, 0.0, Vector2.INF) == "", "no tickets at the old ramp")
			var b = main.overworld.boat
			check(b._on_rock(Vector2(17.62, 162.38)) and not b._on_rock(Vector2(91.43, 299.05)), "the big rock stops a boat, Acre Rock doesn't")
			check(story.counter(story.GLEN).keeper == "Ralph", "Ralph's behind the counter")
			p.position = rs[1].pos * 16.0
			await _wait(0.6)
			check(story.flag("old_ramp"), "getting near the old ramp finds it")
			for s in [["old_ramp", rs[1].pos], ["big_rock", Vector2(20, 165)], ["clams", Vector2(92.5, 239.5)], ["docks", Vector2(101.5, 239.5)]]:
				p.position = s[1] * 16.0
				main.iso.zoom = 5.0
				await _wait(1.6)
				await _shot(s[0])
	if part in ["route", "home"]:
		await _wait(1.0)
		await _shot(part)
	print("longpond %s: %d failed" % [part, fails])
	quit(1 if fails else 0)
