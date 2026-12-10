extends SceneTree
## Screenshots of the isometric 3D prototype at several times of day and in
## each look, next to the 2D slice, for comparing the two directions.
##   godot -s tests/iso_shots.gd      (saves to tests/screenshots/)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	if OS.get_environment("ISO_NOPOST") != "":
		main.post.visible = false
	var only: String = OS.get_environment("ISO_LOOK")
	for look in [1, 0]:
		if only != "" and int(only) != look:
			continue
		main.set_look(look)
		for h in [5.5, 6.5, 12.0, 19.5, 23.0]:
			clock.minutes = h * 60.0
			await _frames(6)
			await _shot("iso_%s_%04.1f" % [main.LOOK_NAMES[look].to_lower().replace(" ", "_"), h])
	# the fishing view as a slice of the 3D lake, cast from the end of the dock
	main.set_look(1)
	var ow = main.overworld
	var map = ow.map
	var dock_end: Vector2i = map.player_start   # the shore start, next to open water
	var water_dir := _water_dir(map, dock_end)
	ow.player.position = LakeMap.tile_center(dock_end)
	clock.minutes = 6.5 * 60.0
	await _frames(5)
	main._on_cast_landed(ow.player.position, ow.player.position + water_dir * 140.0, false)
	await _frames(20)
	await _shot("iso_fishing_intro")
	for i in 60:   # reel a little so the lure dives and fish notice it
		Input.action_press("reel")
		await process_frame
	Input.action_release("reel")
	for h in [6.5, 12.0, 19.5, 23.0]:
		clock.minutes = h * 60.0
		await _frames(40)
		await _shot("iso_fishing_%04.1f" % h)
	var uw = main.underwater
	if not uw.fish.is_empty():
		clock.minutes = 7.5 * 60.0
		uw.biter = uw.fish[0]
		uw._start_fight()
		for i in 50:
			Input.action_press("reel")
			await process_frame
		await _shot("iso_fishing_fight")
		Input.action_release("reel")
	if uw.visible:
		uw._end({"result": "cancel"})
	await _frames(5)
	# and once from the boat, out on the lake
	clock.minutes = 12.0 * 60.0
	var out: Vector2 = ow.player.position + Vector2(40, -200)
	main._on_cast_landed(out, out + Vector2(-120, -60), true)
	await _frames(60)
	await _shot("iso_fishing_boat")
	if main.underwater.visible:
		main.underwater._end({"result": "cancel"})
	await _frames(5)
	main.set_view_3d(false)
	clock.minutes = 12.0 * 60.0
	await _frames(6)
	await _shot("iso_compare_2d_12.0")
	# the 2D side view at true scale: a long cast, then reeled most of the way in
	ow.player.position = LakeMap.tile_center(dock_end)
	main._on_cast_landed(ow.player.position, ow.player.position + water_dir * 140.0, false)
	await _frames(60)
	await _shot("side_2d_long_cast")
	for i in 240:
		Input.action_press("reel")
		await process_frame
	Input.action_release("reel")
	await _frames(30)
	await _shot("side_2d_reeled_in")
	if main.underwater.visible:
		main.underwater._end({"result": "cancel"})
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


## The open water direction from a shore tile: toward the deepest water within reach.
func _water_dir(map, from_tile: Vector2i) -> Vector2:
	var best := Vector2.UP
	var best_d := -1.0
	for dy in range(-9, 10):
		for dx in range(-9, 10):
			var t := from_tile + Vector2i(dx, dy)
			var r := Vector2(dx, dy).length()
			if r < 4.0 or r > 9.0 or not map.is_water(t):
				continue
			var d: float = map.depth_at_tile(t) - r * 0.05
			if d > best_d:
				best_d = d
				best = Vector2(dx, dy).normalized()
	return best
