extends SceneTree
## Stepping out of the canoe onto the twin islands and getting back in; a canoe left off
## the island when the game reloads with you on shore comes back to the dock.
##   godot -s tests/canoe_strand_test.gd

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.met_keeper = true
	story.set_flag("canoe_found")
	var p = main.overworld.player
	var b = main.overworld.boat
	var m = main.overworld.map
	# every water tile next to the twin islands' landing, from all sides: step off, get back in
	var land := Vector2(96.4, 121.8)
	var tried := 0
	var stuck := 0
	for dy in range(-5, 6):
		for dx in range(-5, 6):
			var t := Vector2i(int(land.x) + dx, int(land.y) + dy)
			if not m.is_water(t) or m.depth_at_tile(t) < b.draft_m:
				continue
			b.ashore = false
			b.carried = false
			b.position = Vector2(t) * 16.0 + Vector2(8, 8)
			p._board()
			p._leave_boat()
			if p.in_boat:
				p.in_boat = false
				p.state = 0
				continue   # too far from shore to step off here
			tried += 1
			if not p.near_boat():
				stuck += 1
				print("    stuck: boat at %s, stood at %s, %.1f px" % [t, p.position / 16.0, p.position.distance_to(b.position)])
	check(tried > 0 and stuck == 0, "step off at the twin islands and you can always climb back in (%d spots, %d stuck)" % [tried, stuck])
	# the reload: canoe left off the island, you back at the shop
	b.position = Vector2(95.5, 123.5) * 16.0
	var off_isle := LakeMap.to_tile(b.position)
	b.ashore = false
	p.position = Vector2(72.0, 150.5) * 16.0
	main._rescue_canoe()
	await _wait(0.2)
	var back: bool = b.position.distance_to(LakeMap.tile_center(m.boat_start)) < 1.0
	check(back and not b.ashore, "a canoe you can't walk to comes back to the dock (%s -> %s)" % [off_isle, LakeMap.to_tile(b.position)])
	# one you can walk to stays put (at the dock now)
	var keep: Vector2 = b.position
	main._rescue_canoe()
	print("  (boat start %s)" % [m.boat_start])
	check(b.position == keep, "a canoe you can get to stays where it is")
	# camped on the island, canoe on the far shore: it comes round to the island
	p.position = Vector2(96.4, 121.8) * 16.0
	b.position = LakeMap.tile_center(m.boat_start)
	main._rescue_canoe()
	check(b.position.distance_to(p.position) < 16.0 * 6.0 and not b.ashore, "camped on the island: the canoe comes round to you (%.1f tiles)" % (b.position.distance_to(p.position) / 16.0))
	print("canoe strand: %d failed" % fails)
	quit(1 if fails else 0)
