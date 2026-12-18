extends SceneTree
## Gear and the bait shack: buying and fitting gear, what it does.
##   godot --headless -s tests/store_test.gd

var errors: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if FileAccess.file_exists("user://test_save.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_save.json"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.help.close()
	var gs = root.get_node("GameState")
	var db = root.get_node("DB")
	var camp = root.get_node("Camp")
	gs.cash = 1000

	_expect(db.reels.size() >= 4 and db.gear.size() >= 7 and db.food.size() >= 3 and db.lures.size() >= 14, "store data loads (%d reels, %d gear, %d foods, %d lures)" % [db.reels.size(), db.gear.size(), db.food.size(), db.lures.size()])
	_expect(gs.reel().id == &"push_button", "story mode starts on the princess rod's push-button reel")
	_expect(gs.buy_rod(&"medium_spinning") and gs.cash == 970, "the old starter spinning rod sells for $30")
	_expect(gs.reel().id == &"basic_spinning", "and comes with a basic spinning reel")
	_expect(not gs.buy_reel(&"highspeed_baitcast"), "a baitcast reel won't go on a spinning rod")
	var speed0: float = gs.reel_speed()
	_expect(gs.buy_reel(&"smooth_spinning") and gs.reel_speed() > speed0, "a smooth spinning reel winds in faster")
	_expect(gs.buy_rod(&"heavy_baitcaster") and gs.reel().id == &"basic_baitcast", "a new baitcaster comes with a basic baitcast reel")
	gs.equip_rod(&"medium_spinning")
	_expect(gs.reel().id == &"smooth_spinning", "each rod keeps its own reel")

	# wire leaders: bought in threes, one lost with the lure
	_expect(gs.buy_gear(&"wire_leader") and gs.leader_on() and int(gs.gear[&"wire_leader"]) == 3, "wire leaders come in threes and go on")
	gs.add_tackle(&"inline_spinner", 1)
	gs.lose_rig(&"inline_spinner")
	_expect(int(gs.gear[&"wire_leader"]) == 2, "losing a lure loses its leader")

	# bite-offs: a pickerel can cut light line, not a leader
	var pick = db.species[&"chain_pickerel"]
	var cuts := [0, 0]
	for k in 2:
		for i in 200:
			var f := FightLogic.new()
			f.rng.seed = i
			f.setup(pick, 2.0, db.rods[&"medium_spinning"], db.lines[&"mono_6"], "treble", 0.7, 12.0)
			f.sharp_teeth = true
			f.bite_proof = k == 1
			for s in 3000:
				var e := f.step(1.0 / 60.0, 0.5, false)
				if e == "bitten":
					cuts[k] += 1
				if not e in ["", "jump", "surge", "charge"]:
					break
	_expect(cuts[0] > 10 and cuts[1] == 0, "pickerel bite through 6 lb mono sometimes (%d of 200), never through a leader" % cuts[0])

	# camp gear
	_expect(not gs.buy_gear(&"tent"), "you already own the tent")
	var cap0: int = camp.food_capacity()
	gs.buy_gear(&"cooler")
	_expect(camp.food_capacity() == cap0 + 6, "a cooler carries six more meals")
	camp.food.clear()
	for i in 20:
		camp.add_food(&"sandwich")
	_expect(camp.food_count() == camp.food_capacity(), "you can't carry more food than your pack holds")

	# freshness: day-old fish lose value without a cooler
	var fish := {"species": "largemouth", "weight": 3.0, "length": 16.0, "lure": "x", "caught_at": camp.now_abs() - 2000.0}
	var fresh: int = gs.creel_fish_value(fish)
	gs.gear.erase(&"cooler")
	var stale: int = gs.creel_fish_value(fish)
	_expect(stale < fresh, "a two-day-old bass sells for less without a cooler ($%d vs $%d)" % [stale, fresh])

	# depth finder readout
	gs.buy_gear(&"depth_finder")
	main.overworld.player.in_boat = true
	main.overworld.boat.position = Vector2(24, 190) * 16.0
	_expect(main._depth_readout().begins_with("Under the boat"), "the depth finder reads the depth under the boat: %s" % main._depth_readout())
	main.overworld.player.in_boat = false

	# gear survives a save and load
	gs.save_game()
	gs.owned_reels.clear()
	gs.gear.clear()
	gs.load_game()
	_expect(&"smooth_spinning" in gs.owned_reels and gs.has_gear(&"depth_finder"), "reels and gear are saved")

	# the shop: every bay has something in it, and everything in the data is for sale
	var shop = main.shop
	await shop.open()
	for i in shop.bays.size():
		shop.go_to(i)
		_expect(not shop.view.wall_keys(i).is_empty() and shop._sel != "", "the %s bay is stocked" % shop.bays[i])
	var sold: int = db.lures.values().filter(func(l): return l.sold).size() + db.lines.values().filter(func(l): return l.needs_flag == "").size() + db.rods.values().filter(func(r): return r.sold).size() + db.gear.values().filter(func(g): return g.needs_flag == "").size() + db.food.size() + db.reels.values().filter(func(r): return not r.basic).size()
	_expect(shop._entries.size() == sold, "everything is on the wall (%d of %d)" % [shop._entries.size(), sold])
	shop.close()

	print("\nstore test: %s" % ("PASS" if errors.is_empty() else "FAIL: " + ", ".join(errors)))
	quit(0 if errors.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		errors.append(what)
