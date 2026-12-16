extends SceneTree
## Screenshots of the jon boat with the angler seated at the tiller.
##   godot -s tests/boat_shots.gd      (saves to tests/screenshots/boat_*.png)

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.30, 0.42, 0.46)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	world.add_child(sun)
	var s: float = Angler.HEIGHT / Angler.RIG_HEIGHT
	var boat := (load("res://assets/models/boat/boat.glb") as PackedScene).instantiate() as Node3D
	boat.scale = Vector3.ONE * s
	world.add_child(boat)
	var angler := Angler.new()
	world.add_child(angler)
	angler.position = Vector3(-0.93, 0.11, 0.3) * s   # IsoWorld.BOAT_SEAT
	angler.rotation.y = PI / 2.0      # Mixamo rigs face +Z; the bow is +X
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF
	cam.fov = 40.0
	world.add_child(cam)
	for i in 3:
		await process_frame
	angler.play("drive", 0.0)
	var views := {"iso": Vector3(1.6, 1.5, 1.6), "stern": Vector3(-1.5, 0.9, -0.9), "back": Vector3(-1.9, 0.7, 0.15), "side": Vector3(-0.3, 0.5, 1.8)}
	for v in views:
		cam.look_at_from_position(views[v] + Vector3(-0.3, 0, 0), Vector3(-0.3, 0.15, 0))
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/boat_%s.png" % [shots_dir, v])
	# under way: slide the boat along +X at full speed with its wake, over a flat stand-in lake
	var lake := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	lake.mesh = pm
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.22, 0.36, 0.42)
	lake.material_override = lm
	world.add_child(lake)
	var wake := BoatWake.new()
	world.add_child(wake)
	var x := 0.0
	for i in 150:
		x += 1.2 / 60.0
		boat.position = Vector3(x, 0.02, 0)
		angler.position = boat.position + Vector3(-0.93, 0.11, 0.3) * s
		wake.position = Vector3(x, 0.04, 0)
		wake.drive(1.0, 1.0 / 60.0)
		cam.look_at_from_position(Vector3(x + 0.6, 2.6, 2.6), Vector3(x - 0.6, 0.0, 0))
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/boat_wake.png" % shots_dir)
	quit()
