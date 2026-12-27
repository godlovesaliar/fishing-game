extends SceneTree
## Onota's drawdown: the gate and its steps, the lake let down, and back up with the pike in.
##   godot -s tests/onota_draw_test.gd      PART=gate (default), down or thin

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
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/onota_" + n + ".png"))
	RenderingServer.render_loop_enabled = false


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _stand(at: Vector2) -> void:
	main.overworld.player.position = at * 16.0
	await _wait(0.6)


## On foot, tile to tile.
func _walks(m, from: Vector2, to: Vector2) -> bool:
	var q := [Vector2i(from)]
	var seen := {q[0]: true}
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		if c == Vector2i(to):
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and m.in_bounds(n) and m.is_walkable(n):
				seen[n] = true
				q.append(n)
	return false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	RenderingServer.render_loop_enabled = false
	var part := OS.get_environment("PART")
	if part == "":
		part = "gate"
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	gs.show_title = false
	gs.map_id = &"onota_lake"
	gs.gear[&"pry_bar"] = 1
	clock.day = 12
	clock.minutes = 10.0 * 60.0
	if part != "gate":
		for s in ["rack", "wheel", "open"]:
			story.open_goal("drawdown", false)
			story.tick_step("drawdown", s)
		story.gate_junk = ["gj0", "gj1", "gj2"]
		story.set_flag("gate_free")
		story.gate_day = 11 if part == "down" else 5
	if part == "thin":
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
	var m = main.overworld.map
	print("  state '%s', day %d" % [m.state, clock.day])
	match part:
		"gate":
			check(m.state == "", "the lake's full")
			await _stand(Vector2(113.0, 113.5))
			story.poll()
			check(story.road_ask_ready(), "the old road's found, Wayne can be asked")
			story.on_asked_road()
			var stand: Vector2 = story.GATE_AT + Vector2(0.4, 0.5)
			await _stand(story.GATE_AT + Vector2(-0.2, -1.3))
			await _shot("gate")
			await _stand(stand)
			for k in 3:
				var j: Dictionary = story.nearest(stand - Vector2(0.6, 0.4))
				check(j.get("kind", "") == "gate_junk", "junk on the rack")
				story.act(j)
			for k in ["gate_wheel", "gate_open"]:
				var t: Dictionary = story.nearest(stand)
				check(t.get("kind", "") == k, k)
				story.act(t)
			check(story.lake_state(&"onota_lake") == "", "still full today")
			clock.day += 1
			check(story.lake_state(&"onota_lake") == "down", "down tomorrow")
			clock.day += 4
			check(story.lake_state(&"onota_lake") == "thin", "back up after four days")
		"down":
			check(m.state == "down", "the lake's down")
			for r in [[Vector2(113.5, 113.5), Vector2(137.0, 116.9)], [Vector2(172.5, 119.5), Vector2(146.0, 117.0)]]:
				check(_walks(m, r[0], r[1]), "you can walk the road from %s" % r[0])
			for id in story.LOOKS:
				var lk: Dictionary = story.LOOKS[id]
				if lk.get("map", &"") == &"onota_lake":
					check(_walks(m, Vector2(113.5, 113.5) if lk.pos.x < 141.0 else Vector2(172.5, 119.5), lk.pos), "%s on dry ground" % id)
			check(m.is_water(Vector2i(141, 116)), "the boat gap's still wet")
			check(m.is_water(m.boat_start), "the ramp's still wet")
			await _stand(Vector2(127.5, 115.4))
			await _shot("old_road_dry")
			await _stand(Vector2(137.0, 116.9))
			story.poll()
			check(story.road_tell_ready(), "walked it")
			await _shot("old_road_end")
			await _stand(Vector2(150.0, 116.9))
			await _shot("lakebed_lure")
			story.on_road_told()
			check(story.goal_done("drawdown"), "quest done")
			var n: int = gs.lure_count(&"casting_spoon")
			story.look("bed_lure0")
			check(gs.lure_count(&"casting_spoon") == n + 1, "the spoon's yours")
		"thin":
			check(m.state == "thin", "the lake's back up")
			var weeds := 0
			for y in 118:
				for x in m.width:
					if m.cover_at_tile(Vector2i(x, y)) == "weeds":
						weeds += 1
			var fish := {}
			var legend := false
			for f in main.population.fish:
				fish[String(f.species.id)] = int(fish.get(String(f.species.id), 0)) + 1
				legend = legend or f.has("legend")
			print("  north weeds %d, pike %d" % [weeds, fish.get("northern_pike", 0)])
			check(legend, "the big pike's home")
			check(not story.legend_can_bite(), "but not biting yet")
			story.tell_pike(story.pike_next())
			story.on_catch("northern_pike")
			story.tell_pike(story.pike_next())
			check(story.legend_can_bite(), "biting this morning")
			main.overworld.boat.position = Vector2(500, 500)
			check(main._boat_on_lake(), "a boat to bring round")
			main._boat_to_lakehouse()
			print("  boat at ", main.overworld.boat.position / 16.0)
			check(main.overworld.boat.position.distance_to(story.LAKEHOUSE_BERTH * 16.0) < 40.0, "at the lakehouse dock")
			await _stand(Vector2(45.2, 212.6))
			var t: Dictionary = main.overworld.player.world_action.call()
			check(t.get("kind", "") == "lakehouse", "the lakehouse door")
			await _shot("lakehouse")
			main._world_do({"kind": "lakehouse", "pos": story.LAKEHOUSE_AT})
			await _wait(0.6)
			await _shot("lakehouse_menu")
	print("onota draw %s: %d failed" % [part, fails])
	quit(fails)
