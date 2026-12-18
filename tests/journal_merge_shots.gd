extends SceneTree
## The journal on Circle: one book with Goals / Rumors / Tips / Finds / Fish log in story
## mode (the Fish log alone in Free Fish), and no Journal or Fish log rows in the pause menu.
##   godot -s tests/journal_merge_shots.gd      (saves to tests/screenshots/journal_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("journal_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _press(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await process_frame
	await process_frame
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await process_frame


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var fl = root.get_node("FishLog")
	gs.new_game()
	gs.reset_progress()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.met_keeper = true
	fl.record_catch(&"largemouth", 2.4, 15.0, "Nightcrawlers")
	var j = main.journal
	check(main.fish_log == j, "the fish log and the journal are one book")
	check(j.tabs() == ["Goals", "Rumors", "Tips", "Finds", "Fish log"], "story tabs: %s" % [j.tabs()])
	# Circle on foot opens it
	await _wait(1.0)
	print("  mode %s, state %s, grace %.2f" % [main.mode, main.overworld.player.state, main._grace])
	await _press("cancel")
	await _wait(1.2)
	check(j.visible, "Circle on foot opens the journal")
	await _shot("1_goals")
	j.turn(4)
	await _wait(0.6)
	await _shot("2_fish_log")
	check(j._picked != "" or j._root.find_children("*", "Button", true, false).size() > 0, "the fish log tab lists the pond's fish")
	j.close()
	await _wait(0.6)
	check(not j.visible, "and closes")
	# the pause menu
	main._open_menu(main.help)
	await _wait(0.6)
	var labels: Array = main.help._rows().map(func(o): return o[0])
	if not labels.is_empty():
		check(not "Journal" in labels and not "Fish log" in labels, "no Journal / Fish log on the pause menu (%s)" % [labels])
	await _shot("3_pause")
	main.help.close()
	await _wait(0.4)
	# Free Fish: the fish log alone
	gs.free_fish = true
	check(j.tabs() == ["Fish log"], "Free Fish: just the fish log (%s)" % [j.tabs()])
	main._open_menu(j)
	await _wait(1.2)
	await _shot("4_free_fish")
	j.close()
	gs.free_fish = false
	print("journal merge: %d failed" % fails)
	quit(1 if fails else 0)
