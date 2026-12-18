extends SceneTree
## Select (Create) on a pad: a tap opens the map, a hold opens the camp menu, for pads
## with no touchpad. The touchpad and the keyboard's M and K still work as before.
##   godot -s tests/select_hold_test.gd
##   add "-- shots" (with a window) to save the prompts and controls card

var _fails: Array = []
var main


func _initialize() -> void:
	_run.call_deferred()


func _send(e: InputEvent, down: bool) -> void:
	e.pressed = down
	Input.parse_input_event(e)


func _pad(b: int) -> InputEvent:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b
	return e


func _key(k: int) -> InputEvent:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _press(make: Callable, code: int, secs: float) -> void:
	_send(make.call(code), true)
	await _wait(secs)
	_send(make.call(code), false)
	await _wait(0.3)


func _close(m) -> void:
	m.close()
	await _wait(0.6)


func _run() -> void:
	root.get_node("Story").auto_intro = false
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	for m in [main.help, main.map_menu]:
		if m.visible:
			await _close(m)
	if main.title:
		print("  (title is up)")

	await _press(_pad, JOY_BUTTON_BACK, 0.1)
	_expect(main.map_menu.visible and not main.camp_menu.visible, "tapping Select opens the map")
	await _press(_pad, JOY_BUTTON_BACK, 0.8)
	_expect(not main.map_menu.visible and not main.camp_menu.visible, "Select closes the map, and holding on opens nothing")
	await _wait(0.5)

	await _press(_pad, JOY_BUTTON_BACK, 0.8)
	_expect(main.camp_menu.visible and not main.map_menu.visible, "holding Select opens the camp menu, and letting go adds no map")
	var labels: Array = main.camp_menu._buttons().map(func(b): return String(b.get_meta("label", b.text)))
	print("  camp menu: ", labels)
	await _close(main.camp_menu)

	await _press(_pad, JOY_BUTTON_TOUCHPAD, 0.1)
	_expect(main.camp_menu.visible, "the touchpad still opens the camp menu")
	await _close(main.camp_menu)

	_send(_pad(JOY_BUTTON_BACK), true)
	await _wait(0.1)
	await _press(_pad, JOY_BUTTON_START, 0.1)
	_expect(main.help.visible, "another menu can open while Select is down")
	await _close(main.help)
	_send(_pad(JOY_BUTTON_BACK), false)
	await _wait(0.3)
	_expect(not main.map_menu.visible and not main.camp_menu.visible, "and Select is forgotten after it")

	if "shots" in OS.get_cmdline_user_args():
		main.hud._idle = 1000.0
		await _wait(1.0)
		await _shot("select_prompts")
		main._open_menu(main.help)
		await _wait(0.5)
		main.help._turn("controls")
		await _wait(0.5)
		await _shot("select_controls")
		await _close(main.help)

	_send(_key(KEY_M), true)
	await _wait(0.1)
	_expect(main.map_menu.visible, "M opens the map without waiting for the key to come up")
	_send(_key(KEY_M), false)
	await _close(main.map_menu)
	await _press(_key, KEY_K, 0.1)
	_expect(main.camp_menu.visible, "K opens the camp menu")

	print("select hold test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://tests/screenshots/%s.png" % shot_name)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails.append(what)
