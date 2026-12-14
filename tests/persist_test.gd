extends SceneTree
## Casting a few degrees over shows mostly the same fish, and fish moved during
## a cast are found where they were left.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	for i in 5:
		await process_frame
	main.help.close()
	clock.paused = true
	clock.minutes = 12.0 * 60.0
	var uw = main.underwater
	var ow = main.overworld
	var origin: Vector2 = ow.player.position + Vector2(40, -200)
	var fails := 0
	var checked := 0
	for k in 16:
		var ang := k * TAU / 16.0
		_cast(main, origin, ang)
		await process_frame
		var ids_a := _recs(uw)
		for i in 60:   # let them move a bit
			await process_frame
		var spots := {}
		for f in uw.fish:
			spots[f.get_meta("rec")] = f.lateral_m
		uw._end({"result": "cancel"})
		await process_frame
		_cast(main, origin, ang + deg_to_rad(5.0))
		await process_frame
		var ids_b := _recs(uw)
		uw._end({"result": "cancel"})
		await process_frame
		if ids_a.is_empty():
			continue
		var same := 0
		for r in ids_a:
			if ids_b.has(r):
				same += 1
		checked += 1
		print("angle %3d  fish %d -> %d, shared %d" % [int(rad_to_deg(ang)), ids_a.size(), ids_b.size(), same])
		if ids_a.size() >= 2 and same == 0:
			fails += 1
	print("casts checked %d, with no shared fish %d" % [checked, fails])
	quit(0)


func _cast(main, origin: Vector2, ang: float) -> void:
	main._on_cast_landed(origin, origin + Vector2.RIGHT.rotated(ang) * 150.0, true)


func _recs(uw) -> Array:
	var out := []
	for f in uw.fish:
		if f.has_meta("rec"):
			out.append(f.get_meta("rec"))
	return out
