extends SceneTree
## Junk on the pond bottom: a cast over it can snag it, steady reeling drags it home,
## landing it counts toward cleaning the lake, and it is gone from later casts.
##   godot -s tests/junk_test.gd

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
	var gs = root.get_node("GameState")
	gs.junk_cleaned.clear()
	gs.equipped_lure = &"texas_worm"
	var map = main.overworld.map
	var spot: Dictionary = {}
	for sp in map.spots:
		if String(sp.kind) == "wjunk_tire":
			spot = sp
			break
	check(not spot.is_empty(), "the layout has a tire on the bottom")
	var at: Vector2 = (spot.pos as Vector2) * 16.0
	# stand on the water a few tiles off and cast past it
	var from := at + Vector2(-5, 0.0) * 16.0
	var to := at + Vector2(3, 0.0) * 16.0
	var uw = main.underwater
	main._on_cast_landed(from, to, true)
	await process_frame
	check(uw.junk.size() >= 1, "the tire lies along the cast (%d pieces)" % uw.junk.size())
	var j: Dictionary = uw.junk[0]
	uw.lure_pos = Vector2(float(j.x), uw.bottom_y(float(j.x)) - 1.0)
	uw._check_junk()
	check(uw.phase == uw.Phase.SNAGGED and not uw.snag_junk.is_empty(), "dragging the bottom over it snags it")
	var result := {}
	uw.finished.connect(func(r): result.merge(r), CONNECT_ONE_SHOT)
	for i in 4000:
		if not result.is_empty() or uw.snag_junk.is_empty():
			break
		uw._reel_junk(1.0 / 60.0, 0.4)
	check(String(result.get("result", "")) == "junk", "steady reeling lands it (%s)" % result.get("result", "nothing"))
	check(String(result.get("message", "")) == "Junk Cleared (1/15)", "says how much is cleared (%s)" % result.get("message", ""))
	check(gs.junk_cleaned.has(String(j.id)), "it counts toward cleaning the lake")
	main._on_cast_landed(from, to, true)
	await process_frame
	var still := false
	for k in uw.junk:
		if String(k.id) == String(j.id):
			still = true
	check(not still, "a later cast over the same spot finds it gone")
	uw._end({"result": "cancel"})
	print("junk test: %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(fails)
