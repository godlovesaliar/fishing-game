extends SceneTree
## Screenshots of the 'Gwam (Agawam Mill Pond) map.  GWAM_SPOTS="name:x,y:zoom:hour[:yaw]" overrides (tiles).
##   godot -s tests/gwam_shots.gd   (saves to tests/screenshots/gwam_<name>.png)

var shots_dir := "res://tests/screenshots"
const DEFAULT := "ramp:27,222:14:10.5;bridge:46,184:14:10.5;channel:100,85:26:10.5;whitlocks:142,103:14:10.5;spectacle:140,140:26:10.5;northarm:74,30:18:10.5;overview:120,120:60:10.5"


func _initialize() -> void:
	Engine.max_fps = 60
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var clock = root.get_node("WorldClock")
	if OS.get_environment("POND_SEASON") != "":
		clock.season = int(OS.get_environment("POND_SEASON"))
		clock.season_override = clock.season   # (main.gd keeps the season to the calendar otherwise)
	var gs = root.get_node_or_null("GameState")
	if gs and "show_title" in gs:
		gs.show_title = false
	gs.map_id = &"agawam_mill_pond"
	if gs.has_method("enter_free_fish"):
		gs.enter_free_fish()   # (no story props: they belong to Turner Pond)
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	clock.set_weather(&"sunny")
	await _frames(5)
	main.help.close()
	clock.paused = true
	main.set_look(1)
	var ow = main.overworld
	var iso = main.iso if "iso" in main else null
	var spots := OS.get_environment("GWAM_SPOTS")
	if spots == "":
		spots = DEFAULT
	for s in spots.split(";", false):
		var f := s.split(":")
		var xy := f[1].split(",")
		clock.minutes = float(f[3]) * 60.0 if f.size() > 3 else 630.0
		ow.player.position = Vector2(float(xy[0]) + 0.5, float(xy[1]) + 0.5) * 16.0
		if iso:
			iso.zoom = float(f[2])
			if f.size() > 4:
				iso.yaw = float(f[4])
		await _frames(40)
		if f.size() > 5:   # "...:cast=tx,ty": cast from the spot and shoot the fishing view
			var txy := f[5].trim_prefix("cast=").split(",")
			var to := Vector2(float(txy[0]) + 0.5, float(txy[1]) + 0.5) * 16.0
			main._on_cast_landed(ow.player.position, to, false)
			await _frames(80)
			var nj := 0
			for smp in main.underwater.samples:
				if String(smp.cover) == "jeep":
					nj += 1
			print("jeep samples on the line: ", nj, " of ", main.underwater.samples.size())
			await _shot("gwam_" + f[0])
			main.underwater._end({"result": "cancel"})
			await _frames(5)
			continue
		await _shot("gwam_" + f[0])
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))
