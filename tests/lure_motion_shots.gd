extends SceneTree
## Lures at work in the side view: each is cast in open water, falls, rests and is twitched,
## with a cropped picture of it at every frame asked for.
##   godot --resolution 2560x1440 --fixed-fps 30 -s tests/lure_motion_shots.gd -- <folder> <lure id> <script>
## The script is letters, one a step: f a frame, F a frame with a picture, t a twitch,
## r a frame of reeling, R the same with a picture. "10F" repeats.

var main
var uw

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	# Draws only the frames it saves. (Needs --fixed-fps; take this out if the game gets GPU particles.)
	RenderingServer.render_loop_enabled = false
	root.get_node("GameState").new_game()
	main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	for k in 20:
		await process_frame
	if main.help.visible:
		main.help.close()
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.paused = true
	clock.minutes = 11.0 * 60.0
	uw = main.underwater
	var gs = root.get_node("GameState")
	var pl = main.overworld.player
	pl.position = Vector2(62.5, 149.5) * 16.0
	for j in range(1, args.size() - 1, 2):
		var id: String = args[j]
		gs.tackle[StringName(id)] = 5
		gs.equipped_lure = StringName(id)
		gs.bobber_depth_m = 1.0
		await process_frame
		main._on_cast_landed(pl.position, pl.position + Vector2(-0.924, -0.383) * 5.0 * 16.0, false)
		for f in uw.fish:
			f.hunger = 0.0
			f.cooldown = 9999.0
		for k in 22:
			await process_frame
		await _play(args[0], id, args[j + 1])
		uw._end({"result": "cancel"})
		await process_frame
	quit()


func _play(dir: String, id: String, steps: String) -> void:
	var n := 0
	var num := ""
	for c in steps:
		if c.is_valid_int():
			num += c
			continue
		for k in maxi(1, int(num)):
			if c == "t":
				for down in [true, false]:
					var e := InputEventAction.new()
					e.action = "rod"
					e.pressed = down
					Input.parse_input_event(e)
					await process_frame
				continue
			if c in ["r", "R"]:
				Input.action_press("reel", 0.7)
			else:
				Input.action_release("reel")
			RenderingServer.render_loop_enabled = c in ["F", "R"]
			await process_frame
			if c in ["F", "R"]:
				await RenderingServer.frame_post_draw
				RenderingServer.render_loop_enabled = false
				_picture("%s/%s_%03d.png" % [dir, id, n])
				n += 1
		num = ""
	Input.action_release("reel")


## The part of the screen round the lure, 640 x 400 px of a 2K screen.
func _picture(path: String) -> void:
	var img := root.get_texture().get_image()
	var k := img.get_width() / 480.0
	var p: Vector2 = (uw.bait_point() + uw.position) * k
	var half := Vector2(60, 37.5) * k
	p = p.clamp(half, Vector2(img.get_size()) - half)
	img.get_region(Rect2i(p - half, half * 2.0)).save_png(path)
