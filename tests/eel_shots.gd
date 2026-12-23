extends SceneTree
## The American eel swimming (fish shader's snake wave), its page in the 'Gwam fish log,
## and one in Turner Pond at night.
##   godot -s tests/eel_shots.gd      (saves tests/screenshots/eel_*.png)
## EEL_SHOT=swim, log or pond picks one.

var shots_dir := "res://tests/screenshots"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	match OS.get_environment("EEL_SHOT"):
		"swim": await _swim()
		"log": await _log()
		_: await _pond()
	quit(0)


func _swim() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.42, 0.5, 0.46)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.0, 10), Vector3.ZERO)
	for i in 6:   # still, cruising at three moments, darting, thrashing
		var m := (load("res://assets/models/items/species/american_eel.glb") as PackedScene).instantiate() as Node3D
		m.position.y = 0.4 - i * 0.16
		world.add_child(m)
		var amp: float = [0.0, 0.16, 0.16, 0.16, 0.42, 0.6][i]
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			for k in mi.mesh.get_surface_count():
				var src := mi.mesh.surface_get_material(k) as BaseMaterial3D
				var mat := ShaderMaterial.new()
				mat.shader = load("res://assets/shaders/fish.gdshader")
				mat.set_shader_parameter("tex", src.albedo_texture)
				mat.set_shader_parameter("cut", 0.0 if src.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED else 1.0)
				mat.set_shader_parameter("snake", 0.0 if i == 0 else 0.035 + 0.08 * amp)
				mat.set_shader_parameter("snake_phase", i * 1.7)
				mi.set_surface_override_material(k, mat)
	await _frames(6)
	await _shot("eel_swim")


func _log() -> void:
	var log_menu = load("res://scripts/ui/fish_log_menu.gd").new()
	var map: Resource = load("res://data/maps/agawam_mill_pond.tres")
	var fl = root.get_node("FishLog")
	for sp in map.species:
		fl.entries[sp.id] = {"caught": 1, "seen": true, "best_weight": 1.6, "best_length": 24.0, "best_lure": "Nightcrawlers", "first_day": 3}
	log_menu.map_data = map
	root.add_child(log_menu)
	if log_menu.has_method("open"):
		log_menu.open()
	await _frames(6)
	log_menu._show(map.species[map.species.size() - 1])
	await _frames(6)
	await _shot("eel_log")


func _pond() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"overcast")
	await _frames(5)
	main.help.close()
	clock.paused = true
	clock.minutes = 21.5 * 60.0
	var eel: Resource = load("res://data/species/american_eel.tres")
	var n := 0
	for r in main.population.fish:
		if r.species == eel:
			n += 1
	var kinds := {}
	for r in main.population.fish:
		kinds[String(r.species.id)] = kinds.get(String(r.species.id), 0) + 1
	print(kinds)
	print("fish in Turner today %d, eels %d" % [main.population.fish.size(), n])
	for hr in [2.0, 12.0, 22.0]:
		print("activity at %d:00 = %.2f" % [int(hr), eel.activity_at(hr, &"overcast", 74.0)])
	var from: Vector2 = main.overworld.player.position + Vector2(40, -200)
	var to := from + Vector2(150, 0)
	for k in 3:   # three eels along the line
		main.population.fish.append({"species": eel, "weight": [0.8, 2.0, 4.0][k], "home": from + Vector2(90 + k * 25, 0),
			"depth": 1.0 + k * 0.3, "phase": 0.0})
	main._on_cast_landed(from, to, true)
	await _frames(70)
	print("eels in the side view: ", main.underwater.fish.filter(func(f): return f.species == eel).size())
	await _shot("eel_pond")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
