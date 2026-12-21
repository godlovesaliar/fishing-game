extends SceneTree
## Night drive: headlights on the road, front wheels turned.  godot -s tests/truck_lights_shots.gd
var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("drive_lights_" + n + ".png")))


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
	clock.minutes = 22.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.truck = "ready"
	story.truck_at = &"turner_pond"
	story.changed.emit()
	await _wait(0.5)
	var p = main.overworld.player
	var t = main.truck
	p.get_in()
	var ge: Array = story.TRUCK_GATES[&"turner_pond"]["east"]
	t.position = (Vector2(ge[0]) + Vector2(-30.0, 8.0)) * 16.0
	t.heading = -float(ge[1])
	main.iso.zoom = 5.0
	Input.action_press("move_up")
	Input.action_press("move_left")
	await _wait(1.6)
	await _shot("1_night")
	Input.action_release("move_up")
	Input.action_release("move_left")
	var props = main.iso.truck_props
	check(props._wheels.size() == 4, "four wheels")
	check(absf(props._wheels[0][0].rotation.y) > 0.05, "front wheels steer (%.2f)" % props._wheels[0][0].rotation.y)
	check(props._light > 0.5, "headlights on at night (%.2f)" % props._light)
	print("truck lights: %d failed" % fails)
	quit(1 if fails > 0 else 0)
