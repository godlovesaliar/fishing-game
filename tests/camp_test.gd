extends SceneTree
## Camping, energy and hunger, and gathering bait on Turner Pond.
##   godot --headless -s tests/camp_test.gd

var errors: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.help.close()
	var camp = root.get_node("Camp")
	var clock = root.get_node("WorldClock")
	var gs = root.get_node("GameState")
	var map = main.overworld.map
	var p = main.overworld.player

	# energy is gentle: tired casts are shorter but never below 70%
	camp.energy = 100.0
	var full: float = p.cast_distance(1.0)
	camp.energy = 0.0
	var tired: float = p.cast_distance(1.0)
	_expect(tired < full and tired >= full * 0.69, "tired casts are shorter, but at least 70%% (%.0f vs %.0f px)" % [tired, full])
	camp.set_enabled(false)
	_expect(is_equal_approx(p.cast_distance(1.0), full), "turning energy off restores full casts")
	camp.set_enabled(true)

	# find a campsite: the sand-pit site on this map
	var site := Vector2i(-1, -1)
	for y in map.height:
		var i: int = map.chars[y].find("K")
		if i >= 0:
			site = Vector2i(i, y)
	_expect(site.x >= 0 and camp.can_camp_on(map, site), "the sand pit is a place to camp")
	_expect(not camp.can_camp_on(map, map.boat_start), "you can't camp on the water")
	camp.pitch(site)
	await process_frame
	var tent := false
	for c in main.iso.home._built.get_children():
		if c.find_child("Tent_Canvas", true, false) != null or (c is MeshInstance3D and (c as MeshInstance3D).mesh is PrismMesh):
			tent = true
	_expect(camp.has_camp() and tent, "the tent goes up in the 3D world (fires are built and lit separately now)")

	# sleep to dawn: clock jumps, energy comes back
	camp.energy = 20.0
	clock.minutes = 21.0 * 60.0
	var day0: int = clock.day
	var hours: float = camp.sleep_until("dawn")
	_expect(clock.day == day0 + 1 and absf(clock.minutes - 5.5 * 60.0) < 1.0, "sleeping until dawn wakes you at 5:30 the next day")
	_expect(camp.energy > 60.0 and hours > 8.0, "a night's sleep restores energy (%.0f%%)" % camp.energy)

	# cook a kept fish for the well-fed bonus
	gs.gear[&"cook_kit"] = 1
	gs.creel.append({"species": "yellow_perch", "weight": 0.8, "length": 9.0, "lure": "Nightcrawlers"})
	var before: float = p.cast_distance(1.0)
	camp.cook(gs.creel.size() - 1)
	_expect(camp.is_well_fed() and p.cast_distance(1.0) > before, "cooking a kept fish makes you well fed (longer casts)")

	# bait: worms on grass, a minnow trap that fills over time
	var worms: int = gs.lure_count(&"nightcrawlers")
	clock.minutes = 22.0 * 60.0
	camp.dig_worms()
	_expect(gs.lure_count(&"nightcrawlers") > worms, "digging at night turns up nightcrawlers")
	var bank := _water_edge(map)
	_expect(bank.x >= 0, "found a bank by shallow water to set a trap")
	camp.set_trap(bank)
	_expect(camp.traps.is_empty(), "no trap to set until you buy one")
	gs.gear[&"minnow_trap"] = 1
	camp.set_trap(bank)
	_expect(camp.traps.size() == 1 and camp.traps_loose() == 0, "minnow trap set")
	var shiners: int = gs.lure_count(&"shiners")
	clock.advance(6.0 * 60.0)
	camp.check_trap(0, main.map_data.trap_bait)
	_expect(gs.lure_count(&"shiners") > shiners and camp.traps.is_empty(), "after six hours the trap holds golden shiners")

	# camp and traps survive a save and load
	camp.set_trap(bank)
	gs.save_game()
	camp.pack_up()
	camp.traps.clear()
	gs.load_game()
	_expect(camp.camp_tile == site and camp.traps.size() == 1, "camp and traps are saved")

	print("\ncamp test: %s" % ("PASS" if errors.is_empty() else "FAIL: " + ", ".join(errors)))
	quit(0 if errors.is_empty() else 1)


func _water_edge(map) -> Vector2i:
	var s: Vector2i = map.player_start
	for r in range(1, 20):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := s + Vector2i(dx, dy)
				if map.is_water(t) or not map.is_walkable(t):
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if map.is_water(t + d) and map.depth_at_tile(t + d) <= 1.8:
						return t
	return Vector2i(-1, -1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		errors.append(what)
