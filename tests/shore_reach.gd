extends SceneTree
## How much of a lake's shore you can get to on foot and in the truck.
##   MAP=turner_pond godot --headless -s tests/shore_reach.gd

const DIRS := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var id := OS.get_environment("MAP")
	gs.new_game()
	gs.reset_progress()
	story.begin()
	gs.map_id = StringName(id if id != "" else "turner_pond")
	story.truck = "ready"
	story.truck_at = gs.map_id
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 2000:
		await process_frame
		if main.truck != null and main._loaded != null and main.iso != null and main.iso.player_model != null:
			break
	var map = main.overworld.map
	var p = main.overworld.player
	var t = main.truck
	p.truck = null
	var shore: Array = []
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			if map.is_water(c) and not map.is_walkable(c):
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if map.in_bounds(c + d) and not map.is_water(c + d) and map.char_at(c + d) != "D":
						shore.append(c)
						break
	for waders in [false, true]:
		gs.worn = {"legs": &"waders"} if waders else {}
		var seen := _walk(p, Vector2i(p.position / 8.0))
		var n := 0
		var land := 0
		var land_ok := 0
		for c in shore:
			if range(4).any(func(k): return seen.has(c * 2 + Vector2i(k & 1, k >> 1))):
				n += 1
		var wet := 0
		var pond := 0
		for y in map.height:
			for x in map.width:
				var c := Vector2i(x, y)
				var got: bool = range(4).any(func(k): return seen.has(c * 2 + Vector2i(k & 1, k >> 1)))
				if map.is_walkable(c):
					land += 1
					land_ok += int(got)
				elif map.is_water(c):
					pond += 1
					wet += int(got)
		print("%s waders=%s: shore %d/%d, land %d/%d, water %d/%d" % [gs.map_id, waders, n, shore.size(), land_ok, land, wet, pond])
	gs.worn = {}
	t.towing = false
	var start := Vector2i(t.position / 16.0)
	var got := {}
	var q: Array = []
	for h in 8:
		q.append(Vector3i(start.x, start.y, h))
	var seen2 := {}
	while not q.is_empty():
		var s: Vector3i = q.pop_back()
		if seen2.has(s):
			continue
		seen2[s] = true
		got[Vector2i(s.x, s.y)] = true
		for dh in [-1, 0, 1]:
			var h := posmod(s.z + dh, 8)
			for sg in [1, -1]:
				var to: Vector2i = Vector2i(s.x, s.y) + DIRS[h] * sg
				var k := Vector3i(to.x, to.y, h)
				if not seen2.has(k) and map.in_bounds(to) and t.fits((Vector2(to) + Vector2(0.5, 0.5)) * 16.0, h * PI / 4.0):
					q.append(k)
	var near := 0
	var in_water := 0
	for c in shore:
		var ok := false
		for y in range(-1, 2):
			for x in range(-1, 2):
				ok = ok or got.has(c + Vector2i(x, y))
		near += int(ok)
	for c in got:
		in_water += int(map.is_water(c))
	print("%s truck: spots %d, within a tile of the shore %d/%d, in the water %d" % [gs.map_id, got.size(), near, shore.size(), in_water])
	quit()


func _walk(p, from: Vector2i) -> Dictionary:
	var seen := {from: true}
	var q: Array = [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and p.map.in_bounds(Vector2i(floori(n.x / 2.0), floori(n.y / 2.0))) and p._feet_ok(Vector2(n) * 8.0 + Vector2(4, 2)):
				seen[n] = true
				q.append(n)
	return seen
