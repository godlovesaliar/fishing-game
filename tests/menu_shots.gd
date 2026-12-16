extends SceneTree
## Screenshots of the redesigned menus (bait shop catalog, tackle box, fish log and
## camp journals), with a few logged catches for the journal.
##   godot -s tests/menu_shots.gd      (saves to tests/screenshots/menu_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await _f(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("menu_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(10)
	for m in [main.help, main.tackle, main.shop]:
		if m.visible:
			m.close()
	var gs = root.get_node("GameState")
	gs.cash = 300
	var fl = root.get_node("FishLog")
	fl.mark_seen(&"black_crappie")
	fl.record_catch(&"largemouth", 3.4, 17.5, "Texas-Rig Worm")
	for t in main.shop.TABS.size():
		main.shop.tab = t
		main.shop.page = 0
		main._open_menu(main.shop)
		await _shot("shop_%d" % t)
		main.shop.close()
		await _f(3)
	main._open_menu(main.tackle)
	await _shot("tackle")
	main.tackle.close()
	await _f(3)
	main._open_menu(main.fish_log)
	await _shot("fish_log")
	main.fish_log.close()
	await _f(3)
	main.camp_menu.tile = LakeMap.to_tile(main.overworld.player.position)
	main._open_menu(main.camp_menu)
	await _shot("camp")
	main.camp_menu.close()
	await _f(3)
	main._open_menu(main.help)
	await _shot("pause")
	main.help.close()
	await _f(3)
	main.catch_popup.species = root.get_node("DB").species.values()[0]
	main.catch_popup.weight = 2.3
	main.catch_popup.length = 14.2
	main.catch_popup.lure_name = "Texas-Rig Worm"
	main.catch_popup.personal_best = true
	main._open_menu(main.catch_popup)
	await _shot("catch")
	main.catch_popup.close()
	await _f(3)
	main.hud.toast("Welcome back to Turner Pond.", 5.0)
	await _shot("hud")
	quit()
