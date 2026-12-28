extends SceneTree
## The underwater view at many casts all over a lake, from shore and by boat, picked by what
## they cross: pictures to look through, and how long each took to build.
##   godot --resolution 1280x720 -s tests/deep_tour.gd -- <prefix> [first] [last]
## and with "push" for [first]: a bass swum slowly through weeds, frame by frame ("hover" in
## the prefix: hanging in them and twitching; "still" too: not twitching).

const WANT := ["shore", "v", "l", "q", "x", "o", "g", "deep", "shore", "shore", "v", "l", "shore", "island"]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pre: String = args[0]
	root.get_node("GameState").new_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	if main.help.visible:
		main.help.close()
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	var map = main.overworld.map
	var uw = main.underwater
	if args.size() > 1 and args[1] == "push":
		await _push(main, map, uw, pre)
		quit(0)
		return
	var from := int(args[1]) if args.size() > 1 else 0
	var to := int(args[2]) if args.size() > 2 else WANT.size()
	for n in range(from, mini(to, WANT.size())):
		var c := _pick(map, WANT[n], n)
		if c.is_empty():
			print("%d %s: nowhere" % [n, WANT[n]])
			continue
		main.overworld.player.position = c.at * 16.0
		await create_timer(0.3).timeout
		var t := Time.get_ticks_usec()
		main._on_cast_landed(c.at * 16.0, (c.at + c.dir * c.far) * 16.0, c.boat)
		print("%d %s at %s toward %s, %.0f tiles, boat %s: %.0f ms, %.0f px wide" % [n, WANT[n], c.at, c.dir.snapped(Vector2(0.01, 0.01)), c.far, c.boat, (Time.get_ticks_usec() - t) / 1000.0, uw.world_w])
		await create_timer(1.6).timeout
		uw.set_process(false)
		await create_timer(0.3).timeout
		await _shot("%s_%02d" % [pre, n])
		uw.set_process(true)
		uw._end({"result": "cancel"})
	quit(0)


func _pick(map, want: String, n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 100 + n
	for tries in 60000:
		var p := Vector2(rng.randf_range(2, map.width - 2), rng.randf_range(2, map.height - 2))
		var t := Vector2i(floori(p.x), floori(p.y))
		var d := Vector2.from_angle(rng.randf() * TAU)
		var far := rng.randf_range(4.0, 9.0)
		var wet: bool = map.is_water(t)
		var clear := 0
		for k in range(1, int(far) + 1):
			var q: Vector2 = p + d * k
			clear += 1 if map.is_water(Vector2i(floori(q.x), floori(q.y))) else 0
		if clear < int(far):
			continue
		if want == "shore":
			if not wet and map.char_at(t) in [".", ",", "p"]:
				return {"at": p, "dir": d, "far": far, "boat": false}
		elif wet and map.depth_at(p * 16.0) > 0.7:
			if want == "deep":
				if map.char_at(t) == "3":
					return {"at": p, "dir": d, "far": far, "boat": true}
			elif want == "island":
				var back := Vector2(d.y, -d.x) * (1.0 if d.x < 0.0 else -1.0)
				var b := p + d * 3.0 + back * 2.0
				if not map.is_water(Vector2i(floori(b.x), floori(b.y))) :
					return {"at": p, "dir": d, "far": far, "boat": true}
			else:
				var hits := 0
				for k in range(1, 6):
					var q: Vector2 = p + d * k
					hits += 1 if map.char_at(Vector2i(floori(q.x), floori(q.y))) == want else 0
				if hits >= (4 if want in ["v", "l"] else 2):
					return {"at": p, "dir": d, "far": far, "boat": true}
	return {}


func _push(main, map, uw, pre: String) -> void:
	for n in range(1, 40):
		var c := _pick(map, "v", n)
		main.overworld.player.position = c.at * 16.0
		main._on_cast_landed(c.at * 16.0, (c.at + c.dir * c.far) * 16.0, true)
		if uw.fish.any(func(g): return g.length_in > 9.0):
			break
		uw._end({"result": "cancel"})
		await process_frame
	await create_timer(2.0).timeout
	uw.set_process(false)
	var f = uw.fish.filter(func(g): return g.length_in > 9.0)[0]
	print("a %.0f inch %s" % [f.length_in, f.species.resource_path.get_file()])
	var x0: float = uw.cam_x + 90.0
	main.set_look(3)
	Engine.max_fps = 60
	Engine.time_scale = 1.0 if pre.contains("hover") else 0.0   # (the water holds still: all that moves is what the fish does)
	print("fish crosses x %.0f to %.0f, camera %.0f" % [x0, x0 + 90.0, uw.cam_x])
	var grabs: Array[Image] = []
	for k in 60:
		f.lateral_m = 0.0
		var x := x0 + k * 1.5
		if pre.contains("hover"):   # (a fish hanging in the weeds, never quite still)
			x = x0 + (k / 6) * 9.0 + (k % 2) * (0.0 if pre.contains("still") else 1.0)
		f.position = Vector2(x, 70.0 + (uw.bottom_y(x) - 70.0) * 0.5)
		await RenderingServer.frame_post_draw
		grabs.append(root.get_texture().get_image())
	for k in grabs.size():
		grabs[k].save_png(ProjectSettings.globalize_path("res://tests/screenshots/%s_push_%02d.png" % [pre, k]))


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/%s.png" % n))
