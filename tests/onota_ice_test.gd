extends SceneTree
## Onota frozen over: walking out, drilling a hole, fishing down it, Wayne's shack.
##   godot -s tests/onota_ice_test.gd      PART=walk (default), hole, shack or bobber

var fails := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true   # (off the rest of the time: no GPU in the cloud)
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/ice_" + n + ".png"))
	RenderingServer.render_loop_enabled = false


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _stand(at: Vector2) -> void:
	main.overworld.player.position = at * 16.0
	await _wait(0.6)


func _ready_world(day: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	RenderingServer.render_loop_enabled = false
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	gs.show_title = false
	gs.map_id = &"onota_lake"
	gs.gear[&"ice_auger"] = 1
	clock.day = day
	clock.minutes = 10.0 * 60.0
	story.set_flag("drawdown_done")
	gs.save_game()
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 12000:
		await process_frame
		if main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(1.0)


func _press(a: String, secs: float) -> void:
	Input.action_press(a)
	await _wait(secs)
	Input.action_release(a)


func _run() -> void:
	var part := OS.get_environment("PART")
	if part == "":
		part = "walk"
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	await _ready_world(32)
	var m = main.overworld.map
	var p = main.overworld.player
	check(m.frozen, "frozen on day 32")
	for r in root.get_node("DB").rods.values():
		if r.sold and r.rod_type == "spinning":
			gs.owned_rods.append(r.id)
			gs.equip_rod(r.id)
			break
	gs.add_tackle(&"casting_spoon", 3)
	gs.add_tackle(&"nightcrawlers", 5)
	gs.equipped_lure = &"nightcrawlers" if part == "bobber" else &"casting_spoon"
	print("  rod ", gs.has_rod(), " ", gs.rod().id if gs.has_rod() else "")
	var uw = main.underwater
	match part:
		"walk":
			check(m.is_walkable(Vector2i(60, 208)), "you can walk on it")
			check(p.map.water_over(Vector2(60, 208) * 16.0) == 0.0, "dry feet")
			await _stand(Vector2(53.0, 210.0))
			check(p._feet_ok(p.position), "standing on the ice")
			check(not p.wading(), "not wading")
			await _shot("shack_out")
			await _stand(Vector2(113.5, 206.5))
			check(main.iso.anglers.npcs.size() == 5, "%d anglers" % main.iso.anglers.npcs.size())
			await _shot("anglers")
			await _stand(Vector2(80.0, 208.0))
			p.facing = Vector2(1, 0.4).normalized()
			p._start_aim()
			check(main.mode == main.Mode.OVERWORLD, "no casting without a hole")
			var t: Dictionary = p.world_action.call()
			check(t.get("kind", "") == "ice_drill", "drill offered")
			main.iso.zoom = 3.0
			main.iso.camera.size = 3.0
			await _wait(0.5)
			main._world_do(t)
			await _wait(1.0)
			await _shot("drill")
			await _wait(5.0)
			check(story.ice_holes.size() == 1, "a hole")
			check(p.world_action.call().get("kind", "") != "ice_drill", "no second hole beside it")
			await _shot("hole")
		"hole", "bobber":
			await _stand(Vector2(80.0, 208.0))
			story.ice_holes.append(Vector2(80.5, 208.2))
			story.changed.emit()
			await _wait(0.2)
			p._start_aim()
			check(main.mode == main.Mode.UNDERWATER, "line's down the hole")
			check(uw.ice and uw.fish.size() > 0, "%d fish by it, %.1f m deep" % [uw.fish.size(), uw.depth_at_x(uw.hole_x)])
			await _wait(0.4)
			await _shot(part + "_start")
			for f in uw.fish:
				f.cooldown = 99.0   # (none of them take it before we're ready)
			await _wait(9.0 if part == "hole" else 2.0)
			var d: float = (uw.bait_point().y - 70.0) / uw.vppm
			print("  lure at %.1f m, phase %d" % [d, uw.phase])
			await _shot(part + "_down")
			if uw.phase == uw.Phase.RETRIEVE and part == "hole":
				check(d > 9.0, "it sank to the bottom")
				await _press("reel", 1.5)
				var d2: float = (uw.lure_pos.y - 70.0) / uw.vppm
				check(d2 < d - 0.8, "reeled up to %.1f" % d2)
				uw._rod_action_retrieve()
				await _wait(1.5)
				check(absf((uw.lure_pos.y - 70.0) / uw.vppm - d2) < 0.3, "a jig, and back where it hung")
				await _press("drag_down", 0.6)
				check((uw.lure_pos.y - 70.0) / uw.vppm > d2 + 0.4, "let back down")
			# a fight
			var got := [{}]
			uw.finished.connect(func(r): got[0] = r)
			if uw.phase == uw.Phase.RETRIEVE:
				uw.fish[0].position = uw.bait_point()
				uw.on_bite(uw.fish[0])
			await _wait(0.1)
			uw._start_fight()
			check(uw.fight.distance_m > 1.0 and uw.fight.distance_m < 25.0, "%s on, %.1f m of line" % [uw.hooked.species.id, uw.fight.distance_m])
			uw.fight.mode = 1
			uw.fight.mode_t = 1.4
			await _wait(1.2)
			await _shot(part + "_fight")
			uw.fight.line_strength_lb = 200.0
			uw.fight.stamina = 0.1
			uw.fight.second_wind = false
			Input.action_press("reel")
			for i in 60:
				await _wait(0.5)
				if not got[0].is_empty():
					break
				uw.fight.stamina = 0.1
			Input.action_release("reel")
			check(got[0].get("result", "") in ["landed", "thrown", "torn"], "ended: %s" % got[0].get("result", "never"))
		"shack":
			await _stand(Vector2(55.0, 209.9))
			var t: Dictionary = p.world_action.call()
			check(t.get("kind", "") == "ice_shack", "the shack's open")
			main._world_do(t)
			check(uw.in_shack and uw.ice, "fishing inside")
			await _wait(0.9)
			await _shot("shack_in")
			uw._end({"result": "empty", "message": "Reeled in."})
			await _wait(0.3)
			check(not uw.in_shack and main.mode == main.Mode.OVERWORLD, "back out")
	print("onota ice %s: %d failed" % [part, fails])
	quit(1 if fails else 0)
