extends SceneTree
## Contact sheets of every item model in assets/models/items, one per category.
##   godot -s tests/item_shots.gd      (saves to tests/screenshots/items_<category>.png)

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
	env.environment.background_color = Color(0.80, 0.72, 0.58)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.7
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	world.add_child(cam)
	var base := "res://assets/models/items"
	for cat in DirAccess.get_directories_at(base):
		var holder := Node3D.new()
		world.add_child(holder)
		var files := []
		for f in DirAccess.get_files_at(base + "/" + cat):
			if f.ends_with(".glb"):
				files.append(f)
		files.sort()
		var cols := 4
		var i := 0
		for f in files:
			var m := (load(base + "/" + cat + "/" + f) as PackedScene).instantiate() as Node3D
			var box := _aabb(m)
			var s: float = 1.6 / maxf(box.size.x, maxf(box.size.y, box.size.z))
			m.scale = Vector3.ONE * s
			m.rotation_degrees = Vector3(0, -30, 0)
			m.position = Vector3((i % cols) * 2.2, -(i / cols) * 2.0, 0)
			holder.add_child(m)
			i += 1
		var rows := int(ceil(files.size() / float(cols)))
		cam.size = maxf(rows * 2.0 + 0.4, 5.2)
		cam.look_at_from_position(Vector3(3.3, -(rows - 1) * 1.0 + 3.0, 10), Vector3(3.3, -(rows - 1) * 1.0, 0))
		for k in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/items_%s.png" % [shots_dir, cat])
		holder.free()
	quit()


func _aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out
