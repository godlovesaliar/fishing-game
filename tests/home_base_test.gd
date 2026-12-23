extends SceneTree
## The home base loop on Turner Pond: gathering, the axe and chopping, fire rings and
## fires, building a home up to a cabin, hauling junk to the dumpster, and the water
## clearing as the cleanup goes on.
##   godot --headless -s tests/home_base_test.gd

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
	var hb = root.get_node("HomeBase")
	var camp = root.get_node("Camp")
	var clock = root.get_node("WorldClock")
	var gs = root.get_node("GameState")
	var map = main.overworld.map
	var p = main.overworld.player

	# what the map gives
	_expect(hb.stones.size() > 40 and hb.sticks.size() > 40, "stones and sticks lie about (%d piles of stones, %d of sticks)" % [hb.stones.size(), hb.sticks.size()])
	_expect(hb.shore_junk.size() == 24 and hb.water_junk_total == 15, "24 pieces of shore junk and 15 in the water")
	_expect(hb.dumpster_pos != Vector2.INF and hb.axe_pos != Vector2.INF and hb.culvert_pos != Vector2.INF, "dumpster, axe stump and culvert jam are placed")
	_expect(hb.premade_rings == [Vector2i(28, 169)], "only the island keeps a premade fire ring (%s)" % [hb.premade_rings])
	_expect(hb.ring_near(Vector2i(78, 191)).x < 0, "the sand pit has no ring until you build one")

	# stones: the Square prompt, picking up, the pile disappearing
	var s: Dictionary = hb.stones[0]
	p.position = s.pos * 16.0
	for i in 3:
		await process_frame
	var labels: Array = main.overworld.prompts().map(func(x): return x[1])
	_expect(labels.has("Take stones"), "standing on stones offers Take stones (%s)" % [labels])
	p._interact()
	await create_timer(1.2).timeout   # (walk up, reach down, take it)
	_expect(hb.pack.stones == int(s.n) and hb.taken.has(s.id) and not main.iso.home._items.has(s.id), "picking up stones fills the pack and the pile goes (%d)" % hb.pack.stones)
	var k: Dictionary = hb.sticks[0]
	hb.act({"kind": "sticks", "id": k.id})
	_expect(hb.pack.sticks == int(k.n), "sticks go in the pack too")

	# the axe, then a tree
	var tree: Vector2 = hb.tree_near.call(Vector2(map.player_start) + Vector2(0.5, 0.5), 6.0)
	_expect(tree != Vector2.INF, "there's a tree near the start")
	_expect(hb.nearest(tree + Vector2(0.4, 0)).get("kind", "") != "tree", "no chopping without the axe")
	_expect(hb.nearest(hb.axe_pos).get("kind", "") == "axe", "the axe is in its stump on the island")
	hb.act(hb.nearest(hb.axe_pos))
	_expect(hb.has_axe, "took the axe")
	var t0: float = camp.now_abs()
	_expect(hb.chop(tree + Vector2(0.4, 0)), "chopped the tree")
	await process_frame
	_expect(hb.felled.size() == 1 and main.iso.trees.nearest_tree(tree, 0.05) == Vector2.INF, "the tree is down (gone from the woods)")
	_expect(camp.now_abs() - t0 >= hb.CHOP_MIN - 0.1, "felling takes time")
	var logs: Array = hb.dropped.filter(func(d): return d.kind == "log")
	_expect(logs.size() == 2, "two logs lie by the stump")
	for d in logs:
		hb.act({"kind": "log", "id": d.id})
	_expect(hb.pack.logs == 2 and hb.dropped.is_empty(), "picked up both logs")
	hb.pack.logs = 3
	hb.dropped.append({"id": "dx", "kind": "log", "x": 0.0, "y": 0.0})
	_expect(hb.act({"kind": "log", "id": "dx"}) == "Pack full", "only three logs at a time")
	hb.dropped.clear()

	# a fire ring at the sand pit, a fire, cooking
	var site := Vector2i(78, 191)
	hb.pack.stones = 7
	_expect(not hb.can_build_ring(site), "a ring takes eight stones")
	hb.pack.stones = 8
	_expect(hb.build_ring(site) and hb.ring_near(site).x >= 0, "built a fire ring at the sand pit")
	hb.pack.sticks = 3
	_expect(hb.light_fire(site) and hb.fire_near(site), "three sticks light a fire")
	await process_frame
	_expect(main.iso.home._fire_light != null, "the fire burns in the 3D world")
	hb.pack.logs = 1
	var left: float = hb.fire_hours_left()
	hb.add_log(site)
	_expect(hb.fire_hours_left() > left + 4.0, "a log keeps it going longer")
	clock.advance(8.0 * 60.0)
	_expect(not hb.fire_lit(), "the fire burns down")

	# make home and build it up
	camp.pitch(site)
	hb.make_home(site)
	hb.pack.logs = 3
	hb.pack.sticks = 4
	hb.unload_at(site)
	_expect(hb.pile.logs == 3 and hb.pack.logs == 0, "coming home, what you carry goes on the woodpile")
	_expect(not hb.can_build(site), "a platform takes four logs")
	hb.pile.logs = 28
	hb.pile.sticks = 12
	hb.pile.stones = 12
	var mults: Array = [hb.sleep_mult(site)]
	for lvl in 3:
		if lvl == 1:
			_expect(not hb.can_build(site), "the shack takes bought nails, tar paper and a door")
			for g in hb.LEVELS[2].gear:
				gs.gear[g] = 1
		_expect(hb.build(site), "built the %s" % hb.LEVELS[lvl + 1].name)
		mults.append(hb.sleep_mult(site))
	_expect(hb.home_level == 3 and mults[3] > mults[2] and mults[2] > mults[1] and mults[1] > mults[0], "each stage rests you better (%s)" % [mults])
	_expect(hb.ring_near(site, 0).x >= 0, "the cabin has a hearth")
	camp.pack_up()
	_expect(hb.can_sleep_at(site), "you can sleep in the cabin without the tent")

	# junk: reeled in, set down when the haul's full, dumped
	for i in hb.HAUL_MAX:
		hb.pulled_from_water("w%d" % i, "tire", Vector2(site) + Vector2(0.5, 0.5))
	_expect(hb.haul.size() == hb.HAUL_MAX, "the haul holds six")
	_expect(not hb.pulled_from_water("w6", "boot", Vector2(65.0, 160.0)) and hb.dropped.size() == 1, "a seventh is set down on the bank")
	var bank: Dictionary = hb.dropped[0]
	_expect(not map.is_water(Vector2i(floori(bank.x), floori(bank.y))), "on dry land")
	_expect(hb.nearest(hb.dumpster_pos).get("kind", "") == "dump", "Dump junk at the dumpster")
	hb.act(hb.nearest(hb.dumpster_pos))
	_expect(hb.haul.is_empty() and hb.water_dumped() == 6, "dumped six pieces")
	hb.act({"kind": "junk", "id": bank.id})
	var lj: Dictionary = hb.shore_junk[0]
	hb.act({"kind": "junk", "id": lj.id})
	await process_frame
	_expect(hb.haul.size() == 2 and not main.iso.content.junk_nodes[lj.id].visible, "shore junk goes in the haul and off the ground")
	hb.dump()
	# reeled in from the fishing view
	main._on_underwater_finished({"result": "junk", "junk": "bucket", "id": "w9", "message": "Junk Cleared (1/15)"})
	_expect(hb._in_haul("w9"), "junk reeled in goes in the haul")

	# the culvert
	_expect(hb.nearest(hb.culvert_pos + Vector2(-1.2, 1.0)).get("kind", "") == "culvert", "with the axe you can clear the culvert jam")
	hb.clear_culvert()
	_expect(hb.culvert_clear, "culvert cleared")

	# the water clears a little each day toward what you've done
	# (story mode: the dam and the barrel carry the water; junk only nudges it)
	var story = root.get_node("Story")
	story.flags["dam_flowing"] = true
	story.barrel = "gone"
	var target: float = hb.target_health()
	_expect(target > 0.35, "the work so far earns a cleaner pond (%.2f)" % target)
	var brown: Color = main.map_data.water_shallow
	var h0: float = hb.health
	clock.advance(24.0 * 60.0)
	await process_frame
	_expect(hb.health > h0 and hb.health <= h0 + hb.HEAL_PER_DAY + 0.001, "a day later the water is a step clearer (%.2f)" % hb.health)
	for i in 6:
		clock.advance(24.0 * 60.0)
	_expect(absf(hb.health - target) < 0.001, "and gets there in time")
	var now: Color = main.map_data.water_shallow
	_expect(now.b > brown.b + 0.05 and now.r < brown.r, "the water has gone from brown toward blue (%s -> %s)" % [brown, now])
	var sc: Color = main.iso.water_mat.get_shader_parameter("shallow_color")
	_expect(sc.is_equal_approx(now), "and the 3D lake shows it")

	# placing with the ghost: exactly where it stands, turned as you turned it
	var spot2 := Vector2(80.37, 194.61)
	p.position = (spot2 - Vector2(1.0, 0.0)) * 16.0
	p.facing = Vector2(1, 0)
	main._start_placing("ring")
	hb.pack.stones = 8
	await process_frame
	_expect(main.place_spot().distance_to(spot2) < 0.01, "the ghost stands a step ahead of the angler")
	_expect(main.iso.home._ghost != null, "the ghost shows in the 3D world")
	_expect(not hb.can_place("ring", Vector2(map.boat_start) + Vector2(0.5, 0.5)), "no fire ring on the water")
	main._place_yaw = 1.2
	main.place_here(spot2)
	var rt := Vector2i(80, 194)
	_expect(hb.rings.has(rt) and hb.ring_spot(rt).distance_to(spot2) < 0.001 and absf(hb.ring_yaw(rt) - 1.2) < 0.001, "the ring goes exactly there (%s)" % hb.ring_spot(rt))
	_expect(main.iso.home._ghost == null and not p.placing, "placing ends")
	_expect(not hb.can_place("tent", spot2 + Vector2(0.3, 0.0)), "a tent can't go on top of the ring")
	var tspot := spot2 + Vector2(-1.6, 1.4)
	main._start_placing("tent")
	main._place_yaw = -0.7
	main.place_here(tspot)
	_expect(camp.tent_spot() == tspot and absf(camp.camp_yaw + 0.7) < 0.001 and camp.camp_tile == Vector2i(floori(tspot.x), floori(tspot.y)), "the tent goes exactly there, turned")

	# chores: the axe swing and the quick pick-up, and walking up to a tree to chop it
	var am = main.iso.player_model
	_expect(am.act("pickup") < 1.0 and am.pose.chore == "pickup", "picking up is quick (under a second)")
	await create_timer(1.0).timeout
	var chop_len: float = am.act("chop")
	await create_timer(0.5).timeout
	_expect(chop_len > 2.0 and am.pose.chore == "chop" and am.pose.axe.visible, "chopping swings the axe")
	await create_timer(chop_len - 0.2).timeout
	_expect(not am.pose.axe.visible, "and puts it away")
	var tree2: Vector2 = hb.tree_near.call(Vector2(57.0, 162.0), 5.0)
	var n_felled: int = hb.felled.size()
	p.position = (tree2 + Vector2(0.95, 0.0)) * 16.0
	# chopping needs Square held the whole way: let go part way and nothing falls
	Input.action_press("interact")
	main._world_do({"kind": "tree", "id": "", "label": "Chop tree", "pos": tree2})
	await create_timer(1.2).timeout
	Input.action_release("interact")
	await create_timer(0.2).timeout
	_expect(p.busy_t <= 0.0 and am.state != "chore", "letting go of Square stops the chop")
	await create_timer(3.5).timeout
	_expect(hb.felled.size() == n_felled, "and the tree stays standing")
	p.position = (tree2 + Vector2(0.95, 0.0)) * 16.0
	Input.action_press("interact")
	main._world_do({"kind": "tree", "id": "", "label": "Chop tree", "pos": tree2})
	await create_timer(0.8).timeout
	_expect((p.position / 16.0).distance_to(tree2) < 0.6 and hb.felled.size() == n_felled, "walks up to the tree and starts swinging (it's still standing)")
	await create_timer(3.5).timeout
	Input.action_release("interact")
	_expect(hb.felled.size() == n_felled + 1, "the tree comes down on the last swing")

	# save and load
	var snap: Dictionary = hb.to_dict()
	gs.save_game()
	hb.pack.stones = 0
	hb.home_level = 0
	hb.felled.clear()
	hb.ring_spots.clear()
	camp.camp_spot = Vector2.INF
	hb.dumped.clear()
	hb.health = 0.0
	hb.has_axe = false
	gs.load_game()
	_expect(hb.ring_spot(rt).distance_to(spot2) < 0.001 and camp.tent_spot() == tspot, "exact spots are saved")
	_expect(hb.home_level == 3 and hb.felled.size() == 2 and hb.dumped.size() == snap.dumped.size() and absf(hb.health - float(snap.health)) < 0.001 and hb.has_axe, "the home base is saved")

	print("\nhome base test: %s" % ("PASS" if errors.is_empty() else "FAIL: " + ", ".join(errors)))
	quit(0 if errors.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		errors.append(what)
