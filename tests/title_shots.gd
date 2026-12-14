extends SceneTree
## Screenshots and a walk through the main menu: every page, D-pad moves (skipping
## the coming-soon rows), Back, an option change, and Continue handing over to play.
##   godot -s tests/title_shots.gd      (saves to tests/screenshots/title_*.png)

var shots_dir := "res://tests/screenshots"
var _fails: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await _f(15)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("title_" + n + ".png")))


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
	var gs = root.get_node("GameState")
	gs.show_title = true
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(30)
	var t = main.title
	_expect(t != null and t.visible, "the main menu is up at start")
	_expect(main.overworld.player.locked, "the angler is locked behind the menu")
	await _shot("main")
	_expect(_focused() == "I'm goin' fishin'", "first row has focus (%s)" % _focused())
	await _press("ui_down")
	_expect(_focused() == "Free Fish", "down goes to Free Fish")
	await _press("ui_down")
	_expect(_focused() == "Create an Angler", "down skips the coming-soon row (%s)" % _focused())
	await _press("ui_up")
	await _press("ui_up")
	await _press("ui_up")
	_expect(_focused() == "Exit", "up from the top wraps to Exit (%s)" % _focused())
	t.has_save = true
	t.save_summary = "Day 3  ·  $120"
	t.show_page("fishin")
	await _shot("fishin")
	t.show_page("confirm_new")
	await _shot("confirm")
	t.show_page("main")
	t.show_page("free")
	await _shot("free")
	await _press("ui_cancel")
	_expect(t.page == "main", "Back returns to the main list")
	t.show_page("options")
	await _f(3)
	var v0: float = root.get_node("Settings").volume
	await _press("ui_left")
	_expect(root.get_node("Settings").volume < v0, "Left turns the volume down")
	await _press("ui_right")
	await _shot("options")
	t.show_page("main")
	t.show_page("extras")
	await _shot("extras")
	t.show_page("credits")
	await _shot("credits")
	t.show_page("main")
	t.show_page("fishin")
	await _f(3)
	_expect(_focused() == "Continue", "Continue has focus on the fishin' page")
	await _press("ui_accept")
	await _f(80)
	_expect(main.title == null, "Continue closes the menu")
	_expect(not main.overworld.player.locked, "the angler can move again")
	_expect(main.mode == main.Mode.OVERWORLD, "back to play")
	await _shot("after")
	main._open_menu(main.help)
	await _shot("pause")
	print("title test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)
