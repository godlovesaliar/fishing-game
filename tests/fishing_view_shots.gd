extends SceneTree
## The fishing view at Booker's 2K: the angler's size next to the bobber, worm and fish,
## the princess rod's model, and the reel in the corner. Run it at 2560x1440:
##   godot --resolution 2560x1440 -s tests/fishing_view_shots.gd   (tests/screenshots/fv_*.png)

var shots_dir := "res://tests/screenshots"
var BOAT := OS.get_cmdline_user_args().has("boat")


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("fv_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	gs.new_game()
	gs.reset_progress()
	gs.give_rod(&"princess_rod")
	gs.tackle[&"nightcrawlers"] = 50
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	clock.minutes = 12.0 * 60.0
	print("rod: ", gs.equipped_rod)
	main.set_look(1)   # painterly, as Booker plays
	var ow = main.overworld
	var out: Vector2 = ow.player.position + Vector2(40, -200)
	var uw = main.underwater
	for tries in 8:
		main._on_cast_landed(out, out + Vector2(-60, -30).rotated(tries * 0.4), BOAT)
		await _frames(10)
		if not uw.fish.is_empty():
			break
		uw._end({"result": "cancel"})
		await _frames(3)
	for f in uw.fish:   # (no bites before the shot)
		f.hunger = 0.0
	await _frames(40)
	await _shot("waiting" + ("_boat" if BOAT else ""))
	if not uw.fish.is_empty():
		uw.biter = uw.fish[0]
		uw._start_fight()
		await _frames(120)
		await _shot("fight" + ("_boat" if BOAT else ""))
	print("done")
	quit(0)
