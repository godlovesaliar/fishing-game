extends SceneTree
## Launching your own jon boat off Turner's sand pit beach, with the canoe still on the
## pond: drive down off the road, back it in, launch, use either boat, winch it back on.
##   godot -s tests/beach_launch_test.gd   (screenshots: tests/screenshots/beach_*.png)

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/beach_" + n + ".png"))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	gs.map_id = &"turner_pond"
	root.get_node("WorldClock").minutes = 10.0 * 60.0
	story.flags["canoe_found"] = true
	story.canoe_spot = Vector2(74.5, 189.5) * 16.0
	story.canoe_ashore = true
	story.truck = "ready"
	story.truck_at = gs.map_id
	story.truck_parked["turner_pond"] = [Vector2(92.6, 201.4), -2.5]
	story.trailer = "ready"
	story.trailer_hitched = true
	story.trailer_heading = 2.5
	story.jon = "trailer"
	story.barrel = "canoe"
	gs.cash = 500
	gs.save_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 900:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(2.0)
	var p = main.overworld.player
	var t = main.truck
	var b = main.overworld.boat
	check(t != null and b.kind == &"canoe", "truck and canoe at Turner")
	# off the road past the church and down the slope by hand
	p.locked = true
	p.get_in()
	for way in [Vector2(89.4, 200.2), Vector2(88.0, 197.5), Vector2(87.1, 195.8), Vector2(85.5, 193.3), Vector2(83.4, 191.2), Vector2(80.0, 189.1)]:
		for i in 900:
			var to: Vector2 = way * 16.0 - t.position
			if to.length() < 10.0:
				break
			t.drive(1.0 / 60.0, 0.5, clampf(angle_difference(t.heading, to.angle()) * 3.0, -1.0, 1.0))
	print("    at ", t.position / 16.0)
	check(t.position.distance_to(Vector2(80.0, 189.1) * 16.0) < 20.0, "drove the trailer from the road to the beach")
	# anywhere along the sand will do: back it in at two places, a bit crooked
	for y in [193.5, 187.2, 185.0]:
		t.position = Vector2(79.0, y) * 16.0
		t.heading = 0.0
		t.trailer_heading = 0.15
		t.speed = 0.0
		for i in 1500:
			var want := clampf(angle_difference(t.trailer_heading, 0.0) * 2.0 + (t.trailer_axle().y / 16.0 - y) * 0.35, -0.7, 0.7)
			var bend := angle_difference(t.trailer_heading, t.heading)
			t.drive(1.0 / 60.0, -1.0, clampf((bend + want) * 3.0, -1.0, 1.0))
			if t.map.water_over(t.trailer_axle()) >= 0.2:
				break
		print("    truck wheels ", t.water_depth(t.position, t.heading), " axle ", t.trailer_axle() / 16.0, " depth ", t.map.water_over(t.trailer_axle()), " bend ", angle_difference(t.trailer_heading, t.heading), " jack ", t.jackknifed)
		check(t.map.water_over(t.trailer_axle()) >= story.LAUNCH_DEPTH, "backed in at %.1f" % y)
	t.speed = 0.0
	await _wait(0.4)
	print("    axle ", t.trailer_axle() / 16.0, " wet ", t.past_shore(t.trailer_axle()), " truck ", t.position / 16.0)
	check(main._trailer_wet(), "backed in far enough")
	p.get_out()
	main.iso.zoom = 8.0
	await _wait(1.0)
	await _shot("1_backed")
	print("    prompt ", main._trailer_near(p.position / 16.0))
	main._haul_do("launch")
	await _wait(0.8)
	check(story.jon == "water" and b.kind == &"jon", "launched")
	check(main._boardable(b.position), "can climb in")
	print("    boat ", b.position / 16.0, " player ", p.position / 16.0, " spare ", main._spare_boat())
	check(main._spare_boat().get("kind") == &"canoe" and story.canoe_ashore, "canoe still lies on the beach")
	await _shot("2_launched")
	p.position = Vector2(74.5, 188.8) * 16.0
	await _wait(0.6)
	check(b.kind == &"canoe" and p.near_beached(), "walk to the canoe: it's the one you use")
	await _shot("3_canoe")
	var d: Dictionary = JSON.parse_string(JSON.stringify(story.to_dict()))
	story.from_dict(d)
	check(story.jon == "water" and story.jon_spot.distance_to(Vector2(69, 185) * 16.0) < 64.0 and story.canoe_spot.distance_to(Vector2(74.5, 189.5) * 16.0) < 2.0, "the save keeps both")
	p.position = t.door_spot()
	await _wait(0.6)
	check(b.kind == &"jon", "back by the trailer: the jon boat")
	check(main._load_boat(true), "can be winched back on")
	main._load_boat(false)
	await _wait(0.4)
	check(story.jon == "trailer" and b.kind == &"canoe" and b.ashore and b.position.distance_to(Vector2(74.5, 189.5) * 16.0) < 2.0, "on the trailer, canoe where it was")
	p.position = Vector2(85, 190) * 16.0
	main.iso.zoom = 14.0
	await _wait(1.0)
	await _shot("4_beach")
	print("fails: ", fails)
	quit(fails)
