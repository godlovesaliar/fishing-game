extends SceneTree
## The drive between Turner and the 'Gwam (a route map): east off Turner onto Route 6 at
## the wheel, the trip's events rolled, a bait stand and a find at the pull-offs, a flat
## tire to change, east off the route into the 'Gwam. Driven once, heading home offers
## Skip the drive, which goes straight to Turner on the card.
##   godot -s tests/route_drive_test.gd   (screenshots: tests/screenshots/drive_route_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("drive_route_" + n + ".png")))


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
	story.on_asked_jon_boat()
	story.changed.emit()
	await _wait(0.5)
	var p = main.overworld.player
	var t = main.truck
	p.get_in()
	var ge: Array = story.TRUCK_GATES[&"turner_pond"]["east"]
	t.position = (Vector2(ge[0]) + Vector2(-3.0, 1.0)) * 16.0
	t.heading = -float(ge[1]) + PI
	t.speed = 80.0
	Input.action_press("move_up")
	var m2 = await _next_main(main)
	Input.action_release("move_up")
	check(gs.map_id == &"route_turner_gwam", "east off Turner goes onto the route")
	var t2 = m2.truck
	var p2 = m2.overworld.player
	check(t2 != null and p2.driving, "on the route at the wheel")
	if t2 == null:
		print("route drive: %d failed" % (fails + 1))
		quit(1)
		return
	check(t2.position.x < 20.0 * 16.0, "in at the west end (%.0f)" % (t2.position.x / 16.0))
	check(story.trip.get("route", "") == "route_turner_gwam" and not story.trip.events.is_empty(), "the trip's events rolled (%s)" % str(story.trip.get("events")))
	check(t2.drivable(t2.position), "on drivable road")
	m2.iso.zoom = 6.0
	await _wait(1.0)
	await _shot("1_in")
	# --- a known trip: bait stand at pull-off 0, a hubcap at 1, a flat partway
	story.trip = {"route": "route_turner_gwam", "events": [{"kind": "bait_stand", "slot": 0, "done": false},
		{"kind": "find", "slot": 1, "done": false}, {"kind": "flat_tire", "slot": -1, "done": false}],
		"flat_x": 60.0, "flat": false, "fixed": false, "weather": ""}
	story.changed.emit()
	var pulls := []
	for sp in m2.overworld.map.spots:
		if sp.kind == "pulloff":
			pulls.append(sp)
	check(pulls.size() >= 2, "the route has pull-offs (%d)" % pulls.size())
	# flat
	t2.position = Vector2(55.0, t2.position.y / 16.0) * 16.0
	t2.speed = 60.0
	Input.action_press("move_up")
	await _wait(2.5)
	Input.action_release("move_up")
	check(bool(story.trip.flat) and t2.flat, "the tire blows partway (%.0f)" % (t2.position.x / 16.0))
	await _hold(["interact"], 0.1)
	await _wait(2.0)
	check(not p2.driving, "pull over and get out")
	p2.position = t2.door_spot()
	var a: Dictionary = p2.world_action.call()
	check(a.get("kind") == "truck_tire", "beside it Square is Change tire (%s)" % a.get("kind"))
	var m0: float = clock.minutes
	m2._world_do(a)
	await _wait(4.5)
	check(bool(story.trip.fixed) and not t2.flat, "spare on")
	check(clock.minutes - m0 >= 14.0, "it took a quarter hour (%.0f)" % (clock.minutes - m0))
	# bait stand
	var c0: Vector2 = story.route_stand_at(pulls[0])
	p2.position = (c0 + Vector2(0.0, 0.5)) * 16.0
	a = p2.world_action.call()
	check(a.get("kind") == "route_bait_stand", "at pull-off 0: the bait stand (%s)" % a.get("kind"))
	m2.iso.zoom = 4.0
	await _wait(0.6)
	await _shot("2_bait_stand")
	gs.add_cash(10)
	var cash0: int = gs.cash
	var sh0: int = gs.lure_count(&"shiners")
	m2._world_do(a)
	check(gs.cash == cash0 - 3 and gs.lure_count(&"shiners") == sh0 + 6, "bought six shiners for $3")
	# find
	var c1: Vector2 = story.route_stand_at(pulls[1])
	p2.position = (c1 + Vector2(0.0, 0.5)) * 16.0
	a = p2.world_action.call()
	check(a.get("kind") == "route_find", "at pull-off 1: something on the shoulder (%s)" % a.get("kind"))
	m2._world_do(a)
	check(story.found.has("hubcap"), "picked up the hubcap")
	# --- east off the route: the 'Gwam
	p2.get_in()
	var gre: Array = story.TRUCK_GATES[&"route_turner_gwam"]["east"]
	t2.position = (Vector2(gre[0]) + Vector2(-2.0, 0.0)) * 16.0
	t2.heading = -float(gre[1]) + PI
	t2.speed = 60.0
	Input.action_press("move_up")
	var m3 = await _next_main(m2)
	Input.action_release("move_up")
	check(gs.map_id == &"agawam_mill_pond", "east off the route reaches the 'Gwam")
	check(m3.truck != null and m3.overworld.player.driving, "rolling in at the wheel")
	check(story.flag("drove_route_turner_gwam"), "the route counts as driven")
	# --- home: driven before, so Skip the drive is offered
	var t3 = m3.truck
	var gw: Vector2 = story.TRUCK_GATES[&"agawam_mill_pond"]["west"][0]
	t3.position = (gw + Vector2(1.0, 0.0)) * 16.0
	t3.heading = PI
	t3.speed = 50.0
	Input.action_press("move_up")
	for i in 30:
		await _wait(0.1)
		if m3.drive_menu.visible:
			break
	Input.action_release("move_up")
	check(m3.drive_menu.visible, "west off the 'Gwam: the drive menu (driven before)")
	await _shot("3_drive_menu")
	m3.drive_menu.close()
	m3.drive_menu.skip.emit()
	var m4 = await _next_main(m3)
	var skip_ok: bool = gs.at_home()
	check(skip_ok, "Skip the drive goes straight home")
	if m4 and m4.truck:
		check(m4.overworld.player.driving, "home at the wheel")
	print("route drive: %d failed" % fails)
	quit(1 if fails > 0 else 0)
