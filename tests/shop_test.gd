extends SceneTree
## Buying over the counter with a controller: taking things off the wall, putting them
## back, what you're refused, paying, and the tackle box afterwards.
##   godot --headless -s tests/shop_test.gd

var _fails: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _press(b: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		await _f(2)


## Pushes the left stick over and lets go, the way a real one reports it: a run of
## values on the way out and back, with the other axis trembling.
func _push(axis: int, way: float) -> void:
	var other := JOY_AXIS_LEFT_Y if axis == JOY_AXIS_LEFT_X else JOY_AXIS_LEFT_X
	for v in [0.2, 0.45, 0.6, 0.72, 0.9, 1.0, 0.97, 1.0, 0.8, 0.6, 0.5, 0.58, 0.3, 0.1, 0.0]:
		for a in [[axis, v * way], [other, 0.12 * sin(v * 40.0)]]:
			var e := InputEventJoypadMotion.new()
			e.device = 0
			e.axis = a[0]
			e.axis_value = a[1]
			Input.parse_input_event(e)
		await _f(1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails.append(what)


func _run() -> void:
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _f(10)
	main.help.close()
	await _f(5)
	var gs = root.get_node("GameState")
	var camp = root.get_node("Camp")
	var shop = main.shop
	gs.cash = 30
	gs.tackle = {&"nightcrawlers": 3}
	gs.equipped_lure = &"nightcrawlers"
	main._open_menu(shop)
	await _f(5)

	# along the wall, and round the ends
	_expect(shop.bays[shop._bay] == "Hard Baits", "the shop opens on the hard baits")
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_expect(shop._bay == 1, "R1 slides to the next bay")
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	_expect(shop._bay == shop.bays.size() - 1, "L1 goes round to the last bay")
	shop.go_to(0)
	for i in 4:
		await _press(JOY_BUTTON_DPAD_RIGHT)
	_expect(shop._bay == 1, "walking off the end of a bay goes on to the next")
	var reached := {}
	for b in shop.bays.size():          # every item can be got to with the D-pad
		shop.go_to(b)
		var todo := [shop._sel]
		while not todo.is_empty():
			var k: String = todo.pop_back()
			if reached.has(k):
				continue
			reached[k] = true
			for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				shop.pick(k)
				shop._move(d)
				if shop._bay == b:
					todo.append(shop._sel)
	_expect(reached.size() == shop._entries.size(), "the D-pad reaches everything (%d of %d)" % [reached.size(), shop._entries.size()])

	# the left stick: one push is one step, however many events it sends on the way
	shop.go_to(0)
	for way in [[JOY_AXIS_LEFT_X, 1.0, JOY_BUTTON_DPAD_RIGHT], [JOY_AXIS_LEFT_Y, 1.0, JOY_BUTTON_DPAD_DOWN], [JOY_AXIS_LEFT_X, -1.0, JOY_BUTTON_DPAD_LEFT], [JOY_AXIS_LEFT_Y, -1.0, JOY_BUTTON_DPAD_UP]]:
		for b in shop.bays.size():
			for k in shop.view.wall_keys(b):
				shop.pick(k)
				await _press(way[2])
				var by_pad: String = shop._sel
				shop.pick(k)
				await _push(way[0], way[1])
				if shop._sel != by_pad:
					_expect(false, "the stick goes where the D-pad does from %s" % k)
	_expect(true, "checked the stick against the D-pad from everything in the shop")
	shop.pick("gear:fanny_pack")
	await _push(JOY_AXIS_LEFT_X, 1.0)
	_expect(shop._sel == "gear:rod_quiver", "right of the fanny pack is the quiver (%s)" % shop._sel)
	await _push(JOY_AXIS_LEFT_X, 1.0)
	_expect(shop._sel == "gear:rain_jacket", "and right of that the jacket (%s)" % shop._sel)
	await _push(JOY_AXIS_LEFT_X, -1.0)
	_expect(shop._sel == "gear:rod_quiver", "left goes back to the quiver (%s)" % shop._sel)

	# the shelves pass behind the shopkeep
	var back := INF
	for i in shop.view.keep.skeleton.get_bone_count():
		back = minf(back, (shop.view.keep.skeleton.global_transform * shop.view.keep.skeleton.get_bone_global_pose(i)).origin.z)
	var front: float = shop.view.WALL_AT.z + 0.21 * shop.view.WALL_SIZE
	_expect(back - 0.16 > front, "the shopkeep stands clear of the shelves (%.2f, shelves at %.2f)" % [back - 0.16, front])
	shop.go_to(0)

	# take, take another, put one back
	shop.pick("lure:texas_worm")
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_A)
	_expect(shop.cart.get("lure:texas_worm") == 2 and shop.total() == 10, "Cross takes a pack, and another")
	_expect(gs.cash == 30 and gs.lure_count(&"texas_worm") == 0, "nothing is yours until you pay")
	for i in 3:
		if not shop._on_counter:
			await _press(JOY_BUTTON_DPAD_DOWN)
	_expect(shop._on_counter, "down past the wall points at the counter")
	await _press(JOY_BUTTON_A)
	_expect(shop.cart.get("lure:texas_worm") == 1, "Cross on the counter puts one back")
	await _press(JOY_BUTTON_DPAD_UP)
	_expect(not shop._on_counter, "up goes back to the wall")

	# what you can't take
	_expect(shop.refusal("rod:medium_spinning") == "Owned" and shop.refusal("gear:tent") == "Owned", "you can't buy what you own")
	_expect(shop.refusal("reel:highspeed_baitcast") == "Wrong rod", "a baitcast reel needs a baitcaster")
	shop.take("rod:mh_baitcaster")
	_expect(shop.refusal("reel:highspeed_baitcast") == "", "with a baitcaster on the counter it's fine")
	shop.take("reel:highspeed_baitcast")
	shop.put_back("rod:mh_baitcaster")
	_expect(not shop.cart.has("reel:highspeed_baitcast"), "putting the rod back puts its reel back too")
	camp.food.clear()
	var took := 0
	for i in 20:
		for id in ["sandwich", "trail_mix", "canned_stew"]:
			if shop.refusal("food:" + id) == "":
				shop.take("food:" + id)
				took += 1
	_expect(took == camp.food_capacity(), "you can take as many meals as the pack holds (%d)" % took)
	for k in shop.cart.keys():
		while shop.cart.has(k) and String(k).begins_with("food"):
			shop.put_back(k)

	# short of cash, then selling the creel at the register
	shop.take("line:braid_30")
	shop.take("lure:jerkbait")
	await _press(JOY_BUTTON_Y)
	_expect(shop.mode == shop.REGISTER, "Triangle goes to the register")
	await _press(JOY_BUTTON_A)
	_expect(shop.mode == shop.REGISTER and gs.cash == 30, "you can't pay $%d with $30" % shop.total())
	gs.creel = [{"species": "largemouth", "weight": 6.0, "length": 21.0}]
	var worth: int = gs.creel_value()
	await _press(JOY_BUTTON_X)
	_expect(gs.creel.is_empty() and gs.cash == 30 + worth, "Square sells your fish ($%d)" % worth)
	gs.cash = 50
	var due: int = shop.total()
	await _press(JOY_BUTTON_A)
	_expect(gs.cash == 50 - due and due == 35, "paying takes $%d" % due)
	_expect(gs.lure_count(&"texas_worm") == 5 and gs.lure_count(&"jerkbait") == 1 and gs.line().id == &"braid_30", "the worms, jerkbait and braid are yours")
	_expect(shop.cart.is_empty(), "the counter is clear")
	await create_timer(4.0).timeout
	_expect(shop._box != null and shop._box._items.size() == 3, "the tackle box opens with your lures in it")
	await _press(JOY_BUTTON_A)
	_expect(shop.mode == shop.WALL and shop._box == null, "Cross goes back to the shop")

	# pay and leave before the box has opened
	shop.take("lure:crappie_jig")
	shop.to_register()
	shop.press()
	await _f(3)
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	_expect(not shop.visible, "Circle leaves")
	await create_timer(3.0).timeout
	_expect(gs.lure_count(&"crappie_jig") == 3, "what you paid for is yours anyway")
	main._open_menu(shop)
	await _f(5)
	_expect(shop.visible and shop.cart.is_empty(), "and the shop opens again")
	shop.close()

	# clothing gets its own bay as soon as there's some in the data
	var coat := GearData.new()
	coat.id = &"test_coat"
	coat.display_name = "Test Coat"
	coat.category = "clothing"
	coat.price = 5
	var db = root.get_node("DB")
	db.gear[coat.id] = coat
	gs.cash = 5
	main._open_menu(shop)
	await _f(5)
	_expect(shop.bays.has("Clothing"), "clothing hangs in a bay of its own")
	shop.take("gear:test_coat")
	shop.to_register()
	shop.press()
	_expect(gs.has_gear(&"test_coat") and shop.refusal("gear:test_coat") == "Owned", "and can be bought once")
	shop.close()
	db.gear.erase(coat.id)
	print("shop test: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	quit(0 if _fails.is_empty() else 1)
