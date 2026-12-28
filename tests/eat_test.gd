extends SceneTree
## Eating from the pack: the watch and the creel's worth in it, food in hand walking and by
## the fire, hands wanted for something else, and that it all adds up.
##   godot --fixed-fps 30 -s tests/eat_test.gd   (screenshots: tests/screenshots/eating_*.png)

var fails := 0
var main


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/eating_" + n + ".png"))
	RenderingServer.render_loop_enabled = false


func _tap(a: String) -> void:
	await process_frame   # (pressed before the frame runs, as real ones are)
	Input.action_press(a)
	await process_frame
	await process_frame
	Input.action_release(a)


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
	# (only the frames that are saved get drawn: needs --fixed-fps)
	RenderingServer.render_loop_enabled = false
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	if main.get_script() == null or not "iso" in main:
		print("FAIL main didn't load")
		quit(1)
		return
	while main.iso == null or main.camp_menu == null or main.slice == null:
		await process_frame
	await _wait(0.4)
	main.help.close()
	clock.set_weather(&"sunny")
	clock.minutes = 14.0 * 60.0
	var p = main.overworld.player
	var site := Vector2i(78, 191)
	hb.pile = {"stones": 20, "sticks": 60, "logs": 60}
	hb.pack.stones = 20
	hb.pack.sticks = 10
	hb.build_ring_at(Vector2(site) + Vector2(0.5, 0.5), 0.6)
	hb.light_fire(site)
	await _wait(1.3)
	camp.energy = 40.0
	camp.fullness = 50.0
	camp.food = {&"coffee": 1, &"sandwich": 2, &"cooked_fish": 1}
	camp.cooked = [{"species": "largemouth", "weight": 1.5}]
	gs.creel.append({"species": "bluegill", "length": 7.0, "weight": 0.4})
	gs.creel.append({"species": "largemouth", "length": 15.0, "weight": 2.0})
	p.position = Vector2(site) * 16.0 + Vector2(40, 24)
	p.busy_t = 0.0
	main.iso.player_model.cancel_sleep()   # (done laying the fire)
	# the pack
	main._open_menu(main.pack_menu)
	main.pack_menu._sel = "fish"
	main.pack_menu._update()
	await _wait(0.9)
	await _shot("pack_creel")
	main.pack_menu._sel = "food:coffee"
	main.pack_menu._update()
	await _wait(0.4)
	await _shot("pack_coffee")
	main.pack_menu._press()
	check(not main.pack_menu.visible and main.mode == main.Mode.OVERWORLD, "drinking closes the pack")
	check(camp.is_holding() and not camp.food.has(&"coffee"), "coffee in hand")
	main.iso.zoom = 4.0
	main.iso.yaw = PI * 0.8
	var e: float = camp.energy
	await _wait(1.0)
	Input.action_press("move_left")
	await _wait(1.1)
	check(p.velocity.length() > 5.0 if "velocity" in p else true, "walking")
	await _shot("walk_sip")
	await _wait(1.2)
	await _shot("walk_carry")
	Input.action_release("move_left")
	check(int(camp.held.left) == 6 and camp.energy > e + 3.0, "one sip down (%s left, energy %.1f)" % [camp.held.get("left"), camp.energy])
	# hands wanted
	p.busy_t = 1.0
	await _wait(0.6)
	check(not main.iso._eat.food.visible, "put by while the hands are busy")
	p.busy_t = 0.0
	await _wait(0.8)
	check(main.iso._eat.food.visible, "and back again")
	# all of it
	for i in 6:
		camp.next_bite()
		await _wait(2.2)
	check(not camp.is_holding() and main.iso._eat.food == null, "all gone, hand empty")
	check(absf(camp.energy - 70.0) < 1.5, "coffee gave its 30 (%.1f)" % camp.energy)
	# by the fire
	var s: Dictionary = hb.log_seats(site)[0]
	p.position = (s.pos - s.face * 0.3) * 16.0
	await _wait(0.2)
	p.sit_down(s.pos, s.face, site)
	camp.hold(&"cooked_fish")
	await _wait(1.35)
	check(p.resting, "sitting")
	await _shot("rest_bite")
	await _wait(1.0)
	await _shot("rest_carry")
	# a tap of Cross, seated: the next bite
	await _wait(1.2)   # (the one before is down)
	camp._bite_t = 99.0
	var was := int(camp.held.left)
	check(main.overworld.prompts().any(func(q): return q[0] == "bite" and q[1] == "Bite"), "Bite offered by the fire")
	await _tap("bite")
	await _wait(1.2)
	check(int(camp.held.left) == was - 1, "tap: a bite")
	await _wait(1.0)
	# saved half eaten
	var d: Dictionary = JSON.parse_string(JSON.stringify(camp.to_dict()))
	var left := int(camp.held.left)
	camp.from_dict(d)
	check(camp.is_holding() and int(camp.held.left) == left, "half eaten in the save")
	p.stand_up()
	# in the shack
	camp.pitch(site + Vector2i(4, 0))
	hb.make_home(site + Vector2i(4, 0))
	hb.home_level = 2
	hb._move_in()
	main._go_inside()
	await _wait(1.2)
	main._open_menu(main.pack_menu)
	await _wait(0.3)
	main.pack_menu._sel = "food:sandwich"
	main.pack_menu._press()
	check(main.mode == main.Mode.INSIDE, "back in the shack, not outside")
	await _wait(1.35)
	var h = main.home_in
	check(h._eat != null and h._eat.food.visible, "sandwich in hand in the shack")
	await _shot("shack")
	await _wait(2.2)
	camp._bite_t = 99.0
	was = int(camp.held.left)
	await _tap("bite")
	await _wait(1.2)
	check(int(camp.held.left) == was - 1, "tap: a bite in the shack")
	print("%d failed" % fails)
	quit(1 if fails else 0)
