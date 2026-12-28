extends SceneTree
## Close pictures of Turner Pond's intersections and roadside props, and a list of
## anything on any lake's "# spot" lines that stands in a road.
##   godot -s tests/road_shots.gd -- <name prefix> [map id]      (saves to tests/screenshots/)

const PLACES := {"shop": Vector2(75.5, 147.5), "notice0": Vector2(79.45, 149.7), "notice1": Vector2(91.05, 160.75),
	"cross_se": Vector2(115.7, 183.0), "cross_s": Vector2(133.0, 206.5), "cross_sw": Vector2(77.0, 214.0),
	"cross_w": Vector2(51.4, 117.1), "dam_sign": Vector2(34.8, 221.6)}
const IN_WATER := ["culvert_jam", "mats", "riffle"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pre: String = args[0] if args.size() > 0 else "roads"
	root.get_node("GameState").new_game()
	if args.size() > 1:   # another lake: its first intersections
		root.get_node("GameState").map_id = StringName(args[1])
	var clock = root.get_node("WorldClock")
	clock.set_weather(&"sunny")
	clock.minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.5).timeout
	if main.help.visible:
		main.help.close()
	clock.paused = true
	var map = main.overworld.map
	for sp in map.spots:
		if String(sp.kind) in IN_WATER:
			continue
		if map.path_at(sp.pos) == LakeMap.ON_ROAD:
			print("IN ROAD: ", sp.kind, " ", sp.pos)
	main.iso.zoom = 7.0
	var places := PLACES.duplicate()
	if args.size() > 1:
		places = {}
		main.iso._find_joins()
		for j in main.iso._joins.slice(0, 8):
			places[str(places.size())] = j[0]
	else:
		places["dam_sign"] = Vector2(36.35, 224.0)
	for k in places:
		main.iso.cam_override = Vector3(places[k].x, main.iso.ground_h(places[k].x, places[k].y), places[k].y)
		main.overworld.player.position = (places[k] + Vector2(2.5, 1.0)) * 16.0
		await create_timer(0.4).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/%s_%s.png" % [pre, k]))
	quit(0)
