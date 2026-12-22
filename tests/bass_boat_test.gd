extends SceneTree
## The used bass boat and the rocks: for sale at Harry's, bought, launched at the 'Gwam
## (PART=yard), and running onto Long Pond's rocks (PART=rocks).
##   PART=yard godot -s tests/bass_boat_test.gd   (screenshots: tests/screenshots/bass_*.png)

var fails := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/bass_" + n + ".png"))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var part := OS.get_environment("PART")
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	clock.minutes = 10.0 * 60.0
	gs.unlocked_maps.append(&"agawam_mill_pond")
	gs.map_id = &"agawam_mill_pond" if part == "yard" else &"long_pond"
	story.truck = "ready"
	story.truck_at = gs.map_id
	story.trailer = "ready"
	story.trailer_hitched = true
	story.set_flag("herring_run")
	gs.cash = 1000
	if part == "yard":
		story.jon = "trailer"
		story.truck_parked["agawam_mill_pond"] = [Vector2(19.5, 225.5), PI]
		story.trailer_heading = PI
	else:
		story.hull = &"bass"
		story.jon = "water"
		story.jon_map = &"long_pond"
		story.jon_spot = Vector2(91.4, 304.0) * 16.0   # (just south of Acre Rock)
		story.jon_heading = -PI / 2.0
	gs.save_game()
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 4000:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(1.0)
	var p = main.overworld.player
	var b = main.overworld.boat
	if part == "yard":
		main.iso.zoom = 5.0
		p.position = Vector2(13.4, 228.4) * 16.0
		await _wait(1.2)
		await _shot("1_for_sale")
		var near: Dictionary = story.nearest(p.position / 16.0)
		check(near.get("id", "") == "bass_boat", "it can be looked at")
		check(not story.long_pond_ready(), "Harry has nothing to say before that")
		story.look("bass_boat")
		check(story.long_pond_ready() and story.goal_open("bassboat"), "then you can ask him, and the goal opens")
		story.on_asked_long_pond()
		main.shop.open()
		main.shop._make_choices()
		var said := ""
		for c in main.shop._choices:
			said += String(c[0]) + " | "
		print("    ", said)
		check(said.contains("Buy the bass boat ($530 and your jon boat)"), "he'll sell it, less the trade")
		main.shop.close()
		check(story.buy_bass() and gs.cash == 470 and story.hull == &"bass" and story.jon == "trailer", "bought, onto the trailer")
		check(not story.bass_for_sale() and not story.buy_bass(), "only the one")
		p.position = Vector2(20.5, 223.2) * 16.0
		await _wait(1.0)
		await _shot("2_on_trailer")
		var t = main.truck
		story.park_truck(Vector2(24.7, 225.5), PI)
		t.position = Vector2(24.7, 225.5) * 16.0
		t.trailer_heading = PI
		story.trailer_heading = PI
		main._sync_truck()
		await _wait(0.5)
		print("    axle ", story.axle_spot(), " truck ", t.position / 16.0)
		check(main._trailer_wet(), "backed down the ramp")
		main._trailer_do(false)
		check(story.jon == "water" and b.kind == &"bass", "launched")
		p.position = Vector2(25.7, 225.3) * 16.0
		await _wait(0.6)
		check(p.near_boat(), "can board it")
		await _shot("3_launched")
		check(main._load_boat(true), "and it can go back on")
	else:
		check(b.kind == &"bass", "your bass boat's in the water here")
		p.position = b.position
		p.in_boat = true
		p.state = p.State.BOAT
		p.locked = true
		main.iso.zoom = 5.0
		await _wait(1.0)
		await _shot("4_driving")
		var start: Vector2 = b.position
		b.position = Vector2(91.43, 299.05 + 2.4) * 16.0
		b.speed = 15.0
		for i in 60:
			b.speed = 15.0
			b._move(1.0 / 60.0)
		check(story.prop == "" and "rock_scrape" in story.thoughts_had, "creeping over Acre Rock: only a scrape")
		check(b.position.y < 301.0 * 16.0, "and it doesn't stop you")
		for n in ["bent", "sheared"]:
			b.position = start
			b._hit_wait = 0.0
			b.speed = 0.0
			for i in 240:
				b.drive_tank(1.0 / 60.0, Vector2(0, -1))
				if story.prop == n:
					break
			check(story.prop == n, "at speed: " + n)
		b.position = start
		b.speed = 0.0
		for i in 120:
			b.drive_tank(1.0 / 60.0, Vector2(0, 1))
			b.position = start
		check(b.prop_left() < 0.2, "limping on the trolling motor")
		var d: Dictionary = JSON.parse_string(JSON.stringify(story.to_dict()))
		story.from_dict(d)
		check(story.hull == &"bass" and story.prop == "sheared" and story.jon == "water", "the save keeps it")
		main.shop.open()
		main.shop._make_choices()
		var said := ""
		for c in main.shop._choices:
			said += String(c[0]) + " | "
		print("    ", said)
		check(said.contains("Fix the prop ($45)") and not said.contains("Buy the bass boat"), "Ralph fixes props")
		main.shop.close()
		check(story.fix_prop() and b.prop_left() == 1.0, "fixed")
		b.position = start
		p.state = p.State.WALK
		await _wait(1.2)
		await _shot("5_standing")
		b.setup(&"jon")
		b._hit_wait = 0.0
		b.position = Vector2(91.43, 301.5) * 16.0
		b.speed = 70.0
		for i in 60:
			b.speed = 70.0
			b._move(1.0 / 60.0)
		check(story.prop == "", "the jon boat floats right over")
	if part == "rocks":
		b.setup(&"bass")
		main.iso.rebuild_boat()
		main.slice.rebuild_boat()
		b.position = Vector2(91.4, 306.0) * 16.0
		p.in_boat = true
		main._on_cast_landed(b.position, b.position + Vector2(60, 5), true)
		await _wait(3.0)
		main.slice.camera.position.x -= 1.6
		await _shot("6_side_view")
	print("bass boat %s: %d failed" % [part, fails])
	quit(1 if fails else 0)
