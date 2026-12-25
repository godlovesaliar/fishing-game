extends SceneTree
## Clearing a path: fell trees, dig the stumps out with the shovel, and the truck fits
## through where it couldn't. A strip stays open after a save and reload, and in every season.
##   godot -s tests/stump_test.gd   (screenshots: tests/screenshots/stump_*.png)

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/stump_" + n + ".png"))


func _press_square(p) -> void:
	await physics_frame
	Input.action_press("interact")
	p._interact()


func _open_main() -> Node:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.help.close()
	return main


## A 2 x 6 block of woods with a tree on every tile.
func _woods(map, trees) -> Vector2i:
	for y in range(4, map.height - 4):
		for x in range(6, map.width - 10):
			var ok := true
			for dy in 2:
				for dx in 6:
					var t := Vector2i(x + dx, y + dy)
					ok = ok and map.char_at(t) == "T" and trees.standing_on(t)
			if ok:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _truck(map):
	var t = load("res://scripts/overworld/truck.gd").new()
	t.map = map
	return t


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var hb = root.get_node("HomeBase")
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	var main = await _open_main()
	var map = main.overworld.map
	var p = main.overworld.player
	var at := _woods(map, main.iso.trees)
	check(at.x > 0, "found a stand of woods (%s)" % at)
	if at.x < 0:
		quit(1)
		return
	var row := (Vector2(at) + Vector2(3.0, 1.0)) * 16.0   # the middle of the strip
	var truck = _truck(map)
	var strip := func() -> bool: return range(9).all(func(i): return truck.fits((Vector2(at) + Vector2(1.0 + i * 0.5, 1.0)) * 16.0, 0.0))
	check(not strip.call(), "the truck can't get through the woods")
	hb.has_axe = true
	var spots: Array = []
	for dy in 2:
		for dx in 6:
			var c := Vector2(at) + Vector2(dx + 0.5, dy + 0.5)
			var tp: Vector2 = main.iso.trees.nearest_tree(c, 0.4)
			spots.append(tp)
			hb.chop(tp)
	hb.dropped.clear()
	check(hb.felled.size() == 12, "cut 12 trees")
	check(not strip.call(), "the stumps still block it")
	p.position = (spots[3] + Vector2(0, 0.4)) * 16.0
	await _shot("before")
	check(hb.nearest(spots[3]).get("kind", "") != "stump", "no digging without the shovel")
	gs.gear[&"shovel"] = 1
	check(hb.nearest(spots[3]).get("kind", "") == "stump", "the shovel offers Dig up stump")
	for i in 3:
		await process_frame
	var labels: Array = main.overworld.prompts().map(func(x): return x[1])
	check(labels.has("Hold: Dig up stump"), "and the prompt shows (%s)" % [labels])
	while p.busy_t > 0.0:   # (still putting the axe away)
		await process_frame
	await _press_square(p)
	var secs := 0.0
	while hb.cleared.is_empty() and secs < 15.0:
		await create_timer(0.1).timeout
		secs += 0.1
	Input.action_release("interact")
	check(not hb.cleared.is_empty(), "holding Square digs it out (%.1f s)" % secs)
	print("       ", main.iso.player_model.state, " clip")
	await _shot("dig")
	await create_timer(1.5).timeout
	for s in spots:
		hb.dig_stump(s)
	check(hb.felled.all(func(f): return f.size() == 3), "all the stumps are out")
	check(range(9).all(func(i): return truck.fits((Vector2(at) + Vector2(1.0 + i * 0.5, 1.0)) * 16.0, 0.0)), "the truck fits all along the strip")
	check(not truck.fits(row + Vector2(0, -40), 0.0), "but not in the woods beside it")
	truck.position = (Vector2(at) + Vector2(1.0, 1.0)) * 16.0
	for i in 60 * 8:
		if truck.position.x < (at.x + 4.5) * 16.0:
			truck.drive(1.0 / 60.0, 1.0, 0.0)
	check(truck.position.x >= (at.x + 4.5) * 16.0, "and drives down it")
	truck.towing = true
	check(truck._trailer_fits((Vector2(at) + Vector2(5.0, 1.0)) * 16.0, 0.0, 0.0, true), "with the trailer on too")
	check(is_equal_approx(map.walk_mult_at(row), 1.0), "easy walking (and pushing the cart)")
	p.position = (spots[3] + Vector2(0, 0.4)) * 16.0
	await _shot("after")

	# save, throw it all away, load
	gs.save_game()
	main.queue_free()
	await process_frame
	for season in [0, 1, 2, 3]:
		hb.from_dict({})
		clock.season_override = season
		gs.load_game()
		main = await _open_main()
		var t2 = _truck(main.overworld.map)
		var trees = main.iso.trees
		var open := true
		var bare := true
		for i in 9:
			open = open and t2.fits((Vector2(at) + Vector2(1.0 + i * 0.5, 1.0)) * 16.0, 0.0)
		for c in hb.cleared:
			bare = bare and not trees.standing_on(Vector2i(int(c[0]), int(c[1])))
		await process_frame
		for mm in trees.get_children():
			if mm is MultiMeshInstance3D:
				for i in mm.multimesh.instance_count:
					var x: Transform3D = mm.multimesh.get_instance_transform(i)
					if x.basis.x.length_squared() > 0.0 and main.overworld.map.cleared.has(Vector2i(floori(x.origin.x), floori(x.origin.z))):
						bare = false
		check(open and bare, "reloaded in season %d: still open, nothing growing on it" % clock.season)
		t2.free()
		main.queue_free()
		await process_frame
	truck.free()
	print("%d failed" % fails)
	quit(1 if fails else 0)
