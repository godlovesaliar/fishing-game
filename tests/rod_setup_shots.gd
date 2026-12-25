extends SceneTree
## Screenshots of the tackle menu's rod setup (rods, reels, line, depth) and quick checks
## of what flipping through them does.
##   godot -s tests/rod_setup_shots.gd      (saves to tests/screenshots/setup_*.png)

var menu
var bad := 0


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await _f(14)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/setup_%s.png" % n))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	gs.owned_rods.assign([&"princess_rod", &"medium_spinning", &"mh_baitcaster"])
	gs.owned_reels.assign([&"push_button", &"basic_spinning", &"smooth_spinning", &"basic_baitcast"])
	gs.rod_reels = {&"princess_rod": &"push_button", &"medium_spinning": &"basic_spinning", &"mh_baitcaster": &"basic_baitcast"}
	gs.rod_lines = {&"princess_rod": &"mono_4", &"medium_spinning": &"mono_6", &"mh_baitcaster": &"braid_20"}
	gs.line_rolls = {&"mono_6": 90.0, &"fluoro_10": 100.0, &"braid_10": 20.0}
	gs.gear[&"wire_leader"] = 2
	gs.equipped_rod = &"medium_spinning"
	for id in [&"nightcrawlers", &"shiners", &"mumpers", &"squarebill_crank", &"inline_spinner", &"stick_worm", &"chug_popper", &"crappie_jig", &"bread"]:
		gs.add_tackle(id, 3)
	gs.equip_lure(&"nightcrawlers")
	menu = load("res://scripts/ui/tackle_menu.gd").new()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	layer.add_child(menu)
	await _f(3)
	menu.open()
	await _f(40)
	await _shot("open")
	menu._switch_side()
	await _shot("rod")
	menu._move(Vector2i.RIGHT)
	bad += _check(gs.equipped_rod == &"mh_baitcaster", "flipping the rod changes the rod in hand")
	await _shot("baitcaster")
	menu._move(Vector2i.RIGHT)
	await _shot("princess")
	menu._move(Vector2i.RIGHT)
	menu._move(Vector2i.DOWN)
	menu._move(Vector2i.RIGHT)
	bad += _check(gs.reel().id == &"smooth_spinning", "flipping the reel changes the reel")
	bad += _check(gs.reel_choices().size() == 2, "only spinning reels go on a spinning rod")
	await _shot("reel")
	menu._move(Vector2i.DOWN)
	menu._move(Vector2i.RIGHT)
	bad += _check(gs.line().id == &"mono_6", "looking at a line doesn't spool it on")
	await _shot("line")
	while menu._shown("line") != &"braid_10":
		menu._move(Vector2i.RIGHT)
	menu._press()
	bad += _check(gs.line().id == &"mono_6", "a roll that's too short won't go on")
	while menu._shown("line") != &"fluoro_10":
		menu._move(Vector2i.RIGHT)
	menu._press()
	bad += _check(gs.line().id == &"fluoro_10" and is_equal_approx(gs.spooled_m(), gs.line_capacity()), "the new line fills the reel")
	bad += _check(is_equal_approx(gs.line_rolls[&"fluoro_10"], 100.0 - gs.line_capacity()), "and comes off its roll")
	gs.rod_spooled[&"medium_spinning"] = 20.0
	gs.rod_knot[&"medium_spinning"] = 0.6
	menu._move(Vector2i.DOWN)
	menu._move(Vector2i.RIGHT)
	menu._move(Vector2i.DOWN)
	for k in 5:
		menu._move(Vector2i.RIGHT)
	menu._update()
	await _shot("depth_leader")
	menu._switch_side()
	gs.equip_lure(&"squarebill_crank")
	menu._update()
	await _shot("lure")
	gs.equip_lure(&"inline_spinner")
	menu._update()
	await _shot("spinner")
	_rigs(gs)
	menu._cur = {"spot": menu._spots.find_key(root.get_node("DB").lure(&"bread"))}
	menu._update()
	await _shot("tied_elsewhere")
	gs.owned_rods.clear()
	gs.equipped_rod = &""
	menu._update()
	await _shot("no_rod")
	print("FAIL" if bad else "PASS")
	quit(1 if bad else 0)


## Each rod keeps what's tied on it, through swaps and a save.
func _rigs(gs) -> void:
	gs.equip_rod(&"princess_rod")
	gs.equip_lure(&"bread")
	gs.bobber_depth_m = 2.5
	gs.equip_rod(&"mh_baitcaster")
	gs.equip_lure(&"shiners")
	gs.bobber_depth_m = 4.0
	gs.set_drag(1.0)
	gs.equip_rod(&"medium_spinning")
	gs.equip_lure(&"squarebill_crank")
	gs.set_drag(0.5)
	var knot: float = gs.knot()
	var metres: float = gs.spooled_m()
	gs.next_rod()
	bad += _check(gs.equipped_lure == &"shiners" and gs.bobber_depth_m == 4.0 and gs.drag == 1.0, "the baitcaster still has its shiner, depth and drag")
	gs.next_rod()
	bad += _check(gs.equipped_lure == &"bread" and gs.bobber_depth_m == 2.5, "the princess rod still has its bread and depth")
	gs.save_game()
	gs.rod_rigs = {}
	gs.equip_lure(&"stick_worm")
	bad += _check(gs.load_game() and gs.equipped_rod == &"princess_rod" and gs.equipped_lure == &"bread" and gs.bobber_depth_m == 2.5, "a save keeps the rod in hand")
	gs.next_rod()
	bad += _check(gs.equipped_lure == &"squarebill_crank" and gs.drag == 0.5 and gs.knot() == knot and is_equal_approx(gs.spooled_m(), metres), "and the others, and swapping costs no line")
	# the last one can only be on one rod
	gs.tackle[&"chug_popper"] = 1
	gs.equip_lure(&"chug_popper")
	gs.equip_rod(&"mh_baitcaster")
	gs.equip_lure(&"chug_popper")
	gs.equip_rod(&"medium_spinning")
	bad += _check(gs.equipped_lure != &"chug_popper" and gs.lure_count(gs.equipped_lure) > 0, "your only popper moves to the rod you tie it on")
	gs.equip_rod(&"mh_baitcaster")
	bad += _check(gs.equipped_lure == &"chug_popper", "and stays there")
	gs.lose_rig(&"chug_popper")
	bad += _check(gs.lure_count(gs.equipped_lure) > gs.rods_with(gs.equipped_lure).size(), "losing it ties on something no other rod has")
	# Free Fish and back
	gs.equip_rod(&"princess_rod")
	gs.enter_free_fish()
	gs.equip_lure(&"inline_spinner")
	gs.save_game()
	var saved = JSON.parse_string(FileAccess.get_file_as_string(gs.save_path))
	bad += _check(saved.equipped_rod == "princess_rod" and saved.equipped_lure == "bread", "saving in Free Fish keeps the story rod's bread")
	gs.leave_free_fish()
	bad += _check(gs.equipped_lure == &"bread", "bread is on when you come back to the story")


func _check(ok: bool, what: String) -> int:
	print(("ok: " if ok else "BAD: ") + what)
	return 0 if ok else 1
