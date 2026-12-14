extends SceneTree
## Turner Pond's east side: the deer trail, its hidden point, the duck blind, the inlet
## riffle (minnow traps fill faster there) and the emergent mats.
##   godot -s tests/east_side_test.gd

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var map = main.overworld.map
	var kinds := {}
	for sp in map.spots:
		kinds[String(sp.kind)] = sp
	for k in ["deer_point", "duck_blind", "riffle", "mats"]:
		check(kinds.has(k), "layout has a %s spot" % k)
	var deer_line = null
	for ln in map.lines:
		if ln.kind == "deer":
			deer_line = ln
	check(deer_line != null, "layout has the deer trail")
	if deer_line != null:
		var end: Vector2 = deer_line.points[-1]
		check(end.distance_to(kinds.deer_point.pos) < 3.0, "deer trail ends at the hidden point")
		var walk := true
		for p: Vector2 in deer_line.points:
			walk = walk and map.is_walkable(Vector2i(floori(p.x), floori(p.y)))
		check(walk, "deer trail is on land the whole way")
	var camp = root.get_node("Camp")
	var r: Vector2 = kinds.riffle.pos
	check(camp.trap_mult(Vector2i(floori(r.x), floori(r.y))) > 1.5, "a trap at the riffle fills faster")
	check(is_equal_approx(camp.trap_mult(Vector2i(60, 180)), 1.0), "a trap elsewhere fills at the normal rate")
	var deer := 0
	var found := [main]
	while not found.is_empty():
		var n: Node = found.pop_back()
		if n.get_class() == "Node3D" and n.has_meta("tail"):
			deer += 1
		found.append_array(n.get_children())
	check(deer >= 2, "deer live along the trail (%d)" % deer)
	# the shed antler at the hidden point: walk over it and you pick it up
	var gs = root.get_node("GameState")
	gs.finds.clear()
	var toasts := []
	main.overworld.toast.connect(func(t): toasts.append(t))
	var antler = null
	found = [main]
	while not found.is_empty():
		var n2: Node = found.pop_back()
		if n2.has_meta("find"):
			antler = n2
		found.append_array(n2.get_children())
	check(antler != null, "the shed antler lies at the hidden point")
	if antler != null:
		main.overworld.player.position = Vector2(antler.position.x, antler.position.z) * 16.0
		await process_frame
		await process_frame
		check(gs.finds.has("antler"), "walking over it picks it up")
		check(toasts.size() > 0 and String(toasts[-1]).begins_with("An antler from a 10 point buck"), "and says Booker's line")
	print("east side test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails else 0)
