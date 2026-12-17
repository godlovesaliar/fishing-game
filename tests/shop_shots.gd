extends SceneTree
## Screenshots of the bait shop: each bay, things on the counter, the register and the
## tackle box afterwards.
##   godot -s tests/shop_shots.gd      (saves to tests/screenshots/shop_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("shop_" + n + ".png")))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	await _wait(0.5)
	var gs = root.get_node("GameState")
	gs.cash = 120
	gs.creel = [{"species": "largemouth", "weight": 3.0, "length": 17.0}, {"species": "yellow_perch", "weight": 0.4, "length": 9.0}]
	root.get_node("GameInput").using_pad = true
	var shop = main.shop
	main._open_menu(shop)
	await _wait(1.6)
	for i in shop.bays.size():
		shop.go_to(i)
		await _wait(1.3)
		await _shot("bay_%d" % i)
	shop.pick("food:canned_stew")
	await _wait(1.3)
	await _shot("stew")
	for k in ["reel:smooth_spinning", "reel:highspeed_baitcast"]:
		shop.pick(k)
		await _wait(1.3)
		await _shot(k.replace(":", "_"))
	shop.go_to(0)
	await _wait(0.18)
	await _shot("sliding")
	await _wait(0.8)
	for key in ["lure:jerkbait", "lure:inline_spinner", "lure:texas_worm", "lure:texas_worm", "lure:crappie_jig", "line:mono_8", "line:braid_10", "lure:shiners"]:
		shop.pick(key)
		shop.press()
		await _wait(0.12)
	await _shot("flying")
	await _wait(1.2)
	await _shot("counter")
	shop.to_register()
	await _wait(1.4)
	await _shot("register")
	shop.press()
	await _wait(0.45)
	await _shot("paying")
	await _wait(1.5)
	await _shot("tackle")
	await _wait(1.5)
	await _shot("tackle_done")
	quit()
