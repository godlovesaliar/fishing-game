extends SceneTree
## The shack: building it from the tent menu (with the warning), going in, using the
## furniture, arranging it, sleeping, coming out, and saving inside.
##   godot -s tests/home_interior_shots.gd   (saves to tests/screenshots/home_<name>.png)

var shots_dir := "res://tests/screenshots"
var main
const DB_RODS: Array[StringName] = [&"medium_spinning", &"ml_spinning", &"mh_baitcaster"]


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":   # (just the checks)
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("home_" + n + ".png")))


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


## A press of a game button, as the pad would send it.
func _press(action: String, hold := 2) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(hold)


func _outside(clock, hb, p) -> void:
	clock.minutes = 10.0 * 60.0
	main.iso.zoom = 3.4
	main.iso.yaw = -hb.home_yaw - 0.35
	p.position = (hb.home_at() + Vector2(sin(hb.home_yaw), cos(hb.home_yaw)) * 1.5) * 16.0
	await _frames(15)
	await _shot("outside")
	clock.minutes = 21.5 * 60.0
	await _frames(15)
	await _shot("outside_night")
	clock.minutes = 11.0 * 60.0


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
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
	clock.set_weather(&"sunny")
	while main.iso == null or main.camp_menu == null or main.slice == null:
		await process_frame
	await _frames(10)
	main.help.close()
	clock.minutes = 11.0 * 60.0
	var p = main.overworld.player
	var site := Vector2i(78, 191)
	gs.gear[&"tent"] = 1
	gs.gear[&"sleeping_bag"] = 1
	camp.pitch(site)
	hb.make_home(site)
	hb.pile = {"stones": 0, "sticks": 40, "logs": 40}
	_check(hb.build(site) and hb.home_level == 1, "platform")
	p.position = (Vector2(site) + Vector2(0.5, 1.4)) * 16.0
	await _frames(5)
	if OS.get_environment("ONLY") == "poses":
		hb.home_level = 2
		hb._move_in()
		main._go_inside()
		for k in [["table", 5, 3, 1], ["chair", 9, 3, 1], ["stool", 8, 6, 0], ["chest", 0, 7, 0]]:
			hb.room.add({"kind": k[0], "x": k[1], "y": k[2], "rot": k[3]}, main.home_in.room(), site)
		for k in ["pegs", "shelf"]:
			hb.room.add(hb.room.free_place(k, main.home_in.room()), main.home_in.room(), site)
		gs.owned_rods = DB_RODS.duplicate()
		for id in DB_RODS:
			hb.room.hang(id)
		main.home_in._place_all()
		await _poses(main.home_in, hb, clock)
		quit()
		return
	# the shack, from the tent menu
	main.tent_menu.tile = site
	main.tent_menu.world = main.iso
	_check(not hb.can_build(site), "no shack without nails, tar paper and a door")
	for g in [&"nails", &"tar_paper", &"door"]:
		gs.gear[g] = 1
	main._open_menu(main.tent_menu)
	await _frames(5)
	main.tent_menu._sel = "plan"
	main.tent_menu._update()
	main.tent_menu._do(false)
	await _frames(8)
	_check(hb.home_level == 1, "asks first")
	await _shot("warning")
	main.tent_menu._do(false)
	await _frames(12)
	_check(hb.home_level == 2 and not gs.has_gear(&"door") and not camp.has_camp(), "shack up, parts used, the tent's packed (camp %s)" % camp.has_camp())
	_check(hb.room.pieces.size() == 2, "starts with a cot and a lantern")
	hb.make_home(site + Vector2i(9, 9))
	_check(hb.home_tile == site, "home stays put")
	var only: String = OS.get_environment("ONLY")
	if only in ["", "outside"]:
		await _outside(clock, hb, p)
	if only == "outside":
		quit()
		return
	p.position = (hb.home_at() + Vector2(sin(hb.home_yaw), cos(hb.home_yaw)) * 1.1) * 16.0
	await _frames(3)
	clock.minutes = 11.0 * 60.0
	_check(main._fires_near(p.position / 16.0).any(func(t): return t.kind == "home_door"), "Inside")
	main._enter_home()
	await create_timer(0.8).timeout
	_check(main.mode == main.Mode.INSIDE and gs.inside, "inside")
	var h = main.home_in
	await _shot("first")
	# build a few things and look around
	for k in [["table", 5, 3, 1], ["chair", 9, 3, 1], ["stool", 8, 6, 0], ["chest", 0, 7, 0]]:
		var q := {"kind": k[0], "x": k[1], "y": k[2], "rot": k[3]}
		_check(hb.room.fits(q, h.room(), {}) and hb.room.add(q, h.room(), site), "built a " + k[0])
	for k in ["pegs", "shelf"]:
		var q: Dictionary = hb.room.free_place(k, h.room())
		_check(not q.is_empty() and hb.room.add(q, h.room(), site), "built " + k)
	gs.gear[&"rug"] = 1
	var rug: Dictionary = hb.room.free_place("rug", h.room())
	_check(not rug.is_empty() and hb.room.add(rug, h.room(), site), "rug")
	gs.owned_rods = DB_RODS.duplicate()
	print("  rods: ", gs.owned_rods)
	for id in gs.owned_rods.duplicate():
		hb.room.hang(id)
	print("  hung: ", hb.room.hung)
	h._place_all()
	h._pos = Vector3(-0.2, 0, 0.9)
	h._yaw = 0.3
	await _frames(20)
	await _shot("day")
	clock.minutes = 21.5 * 60.0
	await _frames(10)
	await _shot("night")
	clock.minutes = 14.0 * 60.0
	if only == "look":
		quit()
		return
	if only != "sleep":
		await _use(h, hb, clock)
	if only != "use":
		await _sleep_and_leave(h, hb, gs)
	print("done")
	quit()


## A few frames of each, for a look (ONLY=poses).
func _poses(h, hb, clock) -> void:
	clock.minutes = 13.0 * 60.0
	h.wake()
	var was := Time.get_ticks_msec()
	await _frames(3)
	print("  ms a frame inside: ", (Time.get_ticks_msec() - was) / 3)
	await _shot("wake")
	h._wake_t = 9.0
	await _frames(2)
	for q in hb.room.pieces:
		if q.kind == "chair":
			h.use(q)
	await _frames(12)
	await _shot("sit")
	h.stand_up()
	h._pos = Vector3(-0.4, 0, 0.6)
	h.list_wanted.emit(h._rods_page)
	await _frames(4)
	await _shot("list_pegs")
	main.home_list.close()
	await _frames(2)
	h.arrange()
	h.list_wanted.emit(h._make_page)
	await _frames(4)
	await _shot("list_add")
	main.home_list.close()
	for q in hb.room.pieces:
		if q.kind == "table":
			h._tint(h._node_of(h._picked), Color(0, 0, 0, 0))
			h._lift(q)
	h._slide(Vector2i(1, 0))
	await _frames(3)
	await _shot("carry")
	h._slide(Vector2i(1, 0))
	h._slide(Vector2i(1, 0))
	await _frames(2)
	await _shot("carry_bad")


func _use(h, hb, clock) -> void:
	# sit
	for q in hb.room.pieces:
		if q.kind == "chair":
			h.use(q)
	await _frames(25)
	await _shot("sit")
	var t0: float = clock.minutes
	Input.action_press("reel")
	await _frames(30)
	Input.action_release("reel")
	_check(clock.minutes - t0 > 5.0, "time passes sitting (%.0f min)" % (clock.minutes - t0))
	h.stand_up()
	await _frames(20)
	# the lists
	for q in hb.room.pieces.duplicate():
		if q.kind in ["cot", "chest", "pegs", "shelf"]:
			h.use(q)
			await _frames(25)
			_check(main.mode == main.Mode.MENU, q.kind + " list")
			await _shot("list_" + q.kind)
			main.home_list.close()
			await _frames(20)
	# arrange
	await _press("drag_up")
	_check(h.doing == h.PICKING, "arranging")
	await _frames(5)
	await _shot("pick")
	await _press("tackle")
	await _frames(10)
	_check(main.home_list.visible, "the Add list")
	await _shot("list_add")
	main.home_list.close()
	await _frames(20)
	for q in hb.room.pieces:
		if q.kind == "chair":
			h._pick_next(Vector2i.ZERO)
			h._tint(h._node_of(h._picked), Color(0, 0, 0, 0))
			h._picked = q
	await _press("cast")
	_check(h.doing == h.CARRYING, "lifted")
	await _press("ui_right")
	await _press("ui_right")
	await _shot("carry")
	await _press("drag_up")
	await _press("cancel")
	_check(h.doing == h.PICKING, "back down")
	await _press("cancel")
	_check(h.doing == h.WALKING and main.mode == main.Mode.INSIDE, "done, and the journal stayed shut")
	# walk about: into the furniture and the walls
	for a in ["move_up", "move_left", "move_down", "move_right"]:
		Input.action_press(a)
		await _frames(50)
		Input.action_release(a)
		if main.mode != main.Mode.INSIDE:
			break
	print("  walked to ", h._pos if main.home_in else "outside")


func _sleep_and_leave(h, hb, gs) -> void:
	h._sleep("dawn")
	await create_timer(1.0).timeout
	await _shot("wake")
	await create_timer(2.6).timeout
	await _shot("up")
	_check(h.doing == h.WALKING, "up again")
	# saved inside, and a load comes back in
	gs.save_game()
	_check(gs.saved_spot.get("inside", false), "saved inside")
	var room_was: Dictionary = hb.room.to_dict()
	gs.load_game()
	_check(hb.room.to_dict() == room_was, "the room survives a load")
	main._restore_spot()
	_check(gs.inside, "a load puts you back inside")
	# out
	h._pos = h._door()
	Input.action_press("move_down")
	await create_timer(1.6).timeout
	Input.action_release("move_down")
	await _frames(20)
	_check(main.mode == main.Mode.OVERWORLD and main.home_in == null and not gs.inside, "outside again")
	await _shot("left")
	# old saves: a shack or cabin from before there was an inside
	for lvl in [2, 3]:
		var d: Dictionary = hb.to_dict()
		d.erase("room")
		d["level"] = lvl
		if d.has("home_level"):
			d["home_level"] = lvl
		hb.from_dict(d)
		_check(hb.home_level == lvl and hb.room.pieces.size() == 2, "an old level %d save gets a room" % lvl)
		main._go_inside()
		await _frames(10)
		_check(main.home_in != null, "and you can go in")
		main._leave_home()
		await create_timer(0.8).timeout
