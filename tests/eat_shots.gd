extends SceneTree
## Food and drink in the hand, close up: carried, at the mouth, half eaten, walking, by the
## rod, in the pack.   godot -s tests/eat_shots.gd   (screenshots: tests/screenshots/eat_*.png)
##   ONLY=coffee,mug  just some of them; POSE=1 only the poses, not the menus

const KINDS := ["sandwich", "coffee", "mug", "fish_sandwich", "cooked_fish", "canned_stew", "trail_mix", "apples"]


func _initialize() -> void:
	_run.call_deferred()


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/eat_" + n + ".png"))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var camp = root.get_node("Camp")
	var vp := SubViewport.new()
	vp.size = Vector2i(420, 520)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.45, 0.52, 0.5)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.85)
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 25, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	var a = load("res://scripts/iso/angler.gd").new()
	a.scale = Vector3.ONE * (1.8 / 0.78)
	vp.add_child(a)
	a.play("idle", 0.0)
	var eat = load("res://scripts/iso/eat_pose.gd").on(a)
	eat.free = true
	var only := OS.get_environment("ONLY").split(",", false)
	var strip: Image = null
	for kind in KINDS:
		if not only.is_empty() and not kind in only:
			continue
		var id := StringName("coffee" if kind == "mug" else kind)
		camp.held = {}
		camp.food = {id: 1}
		camp.cooked = [{"species": "largemouth", "weight": 1.5}] if id == &"cooked_fish" else []
		camp.hold(id, kind == "mug")
		var row: Array[Image] = []
		for step in ["carry", "side", "mouth", "mouth_side", "half", "half_mouth", "walk"]:
			if step == "half":
				camp.held.left = 3
				eat._full = eat._left()
				eat.food.set_left(eat._full)
			eat.weight = 1.0
			var side: bool = step.ends_with("side")
			cam.position = Vector3(2.3, 1.55, 0.5) if side else Vector3(0.7, 1.55, 2.2)
			cam.look_at(Vector3(0, 1.3, 0.15))
			a.play("walk" if step == "walk" else "idle", 0.0)
			for i in 8:
				eat._t = 0.8 if "mouth" in step else -1.0
				eat._bitten = true
				eat.weight = 1.0
				await process_frame
			await RenderingServer.frame_post_draw
			row.append(vp.get_texture().get_image())
		var out := Image.create(420 * row.size(), 520, false, row[0].get_format())
		for i in row.size():
			out.blit_rect(row[i], Rect2i(0, 0, 420, 520), Vector2i(420 * i, 0))
		out.resize(out.get_width() / 2, out.get_height() / 2)
		out.save_png(ProjectSettings.globalize_path("res://tests/screenshots/eat_" + kind + ".png"))
	quit()
