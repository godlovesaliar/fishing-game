extends SceneTree
## A sheet of every lure and bait model, lit like the menus.
##   godot --resolution 1800x1400 -s tests/lure_sheet.gd -- <out.png> [ids...]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ids: Array = Array(args.slice(1))
	if ids.is_empty():
		for f in ResourceLoader.list_directory("res://assets/models/items/lures"):
			if f.ends_with(".glb"):
				ids.append(f.get_basename())
		ids.append("../prey/crayfish")
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.80, 0.72, 0.58)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.environment.ambient_light_energy = 0.7
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	world.add_child(sun)
	root.msaa_3d = Viewport.MSAA_4X
	var cols := 4 if ids.size() > 4 else 2
	var i := 0
	for id in ids:
		var m := (load("res://assets/models/items/lures/%s.glb" % id) as PackedScene).instantiate() as Node3D
		var holder := Node3D.new()
		holder.add_child(m)
		var box: AABB = load("res://scripts/ui/item_view.gd")._bounds(holder)
		var k := 1.9 / maxf(box.size.x, maxf(box.size.y, box.size.z))
		holder.scale = Vector3.ONE * k
		m.position = -box.get_center()
		holder.rotation = Vector3(0.0, -0.35, 0.0)
		holder.position = Vector3((i % cols) * 2.3, -(i / cols) * 1.35, 0)
		world.add_child(holder)
		i += 1
	var rows := ceili(ids.size() / float(cols))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	world.add_child(cam)
	cam.size = maxf(rows * 1.35 + 0.1, cols * 2.3 / (float(root.size.x) / root.size.y))
	var mid := Vector3((cols - 1) * 1.15, -(rows - 1) * 0.675, 0)
	cam.look_at_from_position(mid + Vector3(0, 3, 10), mid)
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	quit()
