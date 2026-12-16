extends SceneTree
## Drives the jon boat right round the West pond's big island (including the narrow
## back channel) and fails if it gets stuck anywhere.
##   godot --headless -s tests/boat_nav_test.gd

const ISLAND_TILE := Vector2i(24, 160)   # middle of the big island on Turner Pond


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.help.close()
	var ow = main.overworld
	var map: LakeMap = ow.map
	var boat = ow.boat
	var p = ow.player
	# Waypoints: for each angle round the island, the open water tile nearest the island
	# that still has a tile of water either side (the line a person would steer).
	var center := LakeMap.tile_center(ISLAND_TILE)
	var points: Array[Vector2] = []
	for i in 16:
		var dir := Vector2.from_angle(TAU * i / 16.0)
		for r in range(4, 60):
			var t := LakeMap.to_tile(center + dir * r * LakeMap.TILE)
			if _open(map, t):
				points.append(LakeMap.tile_center(t) + dir * LakeMap.TILE)
				break
	boat.position = points[0]
	p.position = boat.position + Vector2(0, 18)
	p.in_boat = true
	p.state = 1   # Player.State.BOAT
	var ok := true
	for k in points.size() + 1:
		var target: Vector2 = points[(k + 1) % points.size()]
		var stuck_t := 0.0
		var last := boat.position as Vector2
		var t := 0.0
		while boat.position.distance_to(target) > 24.0 and t < 20.0:
			var dt := 1.0 / 60.0
			boat.drive(dt, (target - boat.position).normalized())
			t += dt
			stuck_t = stuck_t + dt if boat.position.distance_to(last) < 0.05 else 0.0
			last = boat.position
			if stuck_t > 2.0:
				break
		if boat.position.distance_to(target) > 24.0:
			print("  FAIL stuck near tile %s heading for %s" % [LakeMap.to_tile(boat.position), LakeMap.to_tile(target)])
			ok = false
			break
	print("  %s boat circles the West pond island (%d waypoints)" % ["ok  " if ok else "FAIL", points.size()])
	# Then drive from the launch to the far corners of the pond along a water path:
	# through the Shawmut culvert, up the north arm, into the Swimming Hole, down to the dam.
	var goals := {"north arm": Vector2i(105, 60), "east arm": Vector2i(140, 140), "Swimming Hole": Vector2i(60, 182), "dam pool": Vector2i(40, 215)}
	for name in goals:
		boat.position = LakeMap.tile_center(map.boat_start)
		boat.speed = 0.0
		var path := _water_path(map, map.boat_start, goals[name])
		if path.is_empty():
			print("  FAIL no water path to the %s" % name)
			ok = false
			continue
		var reached := await _follow(boat, path)
		print("  %s boat reaches the %s (%d tiles)" % ["ok  " if reached else "FAIL", name, path.size()])
		ok = ok and reached
	print("\nboat test: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


func _follow(boat, path: Array) -> bool:
	var i := 0
	var stuck_t := 0.0
	var last: Vector2 = boat.position
	var t := 0.0
	while i < path.size() and t < 240.0:
		var target := LakeMap.tile_center(path[i])
		if boat.position.distance_to(target) < 20.0:
			if i == path.size() - 1:
				break
			i = mini(i + 4, path.size() - 1)
			continue
		var dt := 1.0 / 60.0
		boat.drive(dt, (target - boat.position).normalized())
		t += dt
		stuck_t = stuck_t + dt if boat.position.distance_to(last) < 0.05 else 0.0
		last = boat.position
		if stuck_t > 3.0:
			print("    stuck at tile %s" % LakeMap.to_tile(boat.position))
			return false
	return boat.position.distance_to(LakeMap.tile_center(path[-1])) < 40.0


## Shortest water path, keeping a tile off the shore where it can (as a person steers).
func _water_path(map: LakeMap, from: Vector2i, to: Vector2i) -> Array:
	var cost := {from: 0.0}
	var prev := {}
	var open: Array = [from]
	while not open.is_empty():
		open.sort_custom(func(a, b): return cost[a] < cost[b])
		var cur: Vector2i = open.pop_front()
		if cur == to:
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + d
			if not map.is_water(n) or map.depth_at_tile(n) < 0.5:
				continue
			var c: float = cost[cur] + (1.0 if _open(map, n) else 6.0)
			if not cost.has(n) or c < cost[n]:
				cost[n] = c
				prev[n] = cur
				open.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	while path[0] != from:
		path.push_front(prev[path[0]])
	return path


func _open(map: LakeMap, t: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not map.is_water(t + Vector2i(dx, dy)) or map.depth_at_tile(t + Vector2i(dx, dy)) < 0.5:
				return false
	return true
