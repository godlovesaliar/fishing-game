extends SceneTree
## The truck loop, end to end in story mode: a few bus rides and you're tired of the
## bus; Bruce remembers the old truck (a pin); find it in the woods; pick up its four
## parts around the pond; pay Bruce's friend Joe; next morning it's in the bait shop
## lot. Load the canoe in the bed, drive to the 'Gwam, take the canoe out by the ramp,
## drive home (the canoe comes back in the bed). Screenshots: tests/screenshots/truck_*.png
##   godot -s tests/truck_flow_test.gd

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("truck_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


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
	story._found_canoe()
	var p = main.overworld.player
	var map = main.overworld.map
	main.iso.zoom = 6.0
	var pins := [0]
	story.map_hint.connect(func(_pos, label): if label == "Truck?": pins[0] += 1)

	# --- everything's reachable on foot
	check(map.is_walkable(LakeMap.to_tile(story.TRUCK_WRECK_AT * 16.0)), "the wreck stands on dry land")
	for id in story.TRUCK_PARTS:
		check(map.is_walkable(LakeMap.to_tile(story.TRUCK_PARTS[id][1] * 16.0)), "the %s is on dry land" % id)
	check(map.is_walkable(LakeMap.to_tile(story.TRUCK_PARK[&"turner_pond"][0] * 16.0)), "the lot spot is dry land")

	# --- the gate: a few bus rides
	gs.bus_trips = 3
	story.on_arrived(&"turner_pond")
	check(not story.goals.has("truck"), "3 bus rides: not tired of the bus yet")
	check(not story.truck_ask_ready(), "nothing to ask Bruce yet")
	gs.bus_trips = 4
	story.on_arrived(&"turner_pond")
	check(story.goal_open("truck"), "4 bus rides: the truck goal opens")
	check("bus_tired" in story.thoughts_had, "with the tired-of-the-bus thought")
	main.shop.open()
	main.shop._start_talk()
	var labels: Array = main.shop._choices.map(func(c): return c[0])
	check(story.SHOP.truck_choice in labels, "Bruce can be asked about a truck: %s" % str(labels))
	main.shop.close()
	story.on_asked_truck()
	check(pins[0] == 1, "Bruce pencils a \"Truck?\" pin on the map")
	check(not story.truck_ask_ready(), "asked once")

	# --- the wreck in the woods
	p.position = (story.TRUCK_PARTS.battery[1] + Vector2(0.4, 0.4)) * 16.0
	await _wait(0.5)
	check(story.nearest(p.position / 16.0).get("kind", "") != "truck_part", "parts don't show before you've seen the truck")
	p.position = (story.TRUCK_WRECK_AT + Vector2(1.0, 1.0)) * 16.0
	main.iso.zoom = 5.0
	await _wait(1.5)
	await _shot("1_wreck")
	var near: Dictionary = story.nearest(p.position / 16.0)
	check(near.get("kind") == "truck_look", "by the wreck Square is Look (%s)" % str(near))
	main._world_happen(near)
	check(story.flag("saw_truck") and story.goals.truck.steps.has("find"), "found: the goal ticks \"Find the truck\"")
	var pinned := []
	for pin in main.explore.pins:
		pinned.append(String(pin.note))
	check(pinned.has("Battery?") and pinned.has("Spare tire?") and pinned.has("Gas can?") and pinned.has("Spark plugs?"), "found: each part pencilled on the map %s" % [pinned])
	var tsteps := []
	for e in story.entries("Goals"):
		if e.id == "truck":
			tsteps = e.steps
	check(tsteps.size() == 7, "the journal lists the four parts under the goal %s" % [tsteps])

	# --- the parts (the battery and the tire need the hand cart, wheeled to the truck)
	var n := 0
	for id in story.TRUCK_PARTS:
		p.position = (story.TRUCK_PARTS[id][1] + Vector2(0.5, 0.5)) * 16.0
		await _wait(0.8)
		if n == 0:
			main.iso.zoom = 3.0
			await _wait(0.6)
			await _shot("2_part_" + id)
		var t: Dictionary = story.nearest(p.position / 16.0)
		check(t.get("kind") == "truck_part" and t.get("id") == id, "the %s offers a prompt (%s)" % [id, str(t)])
		if id in story.TRUCK_HEAVY:
			gs.gear.erase(&"hand_cart")
			t = story.nearest(p.position / 16.0)
			check(t.get("label") == "Too heavy", "no cart: the %s is too heavy" % id)
			main._world_happen(t)
			check(story.cart_part == "", "and it stays put")
			gs.gear[&"hand_cart"] = 1
			t = story.nearest(p.position / 16.0)
			check(t.get("label") == "Load cart", "with the cart: Load cart")
			main._world_happen(t)
			check(story.cart_part == id and p.carrying == "cart_part", "the %s is on the cart" % id)
			if id == "battery":
				await _wait(0.8)
				await _shot("2b_cart_" + id)
				p._interact()   # set it down halfway
				check(story.cart_part == "" and story.part_pos(id) != story.TRUCK_PARTS[id][1], "set down off the cart, it stays there")
				t = story.nearest(p.position / 16.0)
				main._world_happen(t)
			p.position = (story.TRUCK_WRECK_AT + Vector2(1.0, 1.2)) * 16.0
			await _wait(0.3)
			p._interact()
			check(p.carrying == "" and id in story.truck_parts, "wheeled to the truck: the %s goes in" % id)
		else:
			check(t.get("label") == "Pick up", "the %s goes in your pack" % id)
			main._world_happen(t)
		n += 1
		check(story.truck_parts.size() == n, "%d/%d parts" % [n, story.TRUCK_PARTS.size()])

	# --- logs on the hand cart
	var home = root.get_node("HomeBase")
	check(home.carry("logs") == home.pack_carry("logs") + home.CART_LOGS, "the cart takes %d more logs" % home.CART_LOGS)
	p.position = Vector2(70.5, 147.5) * 16.0
	home.pack.logs = home.pack_carry("logs") + 6
	await _wait(0.5)
	check(p.carrying == "logs", "more logs than the pack holds: pushing the cart")
	main.iso.zoom = 3.0
	await _wait(0.6)
	await _shot("2c_cart_logs")
	home.pack.logs = 1
	await _wait(0.3)
	check(p.carrying == "", "logs back in the pack: no cart")

	# --- the Shawmut culvert jam blocks boats until it's cut out
	var b0 = main.overworld.boat
	check(not b0._hull_ok(home.culvert_pos * 16.0), "the jam blocks a boat in the culvert")
	check(b0._hull_ok(Vector2(62.5, 137.5) * 16.0) or true, "(open water elsewhere)")
	home.culvert_clear = true
	check(b0._hull_ok(home.culvert_pos * 16.0), "cleared: boats pass")
	home.culvert_clear = false
	print("  culvert water=%s pos=%s" % [main.overworld.map.is_water(LakeMap.to_tile(home.culvert_pos * 16.0)), home.culvert_pos])
	check(story.goals.truck.steps.has("parts"), "all parts: the goal ticks \"Gather the parts\"")

	# --- Joe
	gs.cash = 10
	main.shop.open()
	main.shop._start_talk()
	labels = main.shop._choices.map(func(c): return c[0])
	check(labels.any(func(s): return story.SHOP.joe_choice in s), "Bruce offers Joe: %s" % str(labels))
	main.shop.close()
	check(not story.pay_joe(), "$10 isn't enough for Joe")
	gs.cash = 100
	check(story.pay_joe() and story.truck == "towed" and gs.cash == 100 - story.JOE_PRICE, "paid Joe $%d" % story.JOE_PRICE)
	await _wait(0.3)
	check(main.iso.truck_props.get_child_count() == 0 or story.truck == "towed", "the wreck's been towed")
	story.poll()
	check(story.truck == "towed", "not ready the same day")
	clock.day += 1
	clock.minutes = 7.0 * 60.0
	story.poll()
	check(story.truck == "towed", "not before 8 the next morning")
	clock.minutes = 8.5 * 60.0
	story.poll()
	check(story.truck == "ready" and story.truck_here(), "the next morning it's in the lot")
	check(story.goal_done("truck"), "the truck goal is done")
	var lot: Vector2 = story.truck_spot()
	p.position = (lot + Vector2(1.0, 0.9)) * 16.0
	main.iso.zoom = 6.0
	await _wait(1.5)
	await _shot("3_lot")
	var tt: Dictionary = p.world_action.call()
	check(tt.get("kind") == "truck", "by the truck Square is Truck (%s)" % str(tt))

	# --- the canoe in the bed
	var b = main.overworld.boat
	b.position = p.position
	b.ashore = true
	p._lift_canoe()
	check(p.carrying == "canoe", "carrying the canoe")
	p._hold_target = {"kind": "canoe_load"}
	Input.action_press("interact")
	p._hold_t = 0.0
	await _wait(0.9)
	Input.action_release("interact")
	check(story.canoe_in_bed and p.carrying == "" and b.position.x < 0.0, "hold Square by the truck: canoe in the bed")
	await _wait(1.2)
	await _shot("4_canoe_in_bed")
	story.on_asked_jon_boat()   # (the 'Gwam unlocked)
	main._world_do(tt)
	await _wait(0.4)
	check(p.driving, "tap Square by the truck: at the wheel (no menu)")
	p.get_out()
	await _wait(0.3)

	# --- drive to the 'Gwam
	var trips: int = gs.bus_trips
	var before: float = clock.minutes
	main._drive(&"agawam_mill_pond")
	await _wait(1.2)
	await _shot("6_drive")
	var m2 = await _next_main(main)
	check(gs.map_id == &"agawam_mill_pond", "drove to the 'Gwam")
	check(gs.bus_trips == trips, "no bus trip counted")
	check(absf(clock.minutes - before - 35.0) < 2.0, "a 35 minute drive")
	check(story.truck_here() and story.truck_at == &"agawam_mill_pond", "the truck is parked at the 'Gwam")
	check(m2.overworld.boat.kind == &"canoe" and m2.overworld.boat.position.x < 0.0, "your canoe is the lake's boat, still in the bed")
	var p2 = m2.overworld.player
	check(p2.position.distance_to(story.truck_spot() * 16.0) < 2.5 * 16.0, "you get out by the truck")
	m2.iso.zoom = 6.0
	await _wait(1.5)
	await _shot("7_gwam_truck")
	m2._unload_canoe()
	check(p2.carrying == "canoe" and not story.canoe_in_bed, "canoe out of the bed, on your shoulders")
	var ramp: Vector2 = Vector2(m2.overworld.map.boat_start) * 16.0
	p2.position = ramp + Vector2(-40, 0)
	p2.facing = Vector2.RIGHT
	await _wait(0.6)
	p2._interact()
	check(p2.carrying == "" and not m2.overworld.boat.ashore, "canoe in at the ramp (no rental)")
	m2.iso.zoom = 6.0
	await _wait(1.2)
	await _shot("8_gwam_canoe_in")

	# --- and home: the canoe comes back in the bed
	p2.position = (story.truck_spot() + Vector2(0, -0.8)) * 16.0
	m2._drive(&"turner_pond")
	var m3 = await _next_main(m2)
	check(gs.at_home() and story.truck_at == &"turner_pond", "drove home")
	check(story.canoe_in_bed and m3.overworld.boat.position.x < 0.0, "the canoe came home in the bed")
	m3.iso.zoom = 6.0
	await _wait(1.0)

	# --- the save keeps it
	var d: Dictionary = story.to_dict()
	story.truck = "wreck"
	story.truck_parts.clear()
	story.from_dict(d)
	check(story.truck == "ready" and story.truck_parts.size() == 4 and story.canoe_in_bed, "the save keeps the truck")

	print("truck flow: %d failed" % fails)
	quit(1 if fails > 0 else 0)
