extends SceneTree
## Story mode: the opening's scenes, starting with no rod, the shopkeeper's gift, the
## journal, and the goals ticking over.
##   godot -s tests/story_shots.gd      (saves to tests/screenshots/story_*.png)

var shots_dir := "res://tests/screenshots"
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("story_" + n + ".png")))


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var gs = root.get_node("GameState")
	var story = root.get_node("Story")
	gs.new_game()
	gs.reset_progress()   # (a fresh story: no rod)
	story.talks = true
	root.get_node("GameInput").using_pad = true
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	check(not gs.has_rod(), "a new story starts with no rod")
	check(gs.cash == 7, "and $7")
	check(story.goal_open("bait_shop"), "first goal: the bait shop")
	check(story.found.has("note"), "the envelope note is in the finds")
	# the opening
	main.play_opening()
	await _wait(1.2)
	await _shot("1_kitchen_a")
	await _wait(4.5)
	await _shot("1_kitchen_b")
	main.opening.next()
	await _wait(0.9)
	await _shot("2_paper_0")
	for i in 3:
		main.opening.next()
		await _wait(0.9)
	await _shot("2_paper_3")
	main.opening.next()
	await _wait(3.5)
	await _shot("3_deeds")
	main.opening.next()
	await _wait(1.0)
	var ed = main.ui_root.get_node_or_null("AnglerEditor")
	check(ed != null, "then you make your angler")
	var back := InputEventAction.new()
	back.action = "cancel"
	back.pressed = true
	Input.parse_input_event(back)
	await _wait(0.5)
	check(is_instance_valid(ed) and not ed._leaving, "and there's no backing out of it")
	await _shot("3b_angler")
	ed._close(true)
	await _wait(0.3)
	await _wait(2.6)
	await _shot("4_arrival")
	await _wait(3.0)
	check(main.opening == null, "the opening ends in the world")
	await _wait(1.5)
	await _shot("5_back")
	# casting with no rod does nothing
	main.overworld.player._start_aim()
	check(main.overworld.player.state != main.overworld.player.State.AIM, "no rod, no cast")
	# the shop: the shopkeeper's gift
	main._open_menu(main.shop)
	await _wait(1.6)
	await _shot("6_shop_hello")
	var shop = main.shop
	var ev := InputEventAction.new()
	ev.action = "ui_accept"
	ev.pressed = true
	for i in 2:
		shop._talk_input(ev)
		await _wait(0.3)
	await _shot("6_shop_gift")
	for i in 2:
		shop._talk_input(ev)
		await _wait(0.3)
	check(gs.has_rod() and gs.equipped_rod == &"princess_rod", "the shopkeeper gives you the princess rod")
	check(story.goal_done("bait_shop") and story.goal_open("first_fish") and story.goal_open("camp"), "goals move on")
	await _wait(0.5)
	await _shot("6_shop_choices")
	shop._choice = 1
	shop._talk_input(ev)
	await _wait(0.4)
	await _shot("6_shop_ask")
	shop.close()
	await _wait(0.6)
	# the journal
	main._open_menu(main.journal)
	await _wait(1.8)
	await _shot("7_journal_goals")
	main.journal.turn(3)
	await _wait(1.0)
	await _shot("7_journal_finds")
	main.journal.close()
	await _wait(0.5)
	main._open_menu(main.help)
	await _wait(0.8)
	await _shot("8_pause")
	main.help.close()
	await _wait(0.5)
	# catching a fish, then asking about the water opens the dam
	story.on_catch()
	check(story.goal_open("ask_water"), "a catch opens 'ask about the water'")
	story.on_asked_water()
	check(story.goal_open("dam"), "asking opens the dam goal")
	main.overworld.player.position = Vector2(39.5, 218.5) * 16.0
	await _wait(1.2)
	check(story.goals.dam.steps.has("look"), "walking up to the dam ticks 'look at the dam'")
	await _shot("9_dam_thought")
	print("%d failed" % fails)
	quit()
