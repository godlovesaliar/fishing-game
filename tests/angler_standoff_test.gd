extends SceneTree
## The standoff with an angler who moves in on your spot, and talking to boats.
##   godot --headless -s tests/angler_standoff_test.gd
## With a display it also saves tests/screenshots/standoff_*.png.

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/standoff_" + n + ".png"))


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
	for k in 600:
		await _wait(0.1)
		if main.iso and main.iso.anglers and main.slice and main.mode == 0:
			break
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var an = main.iso.anglers
	var p = main.overworld.player
	var said: Array = []
	an.said.connect(func(t): said.append(t))
	var host: Dictionary
	var pas: Dictionary
	for n in an.npcs:
		if n.kind == "hostile":
			host = n
		elif n.kind == "passive" and n.boat != null:
			pas = n
	# out on the water in your boat, at a fishing hole
	p.in_boat = true
	p.state = 1
	var spot: Vector2 = an.holes[0]
	main.overworld.boat.position = spot * 16.0
	p.position = spot * 16.0
	main.iso.zoom = 2.6
	# talking to someone in a boat, from yours
	pas.state = "fish"
	pas.phase = "wait"
	pas.t = 30.0
	pas.pos = spot + Vector2(2.5, 0.5)
	await _wait(0.3)
	var t: Dictionary = p.boat_action.call()
	check(t.get("kind", "") == "angler", "you can talk to a boat from yours: %s" % [t.get("label", "")])
	check(an.nearest(spot, false).get("kind", "") == "angler", "and from the bank")
	p._boat_act()
	await _wait(0.3)
	check(main.angler_talk.visible, "the talk page opens")
	main.angler_talk.close()
	await _wait(0.5)
	pas.pos = an.holes[1]
	# three fish: the hostile one comes over
	host.pos = spot + Vector2(3.0, 3.0)
	host.state = "fish"
	host.phase = "wait"
	for i in 3:
		an.note_catch()
	await _wait(0.2)
	check(host.stealing, "a hot streak brings the hostile one in")
	for k in 100:
		if host.state == "fish":
			break
		await _wait(0.1)
	check(host.state == "fish", "they set up beside you")
	host.nerve = 2
	host.t = 60.0
	t = p.boat_action.call()
	check(t.get("kind", "") == "angler_wave", "the prompt: %s" % [t.get("label", "")])
	p._boat_act()
	await _wait(0.7)
	await _shot("you")
	await _wait(1.2)
	await _shot("them")
	check(host.stealing and host.nerve == 1, "they shout back: %s" % [said.back()])
	await _wait(1.8)
	var before := 0
	for id in gs.tackle:
		before += int(gs.tackle[id])
	p._boat_act()
	await _wait(1.6)
	check(host.beaten and host.state == "travel" and host.huff, "then give up and motor off: %s" % [said.back()])
	await _wait(3.2)
	var after := 0
	for id in gs.tackle:
		after += int(gs.tackle[id])
	check(after == before + 1, "leaving a lure: %s" % [said.back()])
	for i in 3:
		an.note_catch()
	await _wait(0.3)
	check(not host.stealing, "and don't come back today")
	# out-fishing them does it too
	host.beaten = false
	host.stealing = true
	host.state = "fish"
	host.phase = "wait"
	host.huff = false
	host.nerve = 2
	host.pos = spot + Vector2(2.6, 0.0)
	an.note_catch()
	await _wait(1.5)
	check(host.beaten and host.outfished, "or out-fish them: %s" % [said.back()])
	print("fails: %d" % fails)
	quit(1 if fails else 0)
