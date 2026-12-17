extends SceneTree
## The princess rod (story mode's starting kids' combo): studio shots of the rod and its
## push-button reel (button up and pressed, crank turned), the reel in the fishing view's
## corner, the angler holding it in game, and checks on the story / Free Fish start.
##   godot -s tests/princess_rod_shots.gd   (saves shots to tests/screenshots/princess_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var FishingRodS = load("res://scripts/iso/fishing_rod.gd")
	var SpincastReelS = load("res://scripts/iso/spincast_reel.gd")
	var ItemViewS = load("res://scripts/ui/item_view.gd")
	var ReelViewS = load("res://scripts/ui/reel_view.gd")
	var gs = root.get_node("GameState")
	var db = root.get_node("DB")
	var camp = root.get_node("Camp")
	# ---- the story start (a fresh game, nothing loaded)
	_check(gs.cash == 7, "story mode starts with $7 (got %d)" % gs.cash)
	_check(gs.owned_rods == [&"princess_rod"] and gs.equipped_rod == &"princess_rod", "only the princess rod, in hand")
	_check(gs.tackle == {&"nightcrawlers": 1}, "one worm (got %s)" % str(gs.tackle))
	_check(camp.food == {&"sandwich": 1}, "one sandwich (got %s)" % str(camp.food))
	_check(gs.reel().reel_type == "spincast" and gs.line().id == &"mono_4", "push-button reel with 4 lb line")
	_check(gs.rod().cast_distance_px < db.rod(&"medium_spinning").cast_distance_px * 0.7, "short casts")
	_check(gs.line_capacity() < 40.0, "a small spool (%.0f m)" % gs.line_capacity())
	# ---- Free Fish lends the default rods and puts the princess rod away
	gs.enter_free_fish()
	_check(gs.equipped_rod == &"medium_spinning", "Free Fish: the default spinning rod in hand")
	_check(not &"princess_rod" in gs.rod_choices(), "Free Fish: princess rod can't be picked")
	gs.equip_rod(&"princess_rod")
	_check(gs.equipped_rod == &"medium_spinning", "Free Fish: equip_rod refuses the princess rod")
	gs.leave_free_fish()
	_check(gs.equipped_rod == &"princess_rod", "back in the story: princess rod again")

	# ---- studio shots
	var studio := Node3D.new()
	root.add_child(studio)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.93, 0.92, 0.90)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.9, 0.9, 0.9)
	env.environment.ambient_light_energy = 0.6
	studio.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	studio.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.near = 0.005
	studio.add_child(cam)
	var rod = FishingRodS.make(db.rod(&"princess_rod"), db.reel(&"push_button"), db.line(&"mono_4"))
	rod.set_process(false)
	studio.add_child(rod)
	cam.look_at_from_position(Vector3(-1.5, 0.35, 0.9), Vector3(0, 0.22, 0))
	await _shot("princess_rod_full")
	cam.look_at_from_position(Vector3(-0.26, 0.05, 0.20), Vector3(0, 0.0, 0.03))
	await _shot("princess_reel_close")
	SpincastReelS.press(rod.reel, 1.0)
	cam.look_at_from_position(Vector3(0.20, -0.07, 0.09), Vector3(0, -0.01, 0.045))
	await _shot("princess_button_pressed")
	SpincastReelS.press(rod.reel, 0.0)
	await _shot("princess_button_up")
	rod.set_crank(PI * 0.8)
	cam.look_at_from_position(Vector3(-0.26, 0.02, 0.10), Vector3(0, 0.0, 0.035))
	await _shot("princess_crank_turned")
	# the item picture (pack, tackle box)
	rod.queue_free()
	var item = ItemViewS.model_for(db.rod(&"princess_rod"))
	studio.add_child(item)
	cam.look_at_from_position(Vector3(0.0, 0.5, 2.2), Vector3(0, 0, 0))
	await _shot("princess_item")
	item.queue_free()
	studio.queue_free()
	# the reel in the corner of the fishing view, line half out
	var ui := Control.new()
	ui.size = Vector2(640, 360)
	root.add_child(ui)
	var bg := ColorRect.new()
	bg.color = Color(0.2, 0.35, 0.45)
	bg.size = Vector2(1920, 1080)
	ui.add_child(bg)
	var rv = ReelViewS.make(db.reel(&"push_button"), db.line(&"mono_4"), Vector2(360, 360))
	ui.add_child(rv)
	rv.position = Vector2(40, 40)
	rv.line_out_m = 10.0
	await _frames(40)
	await _shot("princess_fight_reel")
	ui.queue_free()
	await _frames(2)

	# ---- in game: the angler with it, aiming (thumb on the button) and fishing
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
	var a = main.iso.player_model
	p.position = load("res://scripts/overworld/lake_map.gd").tile_center(ow.map.player_start)
	main.iso.zoom = 1.6   # (closer than the game lets you, to see the rod)
	await _frames(120)
	_check(a.rod != null and a.rod.spincast, "the angler holds the spincast rod")
	await _shot("princess_angler_idle")
	p._start_aim()
	Input.action_press("cast")
	await _frames(25)
	_check(a.rod.button_press > 0.9, "thumb holds the button down while aiming (%.2f)" % a.rod.button_press)
	await _shot("princess_angler_aim")
	Input.action_release("cast")
	for i in 90:
		await process_frame
		if p.state == p.State.FLIGHT and not p.flight_waiting():
			break
	await _frames(6)
	_check(a.rod.button_press < 0.5, "button let go once the cast flies (%.2f)" % a.rod.button_press)
	await _shot("princess_angler_released")
	for i in 200:
		await process_frame
		if p.state != p.State.FLIGHT:
			break
	await _frames(40)
	await _shot("princess_angler_fishing")
	print("princess rod: %d failed" % fails)
	quit(1 if fails else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
