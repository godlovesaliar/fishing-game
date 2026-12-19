extends SceneTree
## A whole cast from the overhead view into the fishing view: the view changes while the
## lure is in the air, it lands and the retrieve starts, Cancel works mid-air, and the
## FPS counter switches with F3 and from the pause card.
##   godot --headless --fixed-fps 60 -s tests/side_cast_test.gd

var fails := 0
var main


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	fails += 0 if ok else 1


func _run() -> void:
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.help.close()
	await _frames(20)
	var gs = root.get_node("GameState")
	gs.equipped_rod = &"medium_spinning"
	var uw = main.underwater
	var took := await _throw()
	check(uw.phase == uw.Phase.CAST, "the side view opens with the lure in the air (%.2f s after the button)" % (took / 60.0))
	check(main.slice.active, "and it is the 3D slice")
	var top := 1e9
	var air := 0
	while uw.phase == uw.Phase.CAST and air < 200:
		top = minf(top, uw.lure_pos.y)
		await process_frame
		air += 1
	check(uw.phase == uw.Phase.RETRIEVE, "it lands and the retrieve starts (%.2f s later)" % (air / 60.0))
	check(top < uw.SURF_Y - 20.0, "it flew over the water (%.0f px up)" % (uw.SURF_Y - top))
	check(absf(uw.lure_pos.x - uw.land_x) < 1.0, "and came down where the cast was aimed")
	uw._end({"result": "cancel"})
	await _frames(30)
	await _throw()
	await _frames(4)
	await _press("cancel")
	check(not uw.visible, "Cancel mid-air goes back to the pond")
	# the counter
	var set_ = root.get_node("Settings")
	var was: bool = set_.show_fps
	var e := InputEventKey.new()
	e.physical_keycode = KEY_F3
	e.keycode = KEY_F3
	e.pressed = true
	root.push_input(e)
	await _frames(60)
	check(set_.show_fps != was, "F3 switches the FPS counter")
	var label: Label = null
	for n in root.find_children("*", "Label", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("fps_counter.gd"):
			label = n
	check(label != null and label.visible == set_.show_fps and (label.text.contains("fps") or not set_.show_fps), "and it shows: %s" % (label.text.replace("\n", " | ") if label else ""))
	main.help.page = "main"
	check(main.help._rows().any(func(r): return r[0] == "FPS counter"), "it's on the pause card")
	set_.show_fps = was
	set_.save_settings()
	print("side cast test: " + ("all ok" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails else 0)


## Casts east off the west bank; returns the frames from letting go to the side view.
func _throw() -> int:
	var p = main.overworld.player
	p.position = Vector2(120, 2568)
	p.locked = false
	p._start_aim()
	p.aim_dir = Vector2.RIGHT
	await _frames(30)
	p.aim_dir = Vector2.RIGHT
	p.power = 0.35
	while p.cast_distance(p.power) < 80.0:
		p.power += 0.02
	p._release_cast()
	var n := 0
	while not main.underwater.visible and n < 200:
		await process_frame
		n += 1
	return n


func _press(action: String) -> void:
	Input.action_press(action)
	await _frames(2)
	Input.action_release(action)
	await _frames(2)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
