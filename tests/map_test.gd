extends SceneTree
## The paper map: exploring paints the sheet in, pins and pencil only go on painted
## ground, the sheet saves and loads, and the map opens and closes in the game.
##   godot --headless -s tests/map_test.gd          (logic)
##   godot -s tests/map_test.gd -- --shots          (also saves tests/screenshots/map_*.png)

var shots_dir := "res://tests/screenshots"
var failures := 0
var shots := OS.get_cmdline_user_args().has("--shots")


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		failures += 1
		print("  FAIL ", what)


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	if not shots:
		return
	await _f(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("map_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(10)
	for m in [main.help, main.tackle, main.shop]:
		if m.visible:
			m.close()
	await _f(3)
	var ex = main.explore
	var p = main.overworld.player
	print("Paper map")
	ex.reset()
	var start: Vector2 = p.position / 16.0
	check(not ex.can_mark(start), "a fresh sheet is all print: nothing to mark yet")
	ex.update(p.position, false, 0.0)
	check(ex.can_mark(start), "standing somewhere paints it in")
	check(not ex.can_mark(start + Vector2(ex.REVEAL_FOOT + 2, 0)), "but only so far around you on foot")
	var f0: float = ex.explored_fraction()
	ex.update(p.position + Vector2(20, 0) * 16.0, true, 0.0)
	check(ex.explored_fraction() > f0, "moving on paints in more")
	check(ex.can_mark(start + Vector2(20 + ex.REVEAL_BOAT - 3, 0)), "you see further from a boat")

	# pins
	check(ex.add_pin(&"fish", start + Vector2(1, 1), "bass by the reeds") == 0, "pin goes in on painted ground")
	check(ex.add_pin(&"bait", Vector2(2, 2)) == -1, "no pin on ground you haven't seen")
	check(ex.pin_at(start + Vector2(1.3, 1.2), 1.0) == 0, "finds the pin near the cursor")
	ex.set_pin_kind(0, &"spot")
	ex.set_pin_note(0, "  stumps  ")
	check(ex.pins[0].kind == &"spot" and ex.pins[0].note == "stumps", "pin kind and note change")
	ex.add_pin(&"camp", start)
	ex.remove_pin(1)
	check(ex.pins.size() == 1, "pin comes out")

	# pencil
	check(ex.begin_stroke(start), "pencil starts on painted ground")
	for i in 10:
		ex.extend_stroke(start + Vector2(i * 0.5, 0.3 * i))
	ex.end_stroke()
	check(ex.strokes.size() == 1 and ex.strokes[0].size() >= 5, "pencil line drawn")
	check(not ex.begin_stroke(Vector2(1, 1)), "pencil won't start on unseen ground")
	ex.end_stroke()
	check(ex.erase_at(start + Vector2(2, 1.2), 0.6), "rubber takes out part of the line")
	check(ex.strokes.size() >= 1, "rest of the line stays")

	# save and load
	ex.save_state()
	var saved: Dictionary = ex.to_dict()
	var ex2 = load("res://scripts/map/explore_map.gd").new()
	ex2.setup(ex.map_id, main.overworld.map)
	check(ex2.load_state(), "sheet loads back")
	check(ex2.pins.size() == 1 and ex2.pins[0].note == "stumps", "pins come back with notes")
	check(ex2.strokes.size() == ex.strokes.size(), "pencil comes back")
	check(absf(ex2.explored_fraction() - ex.explored_fraction()) < 0.001, "explored ground comes back")
	check(saved.has("mask") and saved.version == 1, "save format")
	check(ex.save_path().begins_with("user://test_"), "tests use their own map file")

	# the map in the game
	main._open_menu(main.map_menu)
	await _f(5)
	check(main.map_menu.visible and main.mode == main.Mode.MENU, "map opens as a menu")
	var mm = main.map_menu
	var before: float = mm.zoom
	mm.zoom_by(2.0, mm.VIEW.size * 0.5)
	check(mm.zoom > before, "zooms in")
	mm.zoom_by(0.01, mm.VIEW.size * 0.5)
	check(is_equal_approx(mm.zoom, mm.fit_zoom()), "zooms out no further than the whole sheet")
	var t := Vector2(30, 40)
	check(mm.to_tile(mm.to_view(t)).distance_to(t) < 0.001, "view and tile coordinates agree")
	# pins from the card: open on painted ground, pick a kind
	mm.center_on_player()
	mm.zoom_by(3.0, mm.VIEW.size * 0.5)
	mm.cursor = mm.to_view(start + Vector2(-2, -2))
	mm._primary(mm.to_tile(mm.cursor))
	await _f(2)
	check(mm._card != null, "pin card opens on painted ground")
	await _shot("card")
	mm._choose_kind(&"bait")
	await _f(3)
	check(ex.pins.size() == 2 and ex.pins[1].kind == &"bait", "card puts the pin in")
	mm.cursor = mm.to_view(Vector2(1, 1))
	mm._primary(Vector2(1, 1))
	check(mm._card == null and mm._warn_t > 0.0, "unseen ground: no card, a warning instead")
	await _shot("near")
	mm.zoom_by(0.01, mm.VIEW.size * 0.5)
	await _shot("whole")
	mm.close()
	await _f(3)
	check(not mm.visible and main.mode == main.Mode.OVERWORLD, "map folds away")

	if shots:
		# a well-walked sheet: paint in a long loop round the pond
		ex.reset()
		var m = main.overworld.map
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for k in 60:
			var a := TAU * k / 60.0
			ex.reveal(Vector2(m.width * 0.5 + cos(a) * m.width * 0.3, m.height * 0.55 + sin(a) * m.height * 0.32), 12.0)
		for k in 25:
			ex.reveal(start + Vector2(rng.randf_range(-25, 25), rng.randf_range(-25, 25)), 9.0)
		ex.texture.update(ex.mask)
		for k in ex.PIN_KINDS.size():
			ex.add_pin(ex.PIN_KINDS[k], start + Vector2(-10 + k * 4, 6 + (k % 2) * 3), "")
		main._open_menu(main.map_menu)
		await _f(5)
		mm.zoom_by(0.01, mm.VIEW.size * 0.5)
		await _shot("explored_whole")
		mm.center_on_player()
		mm.zoom_by(4.0, mm.VIEW.size * 0.5)
		mm.cursor = mm.to_view(ex.pins[0].pos)
		await _shot("explored_near")
		mm.close()

	ex.reset()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ex.save_path()))
	print("map test: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
