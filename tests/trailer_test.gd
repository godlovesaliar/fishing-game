extends SceneTree
## The boat trailer and your own jon boat at the 'Gwam ramp: back it down, launch, load,
## the parking rules and the ticket, and the save.
##   godot -s tests/trailer_test.gd   (screenshots: tests/screenshots/trailer_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("trailer_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


## Walks out from where you stand (4 px steps) until Square would board. Leaves you there.
func _walk_to_boat(p) -> bool:
	var from: Vector2 = p.position
	var seen := {Vector2i.ZERO: true}
	var q: Array = [Vector2i.ZERO]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		p.position = from + Vector2(c) * 4.0
		if p.near_boat():
			print("    board from ", p.position / 16.0)
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			p.position = from + Vector2(c) * 4.0
			if not seen.has(n) and maxi(absi(n.x), absi(n.y)) < 40 and p._feet_ok(from + Vector2(n) * 4.0):
				seen[n] = true
				q.append(n)
	return false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	var RL = load("res://scripts/core/ramp_lot.gd")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	gs.map_id = &"agawam_mill_pond"
	gs.unlocked_maps.append(&"agawam_mill_pond")
	clock.minutes = 10.0 * 60.0
	story.truck = "ready"
	story.truck_at = gs.map_id
	story.truck_parked["agawam_mill_pond"] = [Vector2(19.5, 225.5), PI]
	story.trailer = "ready"
	story.trailer_hitched = true
	story.trailer_heading = PI
	gs.cash = 500
	gs.save_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 600:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	await _wait(2.0)
	var p = main.overworld.player
	var t = main.truck
	check(t != null and story.trailer_here(), "truck and trailer at the 'Gwam")
	check(story.buy_jon(), "bought the jon boat onto the trailer")
	p.position = Vector2(20.0, 223.5) * 16.0
	main.iso.zoom = 6.0
	await _wait(1.0)
	await _shot("1_lot")
	# a hand on the wheel backing up: steer so the trailer points down the ramp
	p.locked = true
	p.get_in()
	t.trailer_heading = PI + 0.25   # (start a bit crooked)
	for i in 900:
		var want_bend := clampf(angle_difference(t.trailer_heading, PI) * 2.0 + (t.trailer_axle().y / 16.0 - 225.5) * 0.35, -0.7, 0.7)
		var bend := angle_difference(t.trailer_heading, t.heading)
		t.drive(1.0 / 60.0, -1.0, clampf((bend + want_bend) * 3.0, -1.0, 1.0))
		if i % 60 == 0:
			print("    axle ", t.trailer_axle() / 16.0, " bend ", snappedf(bend, 0.01), " wet ", snappedf(t.past_shore(t.trailer_axle()), 0.01))
		if t.past_shore(t.trailer_axle()) >= 1.2:
			break
	t.speed = 0.0
	await _wait(0.4)
	check(main._trailer_wet(), "backed down the ramp far enough")
	p.get_out()
	await _wait(0.8)
	await _shot("2_backed_down")
	print("    prompt ", main._trailer_near(p.position / 16.0))
	main._haul_do("launch")
	check(story.jon == "water" and main.overworld.boat.kind == &"jon", "launched")
	await _wait(0.8)
	await _shot("3_launched")
	print("    boat ", main.overworld.boat.position / 16.0, " player ", p.position / 16.0, " near ", p.near_boat())
	var stood: Vector2 = p.position
	check(String(main._truck_near(p.position / 16.0).get("trailer", "")) == "board", "can board from beside the truck")
	var parked: Vector2 = t.position
	t.position = Vector2(19.5, 225.5) * 16.0   # (and with the truck driven off the ramp, from the ramp)
	story.park_truck(t.position / 16.0, -t.heading)
	check(_walk_to_boat(p), "with the truck off the ramp you can walk to the boat")
	t.position = parked
	story.park_truck(t.position / 16.0, -t.heading)
	p.position = stood
	check(RL.verdict(main.overworld.map, story.truck_spot(), t.heading, story.axle_spot()) == "ramp", "left on the ramp: ticket")
	p.position = Vector2(40.0, 233.0) * 16.0
	clock.advance(60.0)
	await _wait(0.5)
	check(story.ticket and story.fine_here() == 40, "ticketed $40 on the ramp")
	check(not main.rent_boat(&"jon", 18), "no rental with a ticket")
	var d: Dictionary = story.to_dict()
	d = JSON.parse_string(JSON.stringify(d))
	story.from_dict(d)
	check(story.jon == "water" and story.trailer_hitched and story.fine_here() == 40, "the save keeps it")
	p.position = t.door_spot()
	await _wait(1.0)
	main.iso.zoom = 4.0
	await _wait(0.6)
	await _shot("4_ticket")
	check(main._load_boat(true), "the boat can be winched back on")
	main._load_boat(false)
	check(story.jon == "trailer", "back on the trailer")
	check(story.pay_fine() and story.fine_here() == 0, "ticket paid")
	# the lot
	var m = main.overworld.map
	check(RL.verdict(m, Vector2(18.95, 227.4), PI / 2.0) == "", "in a stall: fine")
	check(RL.verdict(m, Vector2(18.95, 227.4), 0.0) == "lot", "sideways in a stall: ticket")
	check(RL.verdict(m, Vector2(18.5, 227.4), PI / 2.0) == "lot", "over a line: ticket")
	check(RL.verdict(m, Vector2(19.0, 229.5), PI / 2.0) == "lot", "in the aisle: ticket")
	check(RL.verdict(m, Vector2(18.95, 228.4), -PI / 2.0, Vector2(18.95, 231.1)) == "", "truck and trailer straight in a column: fine")
	check(RL.verdict(m, Vector2(19.0, 222.0), 0.3) == "", "on the grass: fine")
	check(RL.verdict(m, Vector2(50.0, 234.5), 0.0) == "", "by the road: fine")
	main._trailer_do("unhitch")
	check(not story.trailer_hitched, "unhitched")
	main._trailer_do("hitch")
	check(story.trailer_hitched, "hitched again")
	print("trailer: %d failed" % fails)
	quit(1 if fails > 0 else 0)
