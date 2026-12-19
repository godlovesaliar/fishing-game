extends SceneTree
## The banks in the fishing view, from five spots round the pond (tests/screenshots/).
##   godot -s tests/side_shots.gd
## Env: SEASON=0..3, HOUR=0..23, TAG=name for the files, OUT=another folder, ISO=1 adds the overhead view.
var tag := OS.get_environment("TAG") if OS.get_environment("TAG") != "" else "side"
var out := OS.get_environment("OUT") if OS.get_environment("OUT") != "" else ProjectSettings.globalize_path("res://tests/screenshots")

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var clock = root.get_node("WorldClock")
	if OS.get_environment("SEASON") != "":
		clock.season = int(OS.get_environment("SEASON")); clock.season_override = clock.season
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = (float(OS.get_environment("HOUR")) if OS.get_environment("HOUR") != "" else 10.0) * 60.0
	main.help.close()
	main.set_view_3d(true)
	main.set_look(1)
	var map = main.overworld.map
	var uw = main.underwater
	var pl = main.overworld.player
	print("start ", pl.position, " map ", map.width, "x", map.height)
	# bank spots: walkable land tiles next to water, spread over the map
	var spots := []
	for y in range(2, map.height - 2):
		for x in range(2, map.width - 2):
			var t := Vector2i(x, y)
			if not map.is_walkable(t) or map.is_water(t):
				continue
			for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0.8, 0.6), Vector2(-0.8, -0.6)]:
				var c := LakeMap.tile_center(t)
				var wet := 0
				for s in range(1, 7):
					if map.is_water(LakeMap.to_tile(c + d * s * LakeMap.TILE)):
						wet += 1
				if wet >= 6:
					spots.append([c, d, map.char_at(t)])
	print("spots ", spots.size())
	var n := 5
	for i in n:
		var s = spots[int((i + 0.5) / n * spots.size())]
		pl.position = s[0]
		if OS.get_environment("ISO") != "":
			main.iso.zoom = 7.0
			await _frames(60)
			await _shot("%s_%d_iso" % [tag, i])
		main._on_cast_landed(s[0], s[0] + s[1] * LakeMap.TILE * 5.0, false)
		await _frames(50)
		print(i, " ", s, " edge ", uw.edge_m)
		await _shot("%s_%d_a" % [tag, i])
		uw._end({"result": "cancel"})
		await _frames(4)
	quit()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
