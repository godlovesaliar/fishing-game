extends SceneTree
## Story mode's save files, from the main menu: a new story in an empty file (the scenes,
## then Create an Angler, then the arrival), a second one with its own cash, map and angler,
## going back to the first, and erasing one.
##   godot -s tests/save_files_test.gd      (saves to tests/screenshots/files_*.png)

const DIR := "user://test_saves"

var shots_dir := "res://tests/screenshots"
var fails := 0
var gs: Node


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("files_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _clean() -> void:
	for n in range(1, gs.FILES + 1):
		gs.erase_file(n)
	gs.new_game()


## Waits for the world to be built again after a reload.
func _reloaded(old: Object) -> Node:
	for i in 600:
		await process_frame
		if current_scene and current_scene != old and current_scene.is_node_ready():
			break
	await _wait(0.5)
	return current_scene


## Through the scenes to the editor, picks a hair style, and on into the world.
func _open_story(main: Node, hair: String) -> void:
	check(main.opening != null and main.opening.part == 0, "a new story opens on the kitchen table")
	main.opening.skip()
	await _wait(0.8)
	var ed = main.ui_root.get_node_or_null("AnglerEditor")
	check(ed != null and ed.must, "skipping the scenes still makes you make an angler")
	check(ed.look.hair == "Short", "starting from the default one")
	ed.look.hair = hair
	ed._refresh()
	await _shot("editor_" + hair)
	ed._close(true)
	await _wait(1.8)
	check(main.opening != null and main.opening.part == 3 and main.iso.cam_override != Vector3.INF, "then the flyover")
	await _shot("arrival_" + hair)
	main.opening.skip()
	await _wait(0.5)
	check(main.opening == null and main.mode == main.Mode.OVERWORLD, "then you're in the world")
	check(main.iso.player_model.model.look.hair == hair, "as the angler you made")


func _pinned(main: Node) -> bool:
	return main.explore.pins.any(func(p): return p.note == "Mine")


func _to_title(main: Node) -> Node:
	main._on_pause_request("menu")
	return await _reloaded(main)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	gs = root.get_node("GameState")
	var story = root.get_node("Story")
	_clean()
	gs.reset_progress()
	gs.show_title = true
	story.auto_intro = true
	change_scene_to_file("res://scenes/main/main.tscn")
	var main = await _reloaded(null)
	main.title.show_page("files")
	await _shot("empty")
	main.title._pick_file(1)
	await _wait(0.3)
	check(gs.file == 1, "an empty file starts a new story in it")
	await _open_story(main, "Long")
	check(FileAccess.file_exists(DIR + "/file_1/save.json"), "File 1 is saved")
	gs.cash = 111
	main.explore.add_hint_pin(Vector2(50, 50), "Mine")
	# the pause menu's Change angler
	main._open_menu(main.help)
	await _shot("pause")
	main._on_pause_request("angler")
	await _wait(0.5)
	var ed = main.ui_root.get_node_or_null("AnglerEditor")
	check(ed != null and not ed.must, "the pause menu can change the angler")
	ed.look.hair = "Bun"
	ed._close(true)
	await _wait(0.5)
	check(main.mode == main.Mode.OVERWORLD and main.iso.player_model.model.look.hair == "Bun", "and you play on with the new look")

	main = await _to_title(main)
	story.auto_intro = true   # (going back to day one puts it back to the tests' own)
	check(main.title != null and gs.file == 1, "back at the menu, on File 1")
	main.title._pick_file(3)
	story.auto_intro = true
	main = await _reloaded(main)
	if main.opening == null:
		main.help.close()
		main.play_opening()
	check(gs.file == 3 and gs.cash == 7, "File 3 starts from scratch ($%d)" % gs.cash)
	await _open_story(main, "Ponytail")
	check(not _pinned(main), "with a map of its own")
	gs.cash = 333
	main = await _to_title(main)
	main.title.show_page("main")
	await _shot("main")
	main.title.show_page("files")
	await _shot("two")
	main.title._pick_file(1)
	await _shot("file")
	main.title._choose("continue", "1")
	main = await _reloaded(main)
	check(gs.file == 1 and gs.cash == 111, "File 1 still has its own cash ($%d)" % gs.cash)
	check(main.iso.player_model.model.look.hair == "Bun", "and its own angler")
	check(_pinned(main), "and its own map")
	check(main.title == null and main.mode == main.Mode.OVERWORLD, "and goes straight to play")
	main = await _to_title(main)
	main.title.show_page("free")
	await _shot("free")
	main.title.show_page("main")
	main.title.show_page("files")
	main.title._pick_file(3)
	main.title.show_page("confirm_erase")
	await _shot("erase")
	main.title._erase()
	check(gs.file_info(3).is_empty() and not gs.file_info(1).is_empty() and main.title.page == "files", "erasing File 3 leaves File 1")
	main.title._pick_file(1)
	main.title._erase()
	main = await _reloaded(main)
	check(gs.file == 0 and main.title != null and gs.cash == 7, "erasing the one that's open leaves a fresh pond behind the menu")
	_clean()
	print("%d failed" % fails)
	quit(1 if fails else 0)
