extends SceneTree
## The pond's ambience: which beds play by hour, season and weather, the places you
## hear (riffle, vernal pool, fire), and that it all goes quiet on the title.
##   godot --headless -s tests/ambience_test.gd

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
	var amb = root.get_node("Ambience")
	var clock = root.get_node("WorldClock")
	var gs = root.get_node("GameState")
	var hb = root.get_node("HomeBase")
	clock.paused = true

	_expect(amb._beds.size() == 8, "eight beds load (%s)" % ", ".join(amb._beds.keys()))
	_expect(amb._shots.size() == 10, "ten one-shots load")
	_expect(amb._water_spots.size() >= 1 and amb._pools.size() >= 1, "the map gives moving water (%d) and vernal pools (%d)" % [amb._water_spots.size(), amb._pools.size()])

	# put the angler somewhere quiet: far from the riffle, pools and any fire
	var far := Vector2(-500, -500)
	amb.update(far, false)
	clock.weather = &"sunny"
	for row in [[1, 6.0, "summer dawn"], [1, 12.0, "summer noon"], [1, 23.0, "summer night"], [0, 23.0, "spring night"], [3, 12.0, "winter noon"], [3, 23.0, "winter night"]]:
		clock.season = row[0]
		clock.minutes = row[1] * 60.0
		var l: Dictionary = amb.levels()
		var bits: Array[String] = []
		for k in l:
			if float(l[k]) > 0.001:
				bits.append("%s %.2f" % [String(k).substr(4), l[k]])
		print("  %-13s %s" % [row[2], ", ".join(bits)])
	clock.season = 1
	clock.minutes = 6.0 * 60.0
	var dawn: Dictionary = amb.levels()
	clock.minutes = 12.0 * 60.0
	var noon: Dictionary = amb.levels()
	clock.minutes = 23.0 * 60.0
	var night: Dictionary = amb.levels()
	_expect(dawn.amb_day_birds > noon.amb_day_birds and noon.amb_day_birds > night.amb_day_birds, "birds: dawn chorus > midday > night")
	_expect(night.amb_night_insects > 0.3 and noon.amb_night_insects < 0.01, "summer insects at night, not at noon")
	_expect(night.amb_frogs > noon.amb_frogs, "frogs at night")
	clock.season = 0
	var spring_night: Dictionary = amb.levels()
	_expect(spring_night.amb_frogs > night.amb_frogs, "spring nights have more frogs than summer ones")
	clock.season = 3
	var winter: Dictionary = amb.levels()
	_expect(winter.amb_night_insects == 0.0 and winter.amb_frogs == 0.0, "winter nights: no insects or frogs")
	clock.season = 1
	_expect(noon.amb_stream == 0.0 and noon.amb_lapping == 0.0 and noon.amb_rain == 0.0 and noon.amb_wind == 0.0, "away from the water on a fine day: no stream, lapping, rain or wind")

	clock.weather = &"rain"
	_expect(amb.levels().amb_rain > 0.3, "rain bed in the rain")
	clock.weather = &"cold_front"
	_expect(amb.levels().amb_wind > 0.3, "wind on a cold front")
	clock.weather = &"sunny"

	amb.update(amb._water_spots[0], false)
	_expect(amb.levels().amb_stream > 0.6, "standing at the riffle you hear it")
	amb.update(amb._water_spots[0] + Vector2(20, 0), false)
	_expect(amb.levels().amb_stream == 0.0, "20 tiles off it's gone")
	amb.update(far, true)
	_expect(amb.levels().amb_lapping > 0.1, "water laps the hull in a boat")

	# a lit fire
	hb.fire_tile = Vector2i(10, 10)
	hb.fire_until = root.get_node("Camp").now_abs() + 120.0
	amb.update(Vector2(11, 10), false)
	_expect(amb.levels().amb_fire > 0.4, "a lit fire crackles beside you")
	amb.update(Vector2(30, 10), false)
	_expect(amb.levels().amb_fire == 0.0, "but not from across the pond")
	hb.fire_tile = Vector2i(-1, -1)

	# it actually plays, and stops on the title
	gs.show_title = false
	clock.minutes = 6.0 * 60.0
	for i in 30:
		await process_frame
	var playing: Array[String] = []
	for k in amb._beds:
		if amb._beds[k].playing:
			playing.append(String(k))
	_expect(playing.has("amb_day_birds"), "beds play in game (%s)" % ", ".join(playing))
	amb.play("fish_jump", 0.5)
	_expect(amb._pool.any(func(p): return p.playing), "a one-shot plays")
	gs.show_title = true
	await process_frame
	_expect(amb._mode == "off", "the title turns it off")

	print("\nambience test: %s" % ("PASS" if errors.is_empty() else "FAIL: " + ", ".join(errors)))
	quit(0 if errors.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		errors.append(what)
