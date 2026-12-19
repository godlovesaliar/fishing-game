extends SceneTree
## What the fishing view costs: how long a cast takes to build, and frame times with the
## painterly filter on and off, beside the overhead view. Nothing else should be running.
##   godot -s tests/slice_perf.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	root.get_node("WorldClock").set_weather(&"sunny")
	main.help.close()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var pl = main.overworld.player
	for spot in [[Vector2(120, 2568), Vector2(90, 0)], [Vector2(280, 3096), Vector2(64, 48)], [Vector2(1240, 2152), Vector2(-64, -48)]]:
		pl.position = spot[0]
		await _measure(main, "overhead", false)
		for k in 2:
			var t := Time.get_ticks_usec()
			main._on_cast_landed(spot[0], spot[0] + spot[1], false)
			print("%s cast %d builds in %.1f ms" % [spot[0], k, (Time.get_ticks_usec() - t) / 1000.0])
			if k == 0:
				main.underwater._end({"result": "cancel"})
				await create_timer(0.4).timeout
		await _measure(main, "fishing", true)
		main.underwater._end({"result": "cancel"})
	quit()


func _measure(main, what: String, both: bool) -> void:
	for look in ([1, 0] if both else [1]):
		main.set_look(look)
		await create_timer(1.2).timeout
		var n := 0
		var gpu := 0.0
		var worst := 0.0
		var t0 := Time.get_ticks_usec()
		var last := t0
		while Time.get_ticks_usec() - t0 < 2000000:
			await process_frame
			var now := Time.get_ticks_usec()
			worst = maxf(worst, (now - last) / 1000.0)
			last = now
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			n += 1
		print("  %s, %s: %.0f fps, worst frame %.1f ms, GPU %.2f ms, %d draw calls, %dk tris" % [what, main.LOOK_NAMES[look], n / 2.0, worst, gpu / n,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	main.set_look(1)
