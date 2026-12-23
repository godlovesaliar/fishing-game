extends SceneTree
## Traffic and the truck on Long Pond's Route 18: cars keep right, go around a parked truck,
## stop for one square across the road, edge over for one coming at them, and a bump stops
## both without anyone getting stuck.
##   godot -s tests/traffic_test.gd   (screenshots: tests/screenshots/traffic_*.png)

var fails := 0
var main: Node
var cars
var t
var t_s := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/traffic_" + n + ".png"))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


## Put the truck at `s` along the road, `r` tiles right of the middle, turned `yaw` from the way it runs.
func _put(s: float, r: float, yaw: float) -> void:
	t_s = s
	var at: Array = cars._pose({"dir": 1}, s, r, yaw)
	t.position = at[0] * 16.0
	t.heading = at[1]
	t.speed = 0.0


## One car alone, `back` tiles short of s.
func _only(dir: int, s: float, back: float) -> Dictionary:
	var got := {}
	for c in cars._cars:
		if got.is_empty() and c.dir == dir:
			got = c
			c.out = false
			c.s = s - back * dir
			c.lat = cars._half * 0.45
			c.speed = c.want
			for k in ["shock", "wait", "tailed", "yield_t", "yaw", "honk_t"]:
				c[k] = 0.0
			c.passing = false
			cars._place(c, false)
		else:
			c.out = true
			c.enter_t = 999.0
	return got


func _hits(c: Dictionary) -> bool:
	return cars.overlap(t.position / 16.0, t.heading, t.HALF_LEN / 16.0, t.HALF_W / 16.0, c.pos, c.heading, c.hl, c.hw)


## Runs `secs`, returning whether the car ever overlapped the truck.
func _watch(c: Dictionary, secs: float) -> bool:
	var hit := false
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
		if not c.out and _hits(c):
			if not hit:
				print("     touch: s %.2f lat %.2f yaw %.2f v %.1f passing %s" % [c.s - t_s, c.lat, c.yaw, c.speed, c.passing])
			hit = true
	return hit


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	root.get_node("WorldClock").minutes = 10.0 * 60.0
	story.truck = "ready"
	story.truck_at = &"long_pond"
	gs.unlocked_maps.append(&"long_pond")
	gs.map_id = &"long_pond"
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 600:
		await process_frame
		if main.truck != null and main.iso != null and main.iso.landmarks != null and main.iso.player_model:
			break
	if main.help.visible:
		main.help.close()
	t = main.truck
	for n in main.iso.landmarks.get_children():
		if n.get_script() == load("res://scripts/iso/traffic.gd"):
			cars = n
	check(cars != null and t != null, "Long Pond has traffic and the truck")
	if cars == null or t == null:
		quit(1)
		return
	main.overworld.player.get_in()
	main.iso.zoom = 7.0
	await _wait(0.5)
	var mid: float = cars._total * 0.45
	# right-hand side
	var c := _only(1, mid, 0.0)
	_put(mid + 60.0, 0.0, 0.0)
	await _wait(0.2)
	var d := Vector2.from_angle(c.heading)
	var centre: Array = cars._pose(c, c.s, 0.0, 0.0)
	check((c.pos - centre[0]).dot(Vector2(-d.y, d.x)) > 0.3, "drives on the right")
	# parked in the lane: waits, goes around
	_put(mid, cars._half * 0.45, 0.0)
	c = _only(1, mid, 14.0)
	var hit := await _watch(c, 4.5)
	print("     s %.1f lat %.2f v %.1f wait %.1f" % [c.s - mid, c.lat, c.speed, c.wait])
	await _shot("around")
	hit = await _watch(c, 5.0) or hit
	check(not hit and c.s > mid + 4.0, "goes around a truck stopped in its lane (%.1f past)" % (c.s - mid))
	check(absf(c.lat - cars._half * 0.45) < 0.1, "and back into its lane (%.2f)" % c.lat)
	# square across the road: stops, stays stopped, no touch
	_put(mid, 0.0, PI / 2.0)
	c = _only(1, mid, 14.0)
	hit = await _watch(c, 6.0)
	check(not hit and c.s < mid and c.speed < 0.2, "waits for a truck across the road (%.1f back)" % (mid - c.s))
	# nose to nose, stopped in its lane
	_put(mid, -cars._half * 0.45, 0.0)
	c = _only(-1, mid, 14.0)
	hit = await _watch(c, 10.0)
	check(not hit and c.s < mid - 4.0, "goes around one stopped facing it (%.1f past)" % (mid - c.s))
	# coming at it down the middle: edges over, no bump
	_put(mid - 20.0, 0.0, 0.0)
	c = _only(-1, mid, 14.0)
	t.speed = 60.0
	var most := 0.0
	var end := Time.get_ticks_msec() + 5000
	hit = false
	while Time.get_ticks_msec() < end:
		await process_frame
		var at: Array = cars._pose({"dir": 1}, clampf(float(cars._things[0].s) if not cars._things.is_empty() else mid, 0.0, cars._total), 0.0, 0.0)
		t.heading = at[1]
		t.position = at[0] * 16.0 + Vector2.from_angle(at[1]) * 0.1
		t.speed = 60.0
		most = maxf(most, c.lat)
		hit = hit or (not c.out and _hits(c))
	check(not hit and most > cars._half * 0.45 + 0.1, "edges over for a truck in the middle (to %.2f)" % most)
	# ram a stopped car from behind: both stop, then it drives off
	_put(mid - 6.0, cars._half * 0.45, 0.0)
	c = _only(1, mid, 0.0)
	c.shock = 3.0
	t.speed = 90.0
	var bumped := false
	for i in 240:
		await physics_frame
		if t.bump > 0.0 and not bumped:
			bumped = true
			await _shot("bump")
	check(bumped and absf(t.speed) < 25.0, "a bump stops the truck (%.0f)" % t.speed)
	hit = await _watch(c, 6.0)
	check(c.s > mid + 6.0, "and the car carries on (%.1f)" % (c.s - mid))
	# bumped, touching, dead stopped in front of it: it backs up and gets around
	_put(mid, cars._half * 0.45, 0.0)
	c = _only(1, mid, 2.15)
	c.speed = 0.0
	await _watch(c, 12.0)
	check(c.s > mid + 3.0, "gets around from right on your bumper (%.1f)" % (c.s - mid))
	# full traffic with the truck left in the lane: nobody stuck for good
	_put(mid, cars._half * 0.45, 0.0)
	for k in cars._cars.size():
		var e: Dictionary = cars._cars[k]
		e.out = false
		e.lat = cars._half * 0.45
		e.passing = false
		e.wait = 0.0
		e.speed = e.want
		e.s = mid - (10.0 + 6.0 * float(k / 2)) * int(e.dir)
	await _wait(12.0)
	await _shot("queue")
	await _wait(28.0)
	var stuck := 0
	for e in cars._cars:
		if not e.out and e.wait > 5.0:
			stuck += 1
			print("     stuck: dir %d s %.1f lat %.2f wait %.1f passing %s" % [e.dir, e.s - mid, e.lat, e.wait, e.passing])
	check(stuck == 0, "a queue each way clears (%d stuck)" % stuck)
	print("traffic: %d failed" % fails)
	quit(1 if fails > 0 else 0)
