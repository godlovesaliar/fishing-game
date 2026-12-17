extends SceneTree
## Cast timing: wind-up speed, the swing, and when the lure leaves the rod.
##   godot -s tests/cast_timing_shots.gd   (prints a timeline, saves shots to tests/screenshots/)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.minutes = 12.0 * 60.0
	await _frames(5)
	main.help.close()
	clock.paused = true
	var ow = main.overworld
	var p = ow.player
	var a = main.iso.player_model
	p.position = LakeMap.tile_center(ow.map.player_start)
	main.iso.zoom = 4.0
	await _frames(30)
	p._start_aim()
	Input.action_press("cast")
	var t0 := Time.get_ticks_msec()
	var shot := 0
	var hold_frames := int(OS.get_environment("HOLD_FRAMES")) if OS.get_environment("HOLD_FRAMES") != "" else 40
	var spawned := false
	for i in 240:
		if i == hold_frames:
			Input.action_release("cast")
		await process_frame
		var ms := int((i + 1) * 1000.0 / 30.0)
		var line := "%5d ms  player=%s  anim=%s %.2f  waiting=%s  flight_t=%.2f" % [ms, p.State.keys()[p.state], a.state,
			a.anim.current_animation_position, p.flight_waiting(), p._flight_t]
		if i % 3 == 0 or (p.state == p.State.FLIGHT and not p.flight_waiting() and not spawned):
			print(line)
		if p.state == p.State.FLIGHT and not p.flight_waiting() and not spawned:
			spawned = true
			await _shot("cast_%d_lure_leaves" % shot); shot += 1
		if i == hold_frames - 1:
			await _shot("cast_%d_ready" % shot); shot += 1
		if spawned and p.state == p.State.FLIGHT and p._flight_t > 0.3 and shot == 2:
			await _shot("cast_%d_midflight" % shot); shot += 1
		if p.state != p.State.FLIGHT and p.state != p.State.AIM:
			print(line, "  (landed)")
			break
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
