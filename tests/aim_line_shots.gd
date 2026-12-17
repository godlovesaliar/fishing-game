extends SceneTree
## Aim icons and the cast line at the normal zoom and fully zoomed in.
##   godot -s tests/aim_line_shots.gd      (saves to tests/screenshots/)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.minutes = 12.0 * 60.0
	await _frames(5)
	main.help.close()
	clock.paused = true
	var ow = main.overworld
	var p = ow.player
	var map = ow.map
	p.position = LakeMap.tile_center(map.player_start)
	var dir := _water_dir(map, map.player_start)
	var tag := OS.get_environment("SHOT_TAG")
	for z in [12.0, 2.5]:
		main.iso.zoom = z
		main.iso.camera.size = z
		p.state = p.State.AIM
		p.aim_dir = dir
		for i in 30:
			p.power = 0.5
			await process_frame
		await _shot("aim_%s_zoom%04.1f" % [tag, z])
		p._flight_from = p.position + Vector2(0, -8)
		p._flight_to = p.position + dir * p.cast_distance(0.5)
		p.state = p.State.FLIGHT
		p._flight_t = 0.15
		await process_frame
		await _shot("flight_%s_zoom%04.1f" % [tag, z])
		p.state = p.State.WALK
		await _frames(3)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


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
