extends SceneTree
## Screenshots of the canoe with the angler paddling: through one stroke on each side,
## the change of sides, resting, and casting and fishing from the seat.
##   godot -s tests/canoe_shots.gd      (saves to tests/screenshots/canoe_*.png)

var shots_dir := "res://tests/screenshots"
var cam: Camera3D
var boat
var paddle
var angler
var canoe: Node3D
var held := true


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
	var lake := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	lake.mesh = pm
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.25, 0.30, 0.26, 0.8)
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lake.material_override = lm
	world.add_child(lake)
	# (classes that use autoloads are loaded here, not named: a -s script compiles before autoloads exist)
	var Paddle = load("res://scripts/iso/canoe_paddle.gd")
	var s: float = 0.78 / 1.8      # IsoWorld.BOAT_SCALE
	canoe = (load("res://assets/models/boat/canoe.glb") as PackedScene).instantiate() as Node3D
	canoe.scale = Vector3.ONE * s
	canoe.position.y = 0.02
	world.add_child(canoe)
	paddle = Paddle.new()
	canoe.add_child(paddle)
	boat = load("res://scripts/overworld/boat.gd").new()
	boat.setup(&"canoe")
	angler = load("res://scripts/iso/angler.gd").new()
	world.add_child(angler)
	angler.position = canoe.position + Paddle.SEAT * s
	angler.rotation.y = PI / 2.0      # Mixamo rigs face +Z; the bow is +X
	angler.seated = true
	angler.pose.paddle = paddle
	angler.pose.paddle_target = 1.0
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF
	cam.fov = 40.0
	world.add_child(cam)
	for i in 3:
		await process_frame
	angler.play("paddle", 0.0)
	# resting, paddle across the gunwales
	await _frames(40, 0.0, 0.0)
	await _shot("rest", Vector3(1.2, 1.1, 1.4))
	# paddle ahead: three strokes to starboard, the change, then port
	var names := ["catch", "pull", "exit", "swing"]
	for side in ["stbd", "port"]:
		for i in 4:
			var want := [0.04, 0.27, 0.52, 0.8][i] as float
			await _until(func(): return boat.switching <= 0.0 and absf(boat.stroke - want) < 0.03)
			await _shot("%s_%d_%s" % [side, i, names[i]], Vector3(1.2, 1.1, 1.4))
			if i == 1:
				await _shot("%s_front" % side, Vector3(1.6, 0.5, 0.0))
				await _shot("%s_back" % side, Vector3(-1.5, 0.9, 0.25))
		if side == "stbd":
			await _until(func(): return boat.switching > 0.0 and boat.switching < 0.55)
			await _shot("switch", Vector3(1.2, 1.1, 1.4))
			await _shot("switch_front", Vector3(1.6, 0.5, 0.0))
	# as the game shows it, from far off
	await _until(func(): return boat.switching <= 0.0 and absf(boat.stroke - 0.27) < 0.03)
	await _shot("far", Vector3(3.2, 2.7, 3.2))
	# fishing from the seat: paddle on the floor, the cast wound up, then the rod held out
	held = false
	angler.pose.paddle_target = 0.0
	angler.aim()
	await _frames(110, 0.0, 0.0)
	await _shot("cast_top", Vector3(1.2, 1.1, 1.4))
	angler.pose.sit_twist = -1.2
	await _frames(40, 0.0, 0.0)
	await _shot("cast_side", Vector3(1.2, 1.1, 1.4))
	angler.pose.sit_twist = 0.0
	angler.release()
	await _frames(150, 0.0, 0.0)
	angler.set_fishing(true)
	await _frames(60, 0.0, 0.0)
	await _shot("fishing", Vector3(1.2, 1.1, 1.4))
	await _shot("fishing_side", Vector3(-0.2, 0.5, 2.0))
	await _shot("fishing_front", Vector3(1.6, 0.5, 0.0))
	quit()


func _frames(n: int, throttle: float, turn: float) -> void:
	for i in n:
		boat._paddle(1.0 / 60.0, throttle, turn)
		paddle.tick(1.0 / 60.0, boat, held)
		await process_frame


func _until(cond: Callable) -> void:
	for i in 600:
		await _frames(1, 1.0, 0.0)
		if cond.call():
			return
	print("  (never reached a pose)")


func _shot(name: String, from: Vector3) -> void:
	cam.look_at_from_position(from * 0.75 + Vector3(-0.45, 0, 0), Vector3(-0.45, 0.22, 0))
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/canoe_%s.png" % [shots_dir, name])
