extends SceneTree
## Close-up screenshots of the angler model in a handful of its animations.
##   godot -s tests/angler_shots.gd      (saves to tests/screenshots/angler_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	root.size = Vector2i(900, 1000)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.36, 0.45, 0.38)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	world.add_child(sun)
	var angler := Angler.new()
	world.add_child(angler)
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF
	world.add_child(cam)
	var h: float = Angler.HEIGHT
	var views := {
		"iso": [Vector3(1.1, 1.3, 1.1) * h, Vector3(0, 0.5, 0) * h, 40.0],
		"front": [Vector3(0.25, 0.75, 1.6) * h, Vector3(0, 0.55, 0) * h, 40.0],
		"face": [Vector3(0.2, 0.98, 0.5) * h, Vector3(0, 0.9, 0) * h, 40.0],
	}
	var poses := [["idle", 0.5], ["walk", 0.4], ["cast", 1.45], ["cast", 2.2], ["hold", 1.0], ["dig", 1.5], ["sleep_b", 0.5], ["land", 1.2]]
	for pose in poses:
		angler.play(pose[0], 0.0)
		angler.anim.seek(pose[1], true)
		angler.anim.speed_scale = 0.0
		for v in (["iso", "front", "face"] if pose[0] in ["idle", "hold"] else ["iso"]):
			cam.fov = views[v][2]
			cam.look_at_from_position(views[v][0], views[v][1])
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/angler_%s_%s_%s.png" % [shots_dir, pose[0], str(pose[1]).replace(".", "_"), v])
	quit()
