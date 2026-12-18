extends SceneTree
## Every drawn path on the map can be walked end to end, at full speed, with the angler's
## feet on it: no water, buildings or trees in the way, and no ground poking through.
##   godot --headless -s tests/path_test.gd
##   godot -s tests/path_test.gd -- --shots     (also saves tests/screenshots/path_*.png)

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	print("game up in %d ms" % (Time.get_ticks_msec() - t0))
	var map = main.overworld.map
	var player = main.overworld.player
	var iso = main.iso
	var LM = load("res://scripts/overworld/lake_map.gd")

	# the real triangles, by tile: the ground (shader material) and the ribbons (the mesh _build_lines adds)
	var ground := {}
	var ribbon := {}
	for n in iso.get_children():
		if n is MeshInstance3D and n.material_override is ShaderMaterial and n.material_override.shader.resource_path.ends_with("ground.gdshader"):
			_bucket(n.mesh.get_faces(), ground)
	_bucket(iso.lines_mesh.mesh.get_faces(), ribbon)
	check(not ground.is_empty() and not ribbon.is_empty(), "found the ground and the path meshes")

	for li in map.lines.size():
		var ln: Dictionary = map.lines[li]
		var pts: PackedVector2Array = LM.curve(ln.points, 0.1)
		var blocked := []
		var slow := 0
		var feet_off := 0.0      # the angler's height against the path that's drawn under him
		var poke := -INF         # ground above the drawn path, anywhere across it
		var under := 0           # path under the pond's surface
		var missing := 0
		for i in pts.size():
			var p := pts[i]
			if p.x < 0.5 or p.y < 0.5 or p.x > map.width - 0.5 or p.y > map.height - 0.5:
				continue
			var at_end: bool = i < 5 or i > pts.size() - 6
			if not player._feet_ok(p * 16.0) and not at_end:
				blocked.append(p)
			if map.walk_mult_at(p * 16.0) < 1.0:
				slow += 1
			var side := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized().orthogonal() * float(ln.width) * 0.5
			for k in [-0.9, -0.45, 0.0, 0.45, 0.9]:
				var q: Vector2 = p + side * k
				var rh := _top(ribbon, q)
				if rh == -INF:
					missing += 0 if at_end else 1
					continue
				poke = maxf(poke, _top(ground, q) - rh)
				feet_off = maxf(feet_off, absf(iso.surface_h(q.x, q.y) - rh))
				if rh < 0.02:
					under += 1
		var what := "%s path %d from (%.0f, %.0f)" % [ln.kind, li, ln.points[0].x, ln.points[0].y]
		check(blocked.is_empty(), "%s: nothing in the way %s" % [what, blocked.slice(0, 3) if blocked else ""])
		check(slow == 0, "%s: full walking speed" % what)
		check(feet_off < 0.01 and missing == 0, "%s: feet on the path (off by %.3f, %d gaps)" % [what, feet_off, missing])
		check(poke < 0.0, "%s: no ground through it (%.3f)" % [what, poke])
		check(under == 0, "%s: above the water" % what)

	var on_path := 0
	for t in iso.trees.tree_spots:
		for s: Vector2 in iso.trees.tree_spots[t]:
			if map.path_at(s, 0.25) >= 0:
				on_path += 1
	check(on_path == 0, "no trees on the paths (%d)" % on_path)

	if OS.get_cmdline_user_args().has("--shots"):
		await _shots(main)
	print("path test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails else 0)


func _bucket(faces: PackedVector3Array, into: Dictionary) -> void:
	for i in range(0, faces.size(), 3):
		var tri := [faces[i], faces[i + 1], faces[i + 2]]
		var lo: Vector3 = faces[i].min(faces[i + 1]).min(faces[i + 2])
		var hi: Vector3 = faces[i].max(faces[i + 1]).max(faces[i + 2])
		for y in range(floori(lo.z), floori(hi.z) + 1):
			for x in range(floori(lo.x), floori(hi.x) + 1):
				var t := Vector2i(x, y)
				if not into.has(t):
					into[t] = []
				into[t].append(tri)


## Highest triangle over a point, or -INF.
func _top(tris: Dictionary, q: Vector2) -> float:
	var best := -INF
	for tri: Array in tris.get(Vector2i(floori(q.x), floori(q.y)), []):
		var a: Vector3 = tri[0]
		var u: Vector3 = tri[1] - a
		var v: Vector3 = tri[2] - a
		var d := u.x * v.z - u.z * v.x
		if absf(d) < 0.0000001:
			continue
		var px := q.x - a.x
		var pz := q.y - a.z
		var s := (px * v.z - pz * v.x) / d
		var t := (u.x * pz - u.z * px) / d
		if s >= -0.0001 and t >= -0.0001 and s + t <= 1.0002:
			best = maxf(best, a.y + u.y * s + v.y * t)
	return best


func _shots(main) -> void:
	var dir := ProjectSettings.globalize_path("res://tests/screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	main.help.close()
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	var spots := {"point": Vector2(56.5, 162.45), "shore": Vector2(59.4, 158.2), "shore2": Vector2(62.6, 152.6), "west": Vector2(47.3, 199.0),
			"pools": Vector2(58.2, 205.0), "woods": Vector2(68.0, 159.0), "shop": Vector2(73.5, 146.4), "church": Vector2(89.5, 203.0),
			"culvert": Vector2(65.5, 134.5), "deer": Vector2(157.5, 98.0)}
	for n in spots:
		main.overworld.player.position = spots[n] * 16.0
		main.iso._cam_target = Vector3(spots[n].x, 0, spots[n].y)
		main.iso.zoom = 5.0 if n != "church" else 9.0
		var until := Time.get_ticks_msec() + 900
		while Time.get_ticks_msec() < until:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(dir.path_join("path_%s.png" % n))
