extends SceneTree
## The bobber rig and the other fish through a bite and a fight: the bobber floats, goes
## under on the take, then rides the tight line; free fish keep swimming and many bolt.
##   godot -s tests/bobber_fight_test.gd             (also saves tests/screenshots/bobber_*.png)
##   godot --headless -s tests/bobber_fight_test.gd  (checks only)

const DT := 1.0 / 60.0
var fails := 0
var uw
var main


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = 12.0 * 60.0
	main.help.close()
	main.set_view_3d(true)
	main.set_look(1)
	gs.tackle[&"nightcrawlers"] = 5
	gs.equipped_lure = &"nightcrawlers"
	uw = main.underwater
	var out: Vector2 = main.overworld.player.position + Vector2(40, -200)
	# the cast with the most fish along it
	var best := 0
	var most := -1
	for tries in 12:
		_cast(out, tries)
		if uw.fish.size() > most:
			most = uw.fish.size()
			best = tries
		uw._end({"result": "cancel"})
		await _frames(2)
	_cast(out, best)
	uw.set_process(false)   # stepped by hand from here
	check(uw.fish.size() >= 3, "fish along the cast (%d)" % uw.fish.size())
	for f in uw.fish:
		f.cooldown = 99.0   # nobody bites until told to
	for i in 60:
		uw._process(DT)
		await process_frame
	var b: Vector2 = uw.bobber_draw_pos()
	check(absf(b.y - uw.SURF_Y) < 3.0 and uw.bobber_axis().y < -0.95, "the bobber floats upright at the surface")
	await _shot("float")

	var f = uw.fish[0]
	f.position = uw.bait_pos
	f.lateral_m = 0.0
	f.state = f.State.BITE
	uw.on_bite(f)
	for i in 30:
		uw._process(DT)
		await process_frame
	b = uw.bobber_draw_pos()
	check(b.y > uw.SURF_Y + 8.0, "the take pulls it under (%.1f px down)" % (b.y - uw.SURF_Y))
	check(b.distance_to(uw.bait_pos) <= uw.bobber_drop + 0.5, "it stays on its piece of line")
	await _shot("bite")

	uw._start_fight()
	var hooked_at: float = uw.fight.distance_m
	var start := {}
	var moved := {}
	for o in uw.fish:
		start[o] = o.position
		moved[o] = 0.0
	var off_line := 0.0
	var drift := 0.0
	var biggest_step := 0.0
	var spooked := {}
	var last: Vector2 = uw.bobber_draw_pos()
	for i in 480:
		uw.fight.stamina = 1.0
		uw.fight.slack_t = 0.0
		uw.fight.high_t = 0.0
		uw.fight.distance_m = clampf(uw.fight.distance_m, hooked_at - 5.0, hooked_at + 3.0)
		var was := {}
		for o in uw.fish:
			was[o] = o.position
		uw._process(DT)
		await process_frame
		if uw.phase != uw.Phase.FIGHT:
			break
		for o in uw.fish:
			moved[o] += o.position.distance_to(was[o])
			if o.state == o.State.SPOOKED:
				spooked[o] = true
		b = uw.bobber_draw_pos()
		if i < 20:
			biggest_step = maxf(biggest_step, b.distance_to(last))
		last = b
		if i > 20:
			var hook: Vector2 = uw.lure_pos
			var tip: Vector2 = uw._line_tip()
			off_line = maxf(off_line, absf((b - hook).cross((tip - hook).normalized())))
			if hook.distance_to(tip) > uw.bobber_drop + 10.0:
				drift = maxf(drift, absf(b.distance_to(hook) - uw.bobber_drop))
		if i in [40, 150, 300]:
			await _shot("fight_%d" % i)
	check(uw.phase == uw.Phase.FIGHT, "the fight ran its full eight seconds")
	check(off_line < 0.1 and drift < 0.1, "the bobber rides the tight line, a fixed way up from the hook (%.2f, %.2f)" % [off_line, drift])
	check(biggest_step < 12.0, "it slides there without jumping (%.1f px)" % biggest_step)
	var still := 0
	for o in uw.fish:
		if o != uw.hooked and moved[o] < 5.0:
			still += 1
	check(still == 0, "every other fish keeps swimming (%d stuck)" % still)
	check(spooked.size() > 0, "%d of %d other fish spooked" % [spooked.size(), uw.fish.size() - 1])
	for o in uw.fish:
		if uw.depth_at_x(o.position.x) < 0.3:
			check(false, "no fish ran up the bank")

	# a missed bite: the bobber pops back up and the worm swings back under it
	uw._end({"result": "cancel"})
	await _frames(2)
	_cast(out, best)
	uw.set_process(false)
	for o in uw.fish:
		o.cooldown = 99.0
	f = uw.fish[0]
	uw.on_bite(f)
	for i in 20:
		uw._process(DT)
	uw.bite_window = 0.0
	uw.lure = uw.lure.duplicate()
	uw.lure.is_live_bait = false   # (so it can't be stolen)
	uw._process(DT)
	for o in uw.fish:
		o.cooldown = 99.0
	for i in 150:
		uw._process(DT)
	b = uw.bobber_draw_pos()
	check(uw.phase == uw.Phase.RETRIEVE and absf(b.y - uw.SURF_Y) < 3.0, "after a missed bite it pops back up")
	check(absf(uw.bait_pos.x - uw.bobber_pos.x) < 2.0, "and the worm hangs under it again")
	uw._end({"result": "cancel"})

	for id in [&"texas_worm", &"stick_worm", &"crayfish", &"shiners"]:
		gs.tackle[id] = 5
		gs.equipped_lure = id
		await _frames(2)
		_cast(out, best)
		for i in 70:
			for o in uw.fish:
				o.cooldown = 99.0
			await process_frame
		await _shot(String(id))
		uw._end({"result": "cancel"})
	print("FAILED: %d" % fails if fails else "all good")
	quit(1 if fails else 0)


func _cast(out: Vector2, n: int) -> void:
	main._on_cast_landed(out, out + Vector2(-120, -60).rotated(n * 0.4), true)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(shot: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var dir := ProjectSettings.globalize_path("res://tests/screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := root.get_texture().get_image()
	img.save_png(dir.path_join("bobber_%s.png" % shot))
	# and a close look at the rig
	var k := img.get_width() / 480.0
	var at: Vector2 = (uw.bobber_draw_pos() if uw.lure.uses_bobber else uw.lure_pos) - Vector2(uw.cam_x, 0)
	var r := Rect2i(Vector2i((at - Vector2(45, 25)) * k), Vector2i(Vector2(90, 50) * k))
	var near := img.get_region(r.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	near.resize(near.get_width() * 4, near.get_height() * 4, Image.INTERPOLATE_NEAREST)
	near.save_png(dir.path_join("bobber_%s_near.png" % shot))
