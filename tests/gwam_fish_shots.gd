extends SceneTree
## The 'Gwam's new fish models side by side (tools/blender/build_fish.py), from the side
## and a little above. Saves tests/screenshots/gwam_fish.png.

const IDS := ["white_perch", "bluegill", "pumpkinseed", "common_carp", "bowfin", "white_sucker", "yellow_perch", "largemouth_bass"]


func _initialize() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.66)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_energy = 0.6
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0)
	root.add_child(sun)
	for i in IDS.size():
		var path := "res://assets/models/items/species/%s.glb" % IDS[i]
		var scn := load(path) as PackedScene
		if scn == null:
			print("missing ", path)
			continue
		var m := scn.instantiate() as Node3D
		m.position = Vector3(-0.55 + (i % 2) * 1.15, 1.5 - (i / 2) * 0.42, 0)
		m.rotation.y = PI
		root.add_child(m)
		var l := Label3D.new()
		l.text = IDS[i]
		l.pixel_size = 0.002
		l.position = m.position + Vector3(0, -0.17, 0)
		root.add_child(l)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.9
	cam.position = Vector3(0, 0.85, 3)
	root.add_child(cam)
	cam.current = true
	for k in 8:
		await process_frame
	var img := get_root().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("res://tests/screenshots")
	img.save_png("res://tests/screenshots/gwam_fish.png")
	print("saved")
	quit()
