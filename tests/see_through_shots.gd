extends SceneTree
## Screenshots of the see-through circle the woods open around the angler.
##   godot -s tests/see_through_shots.gd   (saves to tests/screenshots/see_*.png)
## Deep in the woods, at a few zooms and camera turns, with the circle on and off.

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var clock = root.get_node("WorldClock")
	clock.season = 1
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
	ow.player.position = LakeMap.tile_center(_densest(ow.map, "T"))
	for setup in [[4.0, 0.0], [8.0, 0.0], [8.0, 2.2], [14.0, -1.6]]:
		iso.zoom = setup[0]
		iso.yaw = setup[1]
		await _settle()
		var tag := "z%02d_y%+.1f" % [int(setup[0]), setup[1]]
		await _shot("see_%s_on" % tag)
		iso.trees.set_process(false)
		for m in iso.trees._mats:
			m.set_shader_parameter("see_amount", 0.0)
		await _frames(3)
		await _shot("see_%s_off" % tag)
		iso.trees.set_process(true)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _settle() -> void:
	await create_timer(1.6).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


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
