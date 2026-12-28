extends SceneTree
## How long the fishing view hangs the first time it comes up, against the second time:
## the slowest frames after a cast. Point APPDATA at an empty folder first, so no shader is
## already compiled (what a new version is like on a player's machine).
##   godot --resolution 1920x1080 -s tests/hang_probe.gd -- [plain] [nowarm]

const SPOT := Vector2(62.5, 149.5)
const DIR := Vector2(-0.924, -0.383)

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	root.get_node("GameState").new_game()
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(2.0).timeout
	if main.help.visible:
		main.help.close()
	if not OS.get_cmdline_user_args().has("nowarm"):   # (the game does this under its load screen)
		var w := Time.get_ticks_msec()
		await main.slice.precompile()
		print("warm-up under the load screen: %d ms" % (Time.get_ticks_msec() - w))
	if OS.get_cmdline_user_args().has("plain"):
		load("res://scripts/iso/slice_deep.gd").on = false
	var pl = main.overworld.player
	pl.position = SPOT * 16.0
	await create_timer(1.0).timeout
	for n in 3:
		var t := Time.get_ticks_usec()
		main._on_cast_landed(pl.position, pl.position + DIR * 5.0 * 16.0, false)
		var build := (Time.get_ticks_usec() - t) / 1000.0
		var ms := []
		var end := Time.get_ticks_msec() + 2500
		t = Time.get_ticks_usec()
		while Time.get_ticks_msec() < end:
			await process_frame
			ms.append((Time.get_ticks_usec() - t) / 1000.0)
			t = Time.get_ticks_usec()
		var first: Array = ms.slice(0, 4).map(func(v): return roundi(v))
		ms.sort()
		ms.reverse()
		print("cast %d: built in %.0f ms, first frames %s, slowest %s" % [n + 1, build, first, ms.slice(0, 5).map(func(v): return roundi(v))])
		main.underwater._end({"result": "cancel"})
		await create_timer(0.5).timeout
	quit(0)
