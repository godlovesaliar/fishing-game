extends SceneTree
## Resting: the log by the fire (sit, energy, the idles, get up) and the shack's bed.
##   godot -s tests/rest_test.gd   (screenshots: tests/screenshots/rest_*.png)

var fails := 0
var main


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/rest_" + n + ".png"))


## A press of a game button, as the pad would send it.
func _press(action: String, secs := 0.1) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await create_timer(secs if down else 0.1).timeout


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var clock = root.get_node("WorldClock")
	var camp = root.get_node("Camp")
	var gs = root.get_node("GameState")
	var hb = root.get_node("HomeBase")
	root.get_node("Story").talks = false
	gs.show_title = false
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	while main.iso == null or main.camp_menu == null or main.slice == null:
		await process_frame
	await _frames(10)
	main.help.close()
	clock.set_weather(&"sunny")
	clock.minutes = float(OS.get_environment("HOUR") if OS.has_environment("HOUR") else "19.5") * 60.0
	var p = main.overworld.player
	var site := Vector2i(78, 191)
	if OS.get_environment("ONLY") == "bed":
		await _bed(site, hb, camp)
		return
	hb.pile = {"stones": 20, "sticks": 60, "logs": 60}
	hb.pack.stones = 20
	hb.pack.sticks = 10
	check(hb.build_ring_at(Vector2(site) + Vector2(0.5, 0.5), 0.6), "ring built")
	hb.light_fire(site)
	check(hb.fire_lit(), "fire lit")
	await create_timer(1.3).timeout
	var s: Dictionary = hb.log_seats(site)[0]
	p.position = hb.ring_spot(site) * 16.0 - s.face * -0.0 + s.face * 14.0
	await _frames(3)
	check(String(p.world_action.call().get("label", "")) == "Fire", "far side of the fire: Fire")
	p.position = (s.pos - s.face * 0.3) * 16.0
	await _frames(3)
	check(String(p.world_action.call().get("label", "")) == "Rest", "by the log: Rest")
	camp.energy = 20.0
	p.busy_t = 0.0   # (done laying the fire)
	await _press("interact")
	await create_timer(1.0).timeout
	check(p.resting, "sitting down")
	var e: float = camp.energy
	await create_timer(2.0).timeout
	print("  energy a second: %.3f" % ((camp.energy - e) / 2.0))
	check(camp.energy > e + 0.3, "energy comes back")
	await _shot("sit")
	if not p.resting:
		quit(1)
		return
	var r = main.iso._rest
	main.iso.zoom = 6.6
	main.iso.yaw = PI * 0.8
	await _frames(4)
	main.iso.zoom = 3.4
	await create_timer(1.5).timeout
	for k in ["", "line", "mallow", "whittle"]:
		r.start(k)
		r._wait = 9.0
		await create_timer(2.6).timeout
		await _shot("idle_" + k)
		if k == "mallow":
			r._t = 13.5
			await create_timer(0.3).timeout
			await _shot("idle_mallow_brown")
			r._t = 16.9
			await create_timer(0.3).timeout
			await _shot("idle_mallow_eat")
	# D-pad: this one, just sitting, the next one, just sitting...
	r.start("line")
	await create_timer(1.0).timeout
	var seen := []
	for i in 6:
		await _press("pick_next")
		await create_timer(0.8).timeout
		seen.append(r.doing)
	check(seen == ["", "mallow", "", "whittle", "", "line"], "the D-pad goes through them: %s" % [seen])
	await _press("pick_next")
	await create_timer(9.0).timeout
	check(r.doing == "", "and just sits till asked")
	# the zoom is yours while you sit
	var z: float = main.iso.camera.size
	main.iso.zoom += 3.0
	await create_timer(1.0).timeout
	main.iso.zoom += 2.0
	await create_timer(1.0).timeout
	check(absf(main.iso.camera.size - z - 5.0) < 0.6, "zooms out while sitting (%.1f to %.1f)" % [z, main.iso.camera.size])
	await _shot("zoomed_out")
	# cooking from the log, and still sitting after
	gs.gear[&"cook_kit"] = 1
	gs.creel.append({"species": "bluegill", "length": 7.0, "weight": 0.4})
	await _press("interact")
	check(main.cook_menu.visible, "Square cooks from the log")
	await create_timer(1.0).timeout
	await _shot("cooking")
	var cooked: int = camp.cooked.size()
	main.cook_menu._sel = "fish:%d" % (gs.creel.size() - 1)
	main.cook_menu._do(false)
	await create_timer(3.5).timeout
	check(camp.cooked.size() == cooked + 1, "a fish cooked")
	await _press("cancel")
	await create_timer(0.6).timeout
	check(not main.cook_menu.visible and p.resting, "still sitting after")
	await _shot("after_cooking")
	await _press("pack")
	check(main.pack_menu.visible, "the pack still opens")
	await _press("cancel")
	await create_timer(0.6).timeout
	check(p.resting, "still sitting after the pack")
	await _press("move_down", 0.3)
	check(not p.resting and main.mode == main.Mode.OVERWORLD, "walking off gets up")
	await create_timer(0.8).timeout
	check(not r._stick.visible and not r._knife.visible and r.doing == "", "hands empty again")
	await _shot("up")
	await _bed(site, hb, camp)


## The shack's bed: hold Square to sit on it and rest, tap for the sleep list.
func _bed(site: Vector2i, hb, camp) -> void:
	camp.energy = minf(camp.energy, 40.0)
	camp.pitch(site + Vector2i(4, 0))
	hb.make_home(site + Vector2i(4, 0))
	hb.home_level = 2
	hb._move_in()
	main._go_inside()
	await create_timer(0.5).timeout
	var h = main.home_in
	h._pos = h._free_near(h.place_of(hb.room.pieces[0]) * Vector3(0.7, 0, 0.1))
	await _frames(4)
	check(h.prompts().any(func(q): return String(q[1]) == "Rest"), "bed offers rest")
	await _press("interact", 0.5)
	check(h.doing == h.SITTING, "hold: sitting on the bed")
	var e: float = camp.energy
	await create_timer(2.0).timeout
	check(camp.energy > e + 0.3, "energy comes back on the bed")
	await _shot("bed")
	await _press("move_down", 0.3)
	check(h.doing == h.WALKING, "up again")
	h._pos = h._free_near(h.place_of(hb.room.pieces[0]) * Vector3(0.7, 0, 0.1))
	await _frames(4)
	await _press("interact")
	check(main.mode == main.Mode.MENU, "tap: the sleep list")
	print("%d failed" % fails)
	quit(1 if fails else 0)
