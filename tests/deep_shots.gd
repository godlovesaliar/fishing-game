extends SceneTree
## The underwater test spot (west shore by Turner's bait shop) at Booker's 2K: pictures at a
## few hours, then frame times uncapped. Run it with nothing else on the GPU:
##   godot --resolution 2560x1440 -s tests/deep_shots.gd -- <name prefix> [perf|shots|bounce]
## "bounce": the lure hopped along the bottom, for the silt it raises.
## A prefix with "plain" in it shows the old look, with "clean" the cleaned-up pond.

const SPOT := Vector2(62.5, 149.5)
const DIR := Vector2(-0.924, -0.383)

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pre: String = args[0] if args.size() > 0 else "deep"
	var part: String = args[1] if args.size() > 1 else ""
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var gs = root.get_node("GameState")
	gs.new_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	if main.help.visible:
		main.help.close()
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	var pl = main.overworld.player
	pl.position = SPOT * 16.0
	await create_timer(0.5).timeout
	var uw = main.underwater
	var hb = root.get_node("HomeBase")
	if pre.contains("plain"):
		load("res://scripts/iso/slice_deep.gd").on = false
	if pre.contains("clean"):      # the pond once the story's cleanup has healed it
		hb.apply_water(main.overworld.map_data)
		hb.health = 1.0
		hb.apply_water(main.overworld.map_data)
	var t := Time.get_ticks_usec()
	main._on_cast_landed(pl.position, pl.position + DIR * 5.0 * 16.0, false)
	print("look %s, cast builds in %.0f ms" % [main.LOOK_NAMES[main.look], (Time.get_ticks_usec() - t) / 1000.0])
	for k in 3:   # (the cost of a cast once everything has been loaded)
		uw._end({"result": "cancel"})
		await create_timer(0.3).timeout
		t = Time.get_ticks_usec()
		main._on_cast_landed(pl.position, pl.position + DIR * 5.0 * 16.0, false)
		print("  cast again: %.0f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	uw.rng.seed = 5
	for f in uw.fish:
		f.hunger = 0.0
	await create_timer(2.2).timeout
	uw.set_process(false)   # (holds the cast still: no bite can end it before the measuring does)
	await create_timer(0.6).timeout
	if part == "bounce":
		var x: float = uw.lure_pos.x + 50.0
		var t0 := Time.get_ticks_msec()
		for hop in 6:
			uw.lure_pos = Vector2(x + hop * 9.0, uw.bottom_y(x + hop * 9.0) - 30.0)
			await create_timer(0.25).timeout
			uw.lure_pos.y = uw.bottom_y(uw.lure_pos.x) - 3.0
			await create_timer(0.25).timeout
			var up: int = main.slice.deep._silt.filter(func(q): return q.visible and q.emitting).size()
			print("  hop %d at %.1f s: %d clouds still going" % [hop + 1, (Time.get_ticks_msec() - t0) / 1000.0, up])
			await _shot("%s_bounce_%d" % [pre, hop + 1])
		quit(0)
		return
	if part != "perf":
		for h in [11.0, 18.5, 23.0]:
			clock.minutes = h * 60.0
			await create_timer(0.7).timeout
			await _shot("%s_%02d" % [pre, int(h)])
		clock.minutes = 11.0 * 60.0
	if part != "shots":
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		for rep in 3:
			var n := 0
			var gpu := 0.0
			var t0 := Time.get_ticks_usec()
			while Time.get_ticks_usec() - t0 < 4000000:
				await process_frame
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
				n += 1
			print("  %.0f fps, GPU %.2f ms, %d draws, %dk tris, %s" % [n / 4.0, gpu / n, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000, root.size])
	if not uw.visible:
		print("  (the cast ended early)")
	quit(0)


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/%s.png" % n))
