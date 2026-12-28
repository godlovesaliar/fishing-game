extends SceneTree
## Square by the truck and trailer: a tap by the truck only ever gets in, the boat goes on
## and off the trailer held, and you can always climb back into a boat you got out of.
##   godot --headless -s tests/square_test.gd

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _square(secs: float, action := "interact") -> void:
	Input.action_press(action)
	await _wait(secs)
	Input.action_release(action)
	await _wait(0.3)


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.show_title = false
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
	story.truck_parked["turner_pond"] = [Vector2(76.0, 187.2), 0.0]
	story.trailer = "ready"
	story.trailer_hitched = true
	story.jon = "trailer"
	gs.save_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 900:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var p = main.overworld.player
	var t = main.truck
	p.get_in()
	for i in 1500:
		t.drive(1.0 / 60.0, -1.0, 0.0)
		if t.map.water_over(t.trailer_axle()) >= 0.2:
			break
	t.speed = 0.0
	await _wait(0.4)
	check(main._trailer_wet() and story.jon == "trailer", "backed in with the boat on")
	p.get_out()
	await _wait(0.3)
	print("    prompts ", main.overworld.prompts())
	await _square(0.1)
	check(p.driving and story.jon == "trailer", "a tap by the truck gets in, the boat stays on")
	p.get_out()
	await _wait(0.3)
	await _square(0.8)
	check(not p.driving and story.jon == "trailer", "holding Square doesn't launch it")
	await _square(0.1, "haul")
	check(story.jon == "trailer", "nor does a tap of Cross")
	await _square(0.8, "haul")
	check(story.jon == "water", "holding Cross launches it")
	print("    prompts ", main.overworld.prompts())
	await _square(0.8, "haul")
	check(story.jon == "trailer", "holding Cross again winches it back on")
	await _square(0.1)
	check(p.driving and story.jon == "trailer", "then a tap gets in the truck")
	p.get_out()
	await _wait(0.2)
	# the canoe lying on the beach: held to pick up, a tap leaves it
	p.position = Vector2(74.5, 188.6) * 16.0
	t.position = Vector2(95, 196) * 16.0
	story.park_truck(t.position / 16.0, 0.0)
	await _wait(0.3)
	print("    prompts ", main.overworld.prompts())
	await _square(0.1)
	check(p.carrying == "", "a tap by the canoe on the bank leaves it lying")
	await _square(0.8, "haul")
	check(p.carrying == "canoe", "holding Cross picks it up")
	await _square(0.1)
	check(p.carrying == "canoe", "Square leaves it on your shoulders")
	await _square(0.8, "haul")
	check(p.carrying == "", "holding Cross again puts it down")
	# into the canoe and out again, both held
	var c = main.overworld.boat
	c.ashore = false
	for y in range(170, 200):
		c.position = Vector2(66.5, y + 0.5) * 16.0
		var land: Vector2 = p.landing_spot(c.position, p.STEP_OFF)
		if c._hull_ok(c.position, c.heading) and land != Vector2.INF:
			p.position = land
			break
	check(p.near_boat(), "beside the canoe")
	await _square(0.1)
	check(not p.in_boat, "a tap doesn't board")
	await _square(0.6)
	check(p.in_boat, "holding boards")
	await _square(0.1)
	check(p.in_boat, "a tap aboard is the rod")
	await _square(0.6)
	check(not p.in_boat, "holding steps ashore")
	# off any boat on this shore, and back in
	var b = main.overworld.boat
	var m = main.overworld.map
	p.set_physics_process(false)
	main.set_process(false)
	var tried := 0
	var stuck := 0
	for kind in [&"canoe", &"jon", &"bass"]:
		b.setup(kind)
		b.carried = false
		b.ashore = false
		for y in range(1, m.height - 1, 2):
			for x in range(1, m.width - 1):
				b.position = Vector2(x + 0.5, y + 0.5) * 16.0
				if not m.is_water(Vector2i(x, y)) or not b._hull_ok(b.position, b.heading):
					continue
				var at: Vector2 = p.landing_spot(b.position, p.STEP_OFF)
				if at == Vector2.INF:
					continue
				p.position = at
				tried += 1
				stuck += int(not p.near_boat())
	check(tried > 100 and stuck == 0, "wherever you step off you can climb back in (%d spots, %d stuck)" % [tried, stuck])
	print("square: %d failed" % fails)
	quit(1 if fails > 0 else 0)
