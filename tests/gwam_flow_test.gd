extends SceneTree
## Map two, end to end in story mode: see the trashed jon boat, sell fish, ask Bruce
## (the 'Gwam unlocks), take the bus from the Turner stop, step off at the 'Gwam, rent
## the jon boat, then swap to a canoe the same day (no reload). Turner's home base stays at
## Turner. Screenshots: tests/screenshots/gwam_flow_*.png
##   godot -s tests/gwam_flow_test.gd

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("gwam_flow_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


## Waits for the scene to come back after a reload_current_scene().
func _next_main(old) -> Node:
	for i in 300:
		await process_frame
		if current_scene != null and current_scene != old and is_instance_valid(current_scene) and current_scene.is_node_ready():
			break
	await _wait(1.0)
	return current_scene


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	var camp = root.get_node("Camp")
	var home = root.get_node("HomeBase")
	var clock = root.get_node("WorldClock")
	gs.new_game()
	gs.reset_progress()
	clock.minutes = 8.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	story.on_rod_gift()
	story.met_keeper = true
	camp.pitch(Vector2i(70, 150))   # a tent at Turner: it must not follow you to the 'Gwam
	var p = main.overworld.player
	main.iso.zoom = 6.0

	# --- the trashed jon boat
	check(not story.jon_boat_ready(), "no jon boat talk before you've seen it")
	p.position = Vector2(102.6, 179.6) * 16.0
	await _wait(1.5)
	await _shot("1_jon_boat")
	var near = story.nearest(p.position / 16.0)
	check(near.get("id") == "jon_boat" and near.get("label") == "Look", "the wreck offers Look (%s)" % str(near))
	story.look("jon_boat")
	check(story.flag("saw_jon_boat"), "looking at it sets saw_jon_boat")
	check(not story.jon_boat_ready(), "still no talk until you've sold Bruce a fish")
	story.on_sold_fish()
	check(story.jon_boat_ready(), "seen it + sold fish: Bruce can be asked")
	main.shop.open()
	main.shop._start_talk()
	var labels: Array = main.shop._choices.map(func(c): return c[0])
	check(story.SHOP.jon_choice in labels, "the shop offers \"Ask about the trashed jon boat\"")
	main.shop.close()
	story.on_asked_jon_boat()
	check(&"agawam_mill_pond" in gs.unlocked_maps, "the 'Gwam is unlocked")
	check(story.goal_open("gwam"), "the journal has the 'Gwam goal")

	# --- the Turner bus stop
	p.position = Vector2(113.6, 183.2) * 16.0
	await _wait(1.2)
	var t: Dictionary = p.world_action.call()
	check(t.get("kind") == "bus", "standing by the stop: Square is the bus stop (%s)" % str(t))
	main.iso.zoom = 4.0
	await _wait(0.6)
	await _shot("2_turner_bus_stop")
	main._world_do(t)
	await _wait(0.4)
	check(main.bus_menu.visible, "the timetable opens")
	await _shot("3_timetable")
	main.bus_menu.close()
	await _wait(0.3)

	# --- ride
	gs.cash = 40
	var nb: float = main.bus_menu.next_bus(clock.minutes)
	check(nb == 570.0, "next bus from Turner at 8:00 AM is 9:30 AM (%s)" % nb)
	main._ride_bus(&"agawam_mill_pond", nb)
	await _wait(1.5)
	await _shot("4_ride")
	var m2 = await _next_main(main)
	check(gs.map_id == &"agawam_mill_pond", "off the bus at the 'Gwam (%s)" % gs.map_id)
	check(gs.cash == 35, "the fare was $5 (cash %d)" % gs.cash)
	check(gs.bus_trips == 1, "one bus trip counted")
	check(absf(clock.minutes - 630.0) < 1.0, "arrived at 10:30 (an hour's ride)")
	check(story.goals.gwam.steps.has("bus"), "the 'Gwam goal ticks \"Take the bus\"")
	check(not camp.has_camp(), "your Turner tent isn't here")
	check(home.nearest(m2.overworld.player.position / 16.0).is_empty(), "no home base chores here")
	var stop: Vector2 = m2._bus_stop_at()
	check(m2.overworld.player.position.distance_to(stop * 16.0) < 3.0 * 16.0, "you stand by the 'Gwam stop")
	check(m2.overworld.boat.position.x < 0.0, "no boat until you rent one")
	m2.iso.zoom = 6.0
	await _wait(1.0)
	await _shot("5_gwam_bus_stop")

	# --- the boatyard: rent the jon boat
	var p2 = m2.overworld.player
	p2.position = Vector2(m2.overworld.map.shop_door) * 16.0 + Vector2(8, 20)
	await _wait(1.0)
	check(p2.near_shop(), "by the boatyard shack door")
	m2.shop.open()
	await _wait(0.3)
	check(m2.shop.shop_name == "Boatyard", "the shop is the boatyard")
	m2.shop._start_talk()
	var yl: Array = m2.shop._choices.map(func(c): return c[0])
	check(yl.any(func(s): return "jon boat ($18)" in s) and yl.any(func(s): return "canoe ($10)" in s), "it rents a jon boat ($18) and a canoe ($10): %s" % str(yl))
	await _shot("6_boatyard_talk")
	m2.shop.close()
	await _wait(0.3)
	m2.rent_boat(&"jon", 18)
	check(gs.cash == 17 and gs.has_rental(), "jon boat rented (cash %d)" % gs.cash)
	var bs: Vector2 = Vector2(m2.overworld.map.boat_start) * 16.0
	check(m2.overworld.boat.position.distance_to(bs) < 24.0, "the jon boat waits at the ramp")
	p2.position = bs + Vector2(-30, 0)
	m2.iso.zoom = 7.0
	await _wait(1.2)
	await _shot("7_ramp_jon")

	# --- same day: swap to a canoe. No reload, the boat just changes at the ramp
	var sc0 = current_scene
	check(not m2.rent_boat(&"jon", 18), "renting the jon boat twice is refused")
	check(m2.rent_boat(&"canoe", 10), "the canoe can be rented the same day")
	await _wait(0.5)
	var m3 = m2
	check(current_scene == sc0, "no scene reload for the swap")
	check(gs.cash == 7 and gs.rental == &"canoe", "canoe paid for (cash %d, %s)" % [gs.cash, gs.rental])
	check(m3.overworld.boat.kind == &"canoe", "the rented canoe is the lake's boat now")
	check(m3.iso.boat_model != null and is_instance_valid(m3.iso.boat_model), "the 3D boat was rebuilt")
	check(m3.overworld.boat.position.distance_to(Vector2(m3.overworld.map.boat_start) * 16.0) < 24.0, "and it's at the ramp")
	# and back to the jon boat, same day
	gs.cash = 30
	check(m3.rent_boat(&"jon", 18) and m3.overworld.boat.kind == &"jon", "back to the jon boat the same day")
	check(m3.rent_boat(&"canoe", 10) and m3.overworld.boat.kind == &"canoe", "and the canoe again")
	await _wait(0.5)
	m3.iso.zoom = 7.0
	await _wait(1.2)
	await _shot("8_ramp_canoe")

	# --- around the lake: the dam and fish ladder, the boatyard, Whitlock's, the north arm
	var p3 = m3.overworld.player
	for sp in m3.overworld.map.spots:
		if sp.kind in ["fish_ladder", "boatyard", "kiosk", "mw_sign"]:
			p3.position = sp.pos * 16.0 + Vector2(0, 24)
			m3.iso.zoom = 8.0
			await _wait(1.2)
			await _shot("9_" + String(sp.kind))

	# --- and home again: the Turner stop, the tent's still there
	gs.cash = 20
	clock.minutes = 14.0 * 60.0
	var nb2: float = m3.bus_menu.next_bus(clock.minutes)
	check(nb2 == 900.0, "next bus from Wareham after 2 PM is 3:00 PM (%s)" % nb2)
	m3._ride_bus(&"turner_pond", nb2)
	var m4 = await _next_main(m3)
	check(gs.map_id == &"turner_pond" and gs.at_home(), "back at Turner")
	check(camp.has_camp(), "the tent is still up at Turner")
	check(m4.overworld.player.position.distance_to(Vector2(113.2, 182.4) * 16.0) < 3.0 * 16.0, "off the bus at the Turner stop")
	check(not gs.has_rental(), "the rental stayed at the 'Gwam")

	print("gwam flow: %d failed" % fails)
	quit(1 if fails > 0 else 0)
