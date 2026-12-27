extends SceneTree
## The shopkeeper's menus: the first menu, Ask About..., Rentals and its two submenus.
## LAKE=agawam_mill_pond (or long_pond) for the other shops.
var main


func _initialize() -> void:
	_run()


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _press(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	main.shop._talk_input(ev)


func _shot(what: String) -> void:
	await _wait(0.4)
	print(what, ": ", main.shop._rows().map(func(r): return main.shop._row_text(r[0])))
	root.get_texture().get_image().save_png("res://tests/screenshots/shop_menus_%s.png" % what)


func _open(what: String) -> void:
	main.shop._choice = main.shop._rows().map(func(r): return r[0]).find(what)
	_press("ui_accept")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	root.get_node("WorldClock").minutes = 10.0 * 60.0
	var lake := OS.get_environment("LAKE")
	if lake != "":
		gs.unlocked_maps.append(StringName(lake))
		gs.map_id = StringName(lake)
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	for i in 900:
		await process_frame
		if main.iso and main.iso.player_model and main.overworld and main.population:
			break
	await _wait(2.0)
	if main.help.visible:
		main.help.close()
	story.open_goal("ask_water")
	story.talks = true
	story.met_keeper = true
	gs.cash = 100
	main._open_menu(main.shop)
	await _wait(2.0)
	while not main.shop._lines.is_empty():
		_press("ui_accept")
	await _shot(lake + "_first")
	for m in [main.shop.ASK, main.shop.RENTALS]:
		if not main.shop._has_any(m):
			continue
		_open(m)
		await _shot(lake + "_" + m.left(3))
		if m == main.shop.RENTALS:
			for s in [main.shop.BOATS, main.shop.CAMPSITES]:
				_open(s)
				await _shot(lake + "_" + s)
				_press("cancel")
				print("  ok" if main.shop._rows()[main.shop._choice][0] == s else "  FAIL", " back on ", s)
		_press("cancel")
		print("  ok" if main.shop._sub == "" else "  FAIL", " back at the first menu")
	quit()
