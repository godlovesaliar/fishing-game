extends SceneTree
## Other anglers at the 'Gwam: the local on the dam basin's bank, the boats out on the
## pond. Saves tests/screenshots/gwam_anglers_*.png
##   godot -s tests/gwam_anglers_shots.gd

func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/gwam_anglers_" + n + ".png"))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var gs = root.get_node("GameState")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	gs.map_id = &"agawam_mill_pond"
	gs.arrive_at = "bus"
	clock.minutes = 10.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.5)
	if main.help.visible:
		main.help.close()
	var an = main.iso.anglers
	for n in an.npcs:
		print("angler: %s (%s) at %s %s" % [n.name, n.kind, n.pos, n.state])
	var p = main.overworld.player
	var loc = an.npcs[0]
	p.position = (loc.pos + Vector2(-1.2, 0.6)) * 16.0
	main.iso.zoom = 3.0
	main.iso.cam_override = Vector3(loc.pos.x, 0.3, loc.pos.y)
	await _wait(9.0)
	await _shot("local")
	print("talk: ", p.world_action.call())
	main._world_do(p.world_action.call())
	await _wait(0.5)
	await _shot("talk")
	main.angler_talk.close()
	main.iso.cam_override = Vector3.INF
	await _wait(20.0)
	for n in an.npcs:
		print("angler: %s (%s) at %s %s %s" % [n.name, n.kind, n.pos, n.state, n.phase])
	var b = an.npcs[1]
	p.position = (b.pos + Vector2(0, 3)) * 16.0
	main.iso.zoom = 3.5
	for k in 20:
		main.iso.cam_override = Vector3(b.pos.x, 0.2, b.pos.y)
		await _wait(0.1)
	await _shot("boat")
	quit()
