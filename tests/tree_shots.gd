extends SceneTree
## Screenshots of the woods for judging the tree models, plus rough render cost.
##   godot -s tests/tree_shots.gd      (saves to tests/screenshots/trees_*.png)
## TREE_SEASON=0..3 picks the season (default: all four, one after another).
## TREE_TAG=name adds a tag to the file names (for before / after pairs).

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var tag := OS.get_environment("TREE_TAG")
	if tag != "":
		tag = "_" + tag
	var seasons := [1, 2, 3, 0]
	if OS.get_environment("TREE_SEASON") != "":
		seasons = [int(OS.get_environment("TREE_SEASON"))]
	var clock = root.get_node("WorldClock")
	for season in seasons:
		clock.season = season
		clock.season_override = clock.season   # (main.gd keeps the season to the calendar otherwise)
		var main = load("res://scenes/main/main.tscn").instantiate()
		root.add_child(main)
		clock.set_weather(&"sunny")
		await _frames(5)
		main.help.close()
		clock.paused = true
		clock.minutes = 10.5 * 60.0
		var ow = main.overworld
		var iso = main.iso
		var map = ow.map
		var sname: String = ["spring", "summer", "fall", "winter"][season]
		var spots := {"start": map.player_start, "cedar": _densest(map, "C"), "woods": _densest(map, "T")}
		var quick := OS.get_environment("TREE_QUICK") != ""      # just the close look at the woods
		for key in spots:
			ow.player.position = LakeMap.tile_center(spots[key])
			for z in [4.0, 9.0, 16.0]:
				if (key != "start" and z > 10.0) or (quick and (key != "woods" or z > 5.0)):
					continue
				iso.zoom = z
				await _settle()
				await _shot("trees%s_%s_%s_z%02d" % [tag, sname, key, int(z)])
				if season == seasons[0] and not quick:
					await _cost("%s z%d" % [key, int(z)])
		if OS.get_environment("TREE_LOD") != "":
			# both levels of detail from the same spot, to check the switch doesn't show
			ow.player.position = LakeMap.tile_center(spots["start"])
			iso.zoom = 8.5
			await _settle()
			iso.trees.set_process(false)
			for l in 2:
				iso.trees._show(l)
				await _frames(4)
				await _shot("trees%s_%s_lod%d" % [tag, sname, l])
			# and halfway through the cross-fade between them
			iso.trees._show(0)
			for n in iso.trees._levels[1]:
				n.visible = true
			iso.trees._mats[0].set_shader_parameter("dither_to", 0.5)
			iso.trees._mats[1].set_shader_parameter("dither_from", 0.5)
			await _frames(4)
			await _shot("trees%s_%s_lodmix" % [tag, sname])
			iso.trees._show(1)
			iso.trees.set_process(true)
		if season == seasons[0] and not quick:
			# turned around, so the far side of the trees gets a look too
			iso.yaw = 2.2
			iso.zoom = 6.0
			await _settle()
			await _shot("trees%s_%s_woods_turned" % [tag, sname])
		main.queue_free()
		await _frames(3)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Long enough for the camera to finish gliding to a new spot or zoom (frames fly by with vsync off).
func _settle() -> void:
	await create_timer(1.6).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


func _cost(label: String) -> void:
	var t0 := Time.get_ticks_usec()
	await _frames(120)
	var ms := (Time.get_ticks_usec() - t0) / 120000.0
	print("COST %-12s %.2f ms/frame  %d tris  %d draws" % [label, ms,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])


## The walkable tile with the most `ch` tiles around it.
func _densest(map, ch: String) -> Vector2i:
	var best: Vector2i = map.player_start
	var best_n := -1
	for y in range(0, map.height, 2):
		for x in range(0, map.width, 2):
			var t := Vector2i(x, y)
			if not map.is_walkable(t) or map.is_water(t):
				continue
			var n := 0
			for dy in range(-6, 7):
				for dx in range(-6, 7):
					if map.char_at(t + Vector2i(dx, dy)) == ch:
						n += 1
			if n > best_n:
				best_n = n
				best = t
	return best
