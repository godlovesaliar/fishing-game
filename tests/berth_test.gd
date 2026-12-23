extends SceneTree
## Can you board the boat at Long Pond? The rental at the dock, one a save left out of
## reach, and your own jon and bass boats off the trailer from all down the ramp.

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	root.get_node("WorldClock").minutes = 600.0
	gs.unlocked_maps.append(&"long_pond")
	gs.map_id = &"long_pond"
	gs.cash = 500
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	for i in 900:
		await process_frame
		if main.iso and main.iso.player_model and main.population:
			break
	await create_timer(1.5).timeout
	if main.help.visible:
		main.help.close()
	var p = main.overworld.player
	var b = main.overworld.boat
	for kind in [&"jon", &"canoe"]:
		check(main.rent_boat(kind, 10), "rent the " + kind)
		p.position = Vector2(142.5, 335.5) * 16.0   # on the dock
		check(b._hull_ok(b.position) and p.near_boat(), "%s floats by the dock, in reach" % kind)
		if kind == &"jon":
			main.iso.zoom = 8.0
			await create_timer(3.0).timeout
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/berth.png")
		p._board()
		check(p.in_boat, "aboard")
		for i in 240:
			b.drive_tank(1.0 / 60.0, Vector2(0, -1))
		if b.position.distance_to(Vector2(142.5, 336.5) * 16.0) < 32.0:
			for i in 240:
				b.drive_tank(1.0 / 60.0, Vector2(0, 1))
		check(b.position.distance_to(Vector2(142.5, 336.5) * 16.0) > 32.0, "and it drives off")
		p.in_boat = false
		p.state = p.State.WALK
	# a save made with the rental stuck out at the old spot
	gs.saved_spot = {"map": "long_pond", "x": 146.5 * 16, "y": 334.5 * 16, "boat": [139.5 * 16, 329.5 * 16, 0.0, false, "canoe"], "rental": true, "in_boat": false}
	main._restore_spot()
	check(main._boardable(b.position), "an old save's stranded boat comes back to the dock")
	# off the trailer
	gs.rental = &""
	story.trailer = "ready"
	story.truck = "ready"
	story.truck_at = &"long_pond"
	story.trailer_map = &"long_pond"
	story.trailer_hitched = false
	story.trailer_heading = 0.0
	var ramp: Dictionary = RampLot.ramps(main.overworld.map).filter(func(r): return not r.old)[0]
	for hull in [&"jon", &"bass"]:
		var tried := 0
		for y in [331.5, 332.5, 333.5]:
			for i in 40:
				story.jon = "trailer"
				story.hull = hull
				story.trailer_spot = Vector2(149.0 - i * 0.2, y)
				if not main._trailer_wet():
					continue
				b.position = Vector2(-4000, -4000)
				main._launch_boat()
				if story.jon != "water":
					continue
				tried += 1
				if not main._boardable(b.position) or not b._hull_ok(b.position):
					check(false, "%s: tongue %s, boat %s is out of reach" % [hull, story.trailer_spot, b.position / 16.0])
		check(tried > 0, "%s launched from %d places" % [hull, tried])
	print("berth: %d failed" % fails)
	quit(1 if fails else 0)
