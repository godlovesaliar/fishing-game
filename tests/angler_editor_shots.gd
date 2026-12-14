extends SceneTree
## Create an Angler, from the main menu: opens, D-pad moves, Left / Right change a
## row, Square changes its colour, Triangle rolls a random angler, Done saves, and
## the menu comes back. Saves screenshots on the way.
##   godot -s tests/angler_editor_shots.gd      (saves to tests/screenshots/editor_*.png)

var shots_dir := "res://tests/screenshots"
var _fails: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await _f(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("editor_" + n + ".png")))


func _press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _f(2)
	var u := InputEventAction.new()
	u.action = action
	u.pressed = false
	Input.parse_input_event(u)
	await _f(2)


func _focused() -> String:
	var f = root.gui_get_focus_owner()
	return String(f.get_meta("label", "")) if f else ""


func _expect(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var look_script = load("res://scripts/iso/angler_look.gd")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(look_script.TEST_PATH))
	var gs = root.get_node("GameState")
	gs.show_title = true
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(30)
	var t = main.title
	for i in 2:
		await _press("ui_down")
	_expect(_focused() == "Create an Angler", "Create an Angler is on the menu (%s)" % _focused())
	await _press("ui_accept")
	await _f(10)
	var ed = main.ui_root.get_node_or_null("AnglerEditor")
	_expect(ed != null, "the editor opens")
	_expect(not t.visible, "the menu hides behind it")
	_expect(_focused() == "Body", "Body has focus first (%s)" % _focused())
	await _shot("open")
	await _press("ui_down")
	await _press("ui_down")
	await _press("ui_down")
	_expect(_focused() == "Hair", "down to Hair (%s)" % _focused())
	var before: String = ed.look.hair
	await _press("ui_right")
	_expect(ed.look.hair != before, "Right changes the hair (%s -> %s)" % [before, ed.look.hair])
	await _press("ui_right")
	var c0: String = ed.look.hair_color
	await _press("interact")
	_expect(ed.look.hair_color != c0, "Square changes the hair colour (%s -> %s)" % [c0, ed.look.hair_color])
	await _shot("hair")
	for i in 3:
		await _press("ui_down")
	_expect(_focused() == "Shirt", "down to Shirt (%s)" % _focused())
	await _press("ui_left")
	_expect(ed.look.top == "Tee", "Left from Flannel is the T-shirt (%s)" % ed.look.top)
	await _press("interact")
	await _shot("shirt")
	await _press("ui_up")
	await _press("ui_up")
	await _press("ui_up")
	await _press("ui_up")
	await _press("ui_up")
	await _press("ui_up")
	_expect(_focused() == "Body", "up to Body (%s)" % _focused())
	await _press("ui_right")
	_expect(ed.look.body == "f", "Right makes the body female")
	await _press("ui_down")
	await _press("ui_right")
	_expect(ed.look.build == "heavy", "and the build heavy (%s)" % ed.look.build)
	await _shot("female")
	await _press("tackle")
	await _shot("random")
	var rolled: Dictionary = ed.look.duplicate()
	# Done: down to the last row and press it
	for i in 12:
		await _press("ui_down")
		if _focused() == "Done":
			break
	_expect(_focused() == "Done", "Done at the bottom (%s)" % _focused())
	await _press("ui_accept")
	await _f(30)
	_expect(main.ui_root.get_node_or_null("AnglerEditor") == null, "Done closes the editor")
	_expect(t.visible, "the menu is back")
	_expect(_focused() == "Create an Angler", "focus back on Create an Angler (%s)" % _focused())
	var saved: Dictionary = look_script.current()
	_expect(saved.hair == rolled.hair and saved.top == rolled.top and saved.body == rolled.body, "the look was saved")
	var worn := 0
	for a in get_nodes_in_group("angler"):
		if a.model and a.model.look.top == rolled.top and a.model.look.hair == rolled.hair:
			worn += 1
	_expect(worn > 0 and worn == get_nodes_in_group("angler").size(), "every angler in the game wears it (%d)" % worn)
	await _shot("back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(look_script.TEST_PATH))
	print("FAILED: %d" % _fails.size() if not _fails.is_empty() else "ALL OK")
	quit(1 if not _fails.is_empty() else 0)
