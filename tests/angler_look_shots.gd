extends SceneTree
## Line-ups of anglers in different looks (body types, hair, facial hair, hats and
## clothes) for checking the Create an Angler meshes.
##   godot -s tests/angler_look_shots.gd      (saves to tests/screenshots/look_*.png)

var shots_dir := "res://tests/screenshots"
var world: Node3D
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _shot(n: String) -> void:
	await _f(6)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join("look_" + n + ".png")))


func _lineup(looks: Array, anim := "idle", t := 0.5, gap := 0.62) -> Array:
	for c in world.get_children():
		if c.is_in_group("angler"):
			c.free()
	var out := []
	for i in looks.size():
		var a = load("res://scripts/iso/angler.gd").new()
		world.add_child(a)
		a.position = Vector3((i - (looks.size() - 1) * 0.5) * gap, 0, 0)
		var gear := {}                       # waders and the rain jacket are gear, worn over the look
		if looks[i].get("bottom", "") == "Waders":
			gear["bottom"] = "Waders"
		if looks[i].get("jacket", "") == "Rain":
			gear["jacket"] = "Rain"
			gear["jacket_color"] = looks[i].get("jacket_color", "")
		a.restyle(load("res://scripts/iso/angler_look.gd").complete(looks[i]), gear)
		a.play(anim, 0.0)
		a.anim.seek(t, true)
		a.anim.speed_scale = 0.0
		out.append(a)
	return out


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	root.size = Vector2i(2400, 1200)
	world = Node3D.new()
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
	sun.rotation_degrees = Vector3(-40, 25, 0)
	world.add_child(sun)
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF
	world.add_child(cam)
	cam.fov = 30.0
	var only: String = OS.get_environment("LOOK_ONLY")

	if only == "" or only == "bodies":
		var looks := []
		for body in ["m", "f"]:
			for build in ["thin", "normal", "heavy"]:
				looks.append({"body": body, "build": build, "top": "Tee", "bottom": "Shorts", "hat": "", "beard": "",
					"hair": "Short" if body == "m" else "Long", "top_color": "Gray", "bottom_color": "Khaki"})
		_lineup(looks)
		cam.look_at_from_position(Vector3(0, 0.45, 4.4), Vector3(0, 0.40, 0))
		await _shot("bodies_front")
		cam.look_at_from_position(Vector3(2.4, 0.9, 2.4), Vector3(0, 0.38, 0))
		await _shot("bodies_iso")
		for l in looks:
			l.top = "Tank"
			l.top_color = "White"
		_lineup(looks)
		cam.look_at_from_position(Vector3(0, 0.45, 4.4), Vector3(0, 0.40, 0))
		await _shot("bodies_tank")

	if only == "" or only == "fit":
		# every body in a tank top and shorts, from four sides: posture, chest, neck, hands, clipping
		var looks := []
		for body in ["m", "f"]:
			for build in ["thin", "normal", "heavy"]:
				looks.append({"body": body, "build": build, "top": OS.get_environment("LOOK_TOP") if OS.get_environment("LOOK_TOP") != "" else "Tank",
					"bottom": OS.get_environment("LOOK_BOTTOM") if OS.get_environment("LOOK_BOTTOM") != "" else "Shorts",
					"vest": OS.get_environment("LOOK_VEST"), "jacket": OS.get_environment("LOOK_JACKET"),
					"hat": "", "beard": "", "hair": "Short" if body == "m" else "Bun", "top_color": "White", "bottom_color": "Khaki"})
		var team := _lineup(looks, "idle", 0.5, 0.5)
		cam.fov = 20.0
		var i := 0
		for at in [Vector3(0, 0.5, 4.4), Vector3(4.4, 0.5, 0), Vector3(0, 0.5, -4.4), Vector3(-3.1, 0.5, 3.1)]:
			for a in team:
				a.rotation.y = 0.0 if i != 1 else PI * 0.5
				a.position = Vector3(a.position.x + a.position.z, 0, 0)
			if i == 1:
				at = Vector3(0, 0.5, 4.4)
			cam.look_at_from_position(at, Vector3(0, 0.44, 0))
			await _shot("fit_" + ["front", "side", "back", "quarter"][i])
			i += 1
		cam.fov = 30.0

	if only == "" or only == "rod":
		# the rod: in the hand (reel under a spinning rod), and slung on the back on a thin and a heavy body
		var looks := [{"top": "Tee", "top_color": "Gray", "hat": ""}, {"top": "Tee", "top_color": "Gray", "hat": "", "build": "thin"},
			{"top": "Flannel", "jacket": "Rain", "build": "heavy", "hat": "Cap"}, {"body": "f", "top": "Tank", "bottom": "Shorts", "hair": "Ponytail", "hat": ""}]
		var team := _lineup(looks, "idle", 0.5, 0.7)
		team[1].set_rod_stowed(false)
		cam.fov = 20.0
		await _f(40)
		var i := 0
		for at in [Vector3(0, 0.5, 4.4), Vector3(-3.1, 0.6, 3.1), Vector3(0, 0.5, -4.4), Vector3(3.1, 0.6, -3.1)]:
			cam.look_at_from_position(at, Vector3(0, 0.44, 0))
			await _shot("rod_" + ["front", "quarter", "back", "back_quarter"][i])
			i += 1
		cam.fov = 30.0

	if only == "" or only == "outfits":
		var looks := [
			{"top": "Flannel", "bottom": "Waders", "hat": "Cap", "beard": "Stubble"},
			{"top": "Tee", "bottom": "Overalls", "hat": "CapBack", "hat_color": "Navy", "top_color": "White", "beard": "Full", "build": "heavy"},
			{"top": "LongSleeve", "top_color": "Navy", "bottom": "Pants", "vest": "Fishing", "hat": "Bucket", "beard": "Goatee"},
			{"body": "f", "top": "Flannel", "top_color": "Blue", "bottom": "Pants", "bottom_color": "Khaki", "jacket": "Rain", "jacket_color": "Yellow", "hat": "Beanie", "hair": "Ponytail", "hair_color": "Blonde"},
			{"body": "f", "build": "heavy", "top": "Tank", "top_color": "Red", "bottom": "Shorts", "bottom_color": "Jeans", "hat": "Cap", "hat_color": "Green", "hair": "Bun", "hair_color": "Black", "skin": "Brown"},
			{"body": "m", "build": "thin", "top": "Tee", "top_color": "Green", "bottom": "Waders", "vest": "Fishing", "vest_color": "Blaze", "hat": "Beanie", "hat_color": "Blaze", "beard": "Moustache", "hair": "Medium", "hair_color": "Gray", "skin": "Dark"},
		]
		_lineup(looks)
		cam.look_at_from_position(Vector3(0, 0.45, 4.4), Vector3(0, 0.40, 0))
		await _shot("outfits_front")
		cam.look_at_from_position(Vector3(0, 0.6, -3.2), Vector3(0, 0.40, 0))
		await _shot("outfits_back")
		cam.look_at_from_position(Vector3(2.4, 1.9, 2.4), Vector3(0, 0.3, 0))
		await _shot("outfits_iso")
		_lineup(looks, "hold", 1.0)
		cam.look_at_from_position(Vector3(2.4, 1.9, 2.4), Vector3(0, 0.3, 0))
		await _shot("outfits_hold")

	if only == "" or only == "heads":
		# close line-ups of heads: hair (also under a hat), facial hair, hats
		var looks := []
		for h in ["", "Short", "Medium", "Long", "Ponytail", "Bun"]:
			looks.append({"hair": h, "hat": "", "beard": "", "top": "Tee", "top_color": "Gray", "body": "f" if h in ["Long", "Ponytail", "Bun"] else "m"})
		_lineup(looks, "idle", 0.5, 0.25)
		cam.fov = 17.0
		cam.look_at_from_position(Vector3(0, 0.70, 2.6), Vector3(0, 0.66, 0))
		await _shot("hair_front")
		cam.look_at_from_position(Vector3(1.3, 0.80, -2.3), Vector3(0, 0.66, 0))
		await _shot("hair_back")
		for l in looks:
			l.hat = "Cap"
		_lineup(looks, "idle", 0.5, 0.25)
		await _shot("hair_cap_back")
		looks = []
		for b in ["", "Stubble", "Moustache", "Goatee", "Full"]:
			looks.append({"beard": b, "hat": "", "hair": "Short", "hair_color": "Brown", "top": "Tee", "top_color": "Gray"})
		looks.append({"beard": "Full", "hat": "", "hair": "Short", "hair_color": "Red", "build": "heavy", "top": "Tee", "top_color": "Gray"})
		_lineup(looks, "idle", 0.5, 0.25)
		cam.look_at_from_position(Vector3(0, 0.70, 2.6), Vector3(0, 0.66, 0))
		await _shot("beards_front")
		looks = []
		for h in ["", "Cap", "CapBack", "Bucket", "Beanie"]:
			looks.append({"hat": h, "hair": "Long" if h == "Beanie" else "Short", "body": "f" if h == "Beanie" else "m", "top": "Tee", "top_color": "Gray"})
		looks.append({"hat": "Cap", "hair": "Ponytail", "body": "f", "top": "Tee", "top_color": "Gray"})
		_lineup(looks, "idle", 0.5, 0.25)
		cam.look_at_from_position(Vector3(0, 0.70, 2.6), Vector3(0, 0.66, 0))
		await _shot("hats_front")
		cam.look_at_from_position(Vector3(1.6, 0.95, 2.0), Vector3(0, 0.66, 0))
		await _shot("hats_iso")
		cam.fov = 30.0
	if only == "" or only == "faces":
		var looks := [
			{"hat": "", "beard": "", "hair": "Short"},
			{"body": "f", "hat": "", "hair": "Long", "beard": ""},
			{"hat": "", "beard": "Stubble", "hair": "Medium", "skin": "Tan"},
			{"body": "f", "hat": "", "hair": "Ponytail", "hair_color": "Blonde", "skin": "Light", "beard": ""},
			{"hat": "", "beard": "Full", "hair": "", "skin": "Dark", "build": "heavy"},
			{"body": "f", "hat": "", "beard": "", "hair": "Bun", "hair_color": "Gray", "build": "heavy"},
		]
		_lineup(looks, "idle", 0.5, 0.25)
		cam.fov = 17.0
		cam.look_at_from_position(Vector3(0, 0.70, 2.2), Vector3(0, 0.68, 0))
		await _shot("faces_front")
		cam.look_at_from_position(Vector3(1.2, 0.74, 1.8), Vector3(0, 0.67, 0))
		await _shot("faces_three_quarter")
		_lineup([looks[0]], "idle", 0.5)
		cam.fov = 12.0
		cam.look_at_from_position(Vector3(0.18, 0.70, 0.75), Vector3(0, 0.69, 0))
		await _shot("face_close_m")
		_lineup([looks[1]], "idle", 0.5)
		await _shot("face_close_f")
	quit()
