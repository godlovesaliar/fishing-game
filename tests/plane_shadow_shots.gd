extends SceneTree
## The overhead plane: only its shadow (and a sound). Saves the shadow mid-pass in the
## open, sunny, at three times of day.
##   godot -s tests/plane_shadow_shots.gd   (tests/screenshots/plane_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("plane_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 12.0 * 60.0
	clock.weather = &"sunny"
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var lm = main.iso.landmarks
	main.iso.zoom = 9.0
	var cam: Camera3D = main.iso.get_viewport().get_camera_3d()
	for h in [9.0, 12.0, 16.5]:
		clock.minutes = h * 60.0
		lm._plane_t = -1.0
		lm._plane_wait = 0.01
		await _wait(0.3)
		lm._plane_t = lm.PLANE_SECS * 0.47
		await _wait(0.1)
		var shown: bool = lm._plane.visible
		var on_screen := cam.is_position_in_frustum(lm._plane.global_position)
		check(shown and not on_screen, "%.1fh: plane flying, its model off screen" % h)
		await _shot("%02d" % int(h))
	print("plane shadow: %d failed" % fails)
	quit(1 if fails else 0)
