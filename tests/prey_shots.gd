extends SceneTree
## Food in the side view: casts around the boat at dawn, lets the fish hunt for
## a few seconds, counts hunts and meals, and saves a screenshot of the busiest.
##   godot -s tests/prey_shots.gd      (saves to tests/screenshots/)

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
	clock.minutes = 6.5 * 60.0
	main.set_look(1)
	var uw = main.underwater
	var pop = main.population
	var kinds := {}
	for r in pop.prey:
		kinds[r.kind] = kinds.get(r.kind, 0) + 1
	print("prey records ", kinds)
	var origin: Vector2 = main.overworld.player.position + Vector2(40, -200)
	var total_hunts := 0
	var total_eaten := 0
	var best := 0
	for k in 6:
		main._on_cast_landed(origin, origin + Vector2.RIGHT.rotated(k * TAU / 6.0) * 150.0, true)
		await _frames(2)
		uw.phase = uw.Phase.SNAGGED   # keep the lure out of play so the cast lasts
		var start_n: int = uw.prey.items.size()
		var hunting := {}
		var guards := {}
		for i in 180:
			for f in uw.fish:
				if f.state == f.State.HUNT:
					hunting[f] = true
				if f.state == f.State.GUARD:
					guards[f] = true
			await process_frame
			if i == 90 and start_n > best and uw.visible and OS.get_environment("SHOTS") != "":
				best = start_n
				await _shot("prey_side")
		var eaten: int = start_n - uw.prey.items.size()
		print("cast %2d: fish %d, prey %d, hunters %d, eaten %d, chased off %d" % [k, uw.fish.size(), start_n, hunting.size(), eaten, guards.size()])
		total_hunts += hunting.size()
		total_eaten += eaten
		uw._end({"result": "cancel"})
		await _frames(2)
	print("hunters %d, eaten %d" % [total_hunts, total_eaten])
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
