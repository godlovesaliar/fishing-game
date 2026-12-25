extends SceneTree
## Driving the truck (story mode, once it runs): get in at the bait shop lot, it builds
## speed slowly, can't turn on the spot, won't go in the water, reaches every road exit
## from the lot, drives off the east edge (New Plainville) onto the drive, through to the 'Gwam and rolls in on
## the highway at the wheel, then back west home (in on New Plainville). North (Shawmut)
## goes nowhere yet. Square at speed brakes, then you step out and it stays parked there.
##   godot -s tests/truck_drive_test.gd   (screenshots: tests/screenshots/drive_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("drive_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _next_main(old) -> Node:
	for i in 400:
		await process_frame
		if current_scene != null and current_scene != old and is_instance_valid(current_scene) and current_scene.is_node_ready():
			break
	await _wait(1.0)
	return current_scene


func _hold(actions: Array, secs: float) -> void:
	for a in actions:
		Input.action_press(a)
	await _wait(secs)
	for a in actions:
		Input.action_release(a)


## Can the truck get from `a` to `b` (tiles) over drivable ground? (a flood fill)
func _reachable(truck, a: Vector2, b: Vector2) -> bool:
	var map = truck.map
	var start := Vector2i(a)
	var goal := Vector2i(b)
	var seen := {start: true}
	var q := [start]
	while not q.is_empty():
		var t: Vector2i = q.pop_front()
		if t.distance_to(goal) < 2.0:
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = t + d
			if seen.has(n) or not map.in_bounds(n):
				continue
			seen[n] = true
			if truck.drivable((Vector2(n) + Vector2(0.5, 0.5)) * 16.0):
				q.append(n)
	return false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 9.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.met_keeper = true
	story.truck = "ready"
	story.truck_at = &"turner_pond"
	story.on_asked_jon_boat()   # (the 'Gwam unlocked)
	story.changed.emit()
	await _wait(0.5)
	var p = main.overworld.player
	var t = main.truck
	check(t != null and p.truck == t, "the running truck is on the map")
	if t == null:
		print("truck drive: %d failed" % (fails + 1))
		quit(1)
		return
	check(t.position.distance_to(story.TRUCK_PARK[&"turner_pond"][0] * 16.0) < 2.0, "parked in the bait shop lot")
	var lot: Vector2 = t.position / 16.0
	for edge in story.TRUCK_GATES[&"turner_pond"]:
		var g: Vector2 = story.TRUCK_GATES[&"turner_pond"][edge][0]
		check(t.drivable(g * 16.0), "the %s road in is drivable" % edge)
		check(_reachable(t, lot, g), "the lot reaches the %s road" % edge)

	# --- in, and a slow pull away
	p.position = t.door_spot()
	var tt: Dictionary = p.world_action.call()
	check(tt.get("kind") == "truck", "beside it Square is Get in")
	main._world_do(tt)   # (a tap: straight in, no menu)
	await _wait(0.3)
	check(p.driving and p.state == p.State.DRIVE, "at the wheel")
	check(not main.iso.player_model.visible, "the angler's in the cab")
	var h0: float = t.heading
	await _hold(["move_right"], 1.0)
	check(absf(angle_difference(h0, t.heading)) < 0.01, "stopped, the wheel turns but the truck doesn't (%.3f)" % angle_difference(h0, t.heading))
	var at0: Vector2 = t.position
	await _hold(["move_up"], 1.0)
	check(t.position.distance_to(at0) > 4.0, "the gas moves it (%.1f px)" % t.position.distance_to(at0))
	check(t.speed < t.MAX_SPEED * 0.5, "builds speed slowly (%.0f px/s after a second)" % t.speed)
	await _wait(1.5)
	check(absf(t.speed) < 20.0, "off the gas it coasts down (%.0f)" % t.speed)

	# --- it goes in the water a little way (3/4 up the tires), no further
	var shore := Vector2(56.0, 170.0)   # (search for a dry tile with water just east)
	var found := false
	for y in range(150, 200):
		for x in range(40, 110):
			var tile := Vector2(x, y)
			if t.drivable((tile + Vector2(0.5, 0.5)) * 16.0) and t.fits((tile + Vector2(0.5, 0.5)) * 16.0, 0.0) and t.map.is_water(Vector2i(x + 3, y)):
				shore = tile + Vector2(0.5, 0.5)
				found = true
				break
		if found:
			break
	t.position = shore * 16.0
	t.heading = 0.0
	t.speed = 0.0
	await _hold(["move_up"], 8.0)
	var deep: float = t.water_depth(t.position, t.heading)
	check(deep > 0.05 and deep <= t.FORD, "drives into the shallows but no deeper than its tires (%.2f)" % deep)

	# --- north (Shawmut): nowhere you know yet
	var gn: Array = story.TRUCK_GATES[&"turner_pond"]["north"]
	t.position = Vector2(gn[0]) * 16.0
	t.heading = -float(gn[1]) + PI   # (facing out)
	t.speed = 60.0
	await _hold(["move_up"], 1.0)
	check(gs.map_id == &"turner_pond" and p.driving, "north on Shawmut: nowhere to go yet, still home")
	main.iso.zoom = 6.0

	# --- on the road, for a look
	var ge: Array = story.TRUCK_GATES[&"turner_pond"]["east"]
	t.position = (Vector2(ge[0]) + Vector2(-14.0, 4.6)) * 16.0
	t.heading = -float(ge[1]) + PI
	t.speed = 80.0
	Input.action_press("move_up")
	await _wait(0.6)
	await _shot("1_new_plainville")
	# --- east off the map: the drive to the 'Gwam
	var before: float = clock.minutes
	var mr = await _next_main(main)
	Input.action_release("move_up")
	check(gs.map_id == &"route_turner_gwam", "east up New Plainville goes onto the drive (Route 6)")
	# (the drive itself: tests/route_drive_test.gd) straight on to its east end
	var tr = mr.truck
	var gre: Array = story.TRUCK_GATES[&"route_turner_gwam"]["east"]
	tr.position = (Vector2(gre[0]) + Vector2(-2.0, 0.0)) * 16.0
	tr.heading = -float(gre[1]) + PI
	tr.speed = 60.0
	Input.action_press("move_up")
	var m2 = await _next_main(mr)
	Input.action_release("move_up")
	check(gs.map_id == &"agawam_mill_pond", "the drive's east end is the 'Gwam")
	var p2 = m2.overworld.player
	var t2 = m2.truck
	check(t2 != null and p2.driving, "rolling in at the wheel")
	if t2:
		var gw: Vector2 = story.TRUCK_GATES[&"agawam_mill_pond"]["west"][0]
		check(t2.position.distance_to(gw * 16.0) < 7.0 * 16.0, "in on the highway from the west")
		check(t2.drivable(t2.position), "on drivable road")
		m2.iso.zoom = 6.0
		await _wait(1.2)
		await _shot("2_gwam_in")
		# Square at speed: brakes, then out, and it's parked there
		t2.speed = 60.0
		await _hold(["interact"], 0.1)
		await _wait(1.5)
		check(not p2.driving and p2.state == p2.State.WALK, "Square brakes, then you get out")
		check(p2.position.distance_to(t2.position) < 1.6 * 16.0, "out the door beside it")
		check(story.truck_spot().distance_to(t2.position / 16.0) < 0.2, "parked where you left it")
		await _shot("3_gwam_parked")
		# and home: west off the 'Gwam
		p2.get_in()
		t2.position = (gw + Vector2(1.0, 0.0)) * 16.0
		t2.heading = PI
		t2.speed = 50.0
		Input.action_press("move_up")
		for i in 30:
			await _wait(0.1)
			if m2.drive_menu.visible:
				break
		Input.action_release("move_up")
		check(m2.drive_menu.visible, "driven it once: Skip the drive is offered")
		m2.drive_menu.close()
		m2.drive_menu.skip.emit()
		var m3 = await _next_main(m2)
		check(gs.at_home(), "west off the 'Gwam goes home")
		var t3 = m3.truck
		check(t3 != null and m3.overworld.player.driving, "home at the wheel")
		if t3:
			check(t3.position.distance_to(Vector2(ge[0]) * 16.0) < 7.0 * 16.0, "in on New Plainville from the east")
			m3.iso.zoom = 6.0
			await _wait(1.0)
			await _shot("4_home_in")

	# --- the save keeps where it's parked
	var d: Dictionary = story.to_dict()
	var was: Vector2 = story.truck_spot()
	story.truck_parked.clear()
	story.from_dict(d)
	check(story.truck_spot().distance_to(was) < 0.01, "the save keeps where it's parked")

	print("truck drive: %d failed" % fails)
	quit(1 if fails > 0 else 0)
