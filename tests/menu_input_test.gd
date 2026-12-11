extends SceneTree
## Pressing Cross on a menu item must not also start a cast once the menu closes
## (eating from the camp menu used to throw a cast on land).
##   godot -s tests/menu_input_test.gd

var _fails: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _btn(b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b
	e.pressed = down
	Input.parse_input_event(e)


func _f(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(10)
	main.help.close()
	await _f(10)
	var p = main.overworld.player
	root.get_node("Camp").food = {&"sandwich": 5}
	for hold in [2, 10, 30]:
		_btn(JOY_BUTTON_TOUCHPAD, true)
		await _f(2)
		_btn(JOY_BUTTON_TOUCHPAD, false)
		await _f(10)
		_expect(p.locked, "player is locked while the camp menu is open")
		var eat = null
		for b in main.camp_menu._buttons():
			if String(b.get_meta("label", b.text)).begins_with("Eat"):
				eat = b
		_expect(eat != null, "camp menu offers food")
		if eat:
			eat.grab_focus()
		await _f(2)
		_btn(JOY_BUTTON_A, true)
		await _f(hold)
		_btn(JOY_BUTTON_A, false)
		await _f(40)
		_expect(not main.camp_menu.visible, "eating closes the menu")
		_expect(p.state == p.State.WALK, "eating (Cross held %d frames) doesn't cast" % hold)
		p.state = p.State.WALK
		await _f(10)
	print("menu input test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok and not what in _fails:
		_fails.append(what)
