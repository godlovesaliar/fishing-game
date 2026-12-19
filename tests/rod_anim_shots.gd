extends SceneTree
## Frame by frame looks at the rod work in the side view: the end of the cast, a twitch,
## the hookset and a run, and how far the tip travels.
##   godot --fixed-fps 60 -s tests/rod_anim_shots.gd      (saves tests/screenshots/rod_*.png)

const DT := 1.0 / 60.0
var out := "res://tests/screenshots"
var main
var uw


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	var gs = root.get_node("GameState")
	gs.equipped_rod = StringName(OS.get_environment("ROD")) if OS.get_environment("ROD") != "" else &"medium_spinning"
	clock.paused = true
	clock.minutes = 10.0 * 60.0
	uw = main.underwater
	var pl = main.overworld.player
	# a grass bank with open water to the east
	for spot in [Vector2(120, 2568), Vector2(1240, 504)]:
		pl.position = spot
		main._on_cast_landed(spot, spot + Vector2(90, 0), false)
		if not uw.fish.is_empty():
			break
		uw._end({"result": "cancel"})
		await _frames(2)
	for i in 48:
		await process_frame
		if i % 2 == 0:
			await _shot("cast_%02d" % i)
	await _frames(40)
	var tip0: Vector2 = uw.rod_tip()
	main.slice.angler.twitch(Vector2(0, -1))
	var far := 0.0
	for i in 24:
		await process_frame
		far = maxf(far, uw.rod_tip().distance_to(tip0))
		if i % 2 == 0:
			await _shot("twitch_%02d" % i)
	print("twitch moves the tip %.1f px" % far)
	if uw.fish.is_empty():
		print("no fish on this cast")
		quit(1)
		return
	await _frames(30)
	uw.biter = uw.fish[0]
	uw._start_fight()
	uw.fight.distance_m = 8.0
	for i in 36:
		_steady(0)
		await process_frame
		if i % 3 == 0:
			await _shot("hook_%02d" % i)
	for i in 60:
		_steady(0)
		await process_frame
	for i in 36:
		_steady(1)
		await process_frame
		if i % 3 == 0:
			await _shot("run_%02d" % i)
	print("done")
	quit(0)


func _steady(mode: int) -> void:
	uw.fight.mode = mode
	uw.fight.mode_t = 99.0
	uw.fight.stamina = 1.0
	uw.fight.slack_t = 0.0
	uw.fight.high_t = 0.0
	uw.fight.distance_m = 8.0


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if name != "":
		var k := img.get_width() / 480.0
		var x: float = clampf((uw.angler_x - uw.cam_x - 50.0) * k, 0.0, img.get_width() - 150.0 * k)
		img = img.get_region(Rect2i(int(x), 0, int(150.0 * k), int(80.0 * k)))
	img.save_png(ProjectSettings.globalize_path(out.path_join("rod_" + name + ".png")))
