extends SceneTree
## Close-up sheets of the built fish models (tools/blender/build_fish.py): each one
## side-on and turned toward the camera.
##   godot -s tests/fish_shots.gd      (saves tests/screenshots/fish_sheet.png, fish_sheet_turned.png and fish_cards.png)
## FISH_ONLY=black_crappie shows one fish large.

const FISH := ["species/largemouth_bass", "species/bampy", "species/black_crappie", "species/chain_pickerel",
	"species/yellow_perch", "species/brown_bullhead", "species/banded_sunfish", "species/smallmouth_bass",
	"lures/shiners", "lures/mumpers", "prey/crayfish"]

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
	var list: Array = FISH
	var only := OS.get_environment("FISH_ONLY")
	if only != "":
		list = list.filter(func(p): return String(p).ends_with("/" + only))
	# one sheet side-on, one turned toward the camera
	for turn in ([0] if only != "" else [0, 1]):
		var holder := Node3D.new()
		world.add_child(holder)
		var cols := 1 if only != "" else 3
		var rows := int(ceil(list.size() / float(cols)))
		for i in list.size():
			var scn := load("res://assets/models/items/%s.glb" % list[i]) as PackedScene
			if scn == null:
				push_error("missing model " + String(list[i]))
				quit(1)
				return
			var m := scn.instantiate() as Node3D
			m.rotation_degrees = Vector3(0, 180 - 38 * turn, 0)   # nose to the left, as fish are usually drawn
			m.position = Vector3((i % cols) * 1.18, -(i / cols) * 0.52, 0)
			holder.add_child(m)
		cam.size = maxf(rows * 0.52 + 0.04, (cols * 1.18 + 0.04) * 9.0 / 16.0)
		var mid := Vector3((cols - 1) * 0.59, -(rows - 1) * 0.26, 0)
		cam.look_at_from_position(mid + Vector3(0, 0, 10), mid)
		for k in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		var name := "fish_%s" % only if only != "" else ("fish_sheet" if turn == 0 else "fish_sheet_turned")
		root.get_texture().get_image().save_png("%s/%s.png" % [shots_dir, name])
		holder.free()
	if only == "":
		await _cards(world)
	quit()


## The pictures the catch card and the journal show (ItemView), on paper.
func _cards(world: Node3D) -> void:
	world.free()
	var bg := ColorRect.new()
	bg.color = Color(0.93, 0.89, 0.78)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var cell := Vector2(root.get_visible_rect().size.x / 3.0, root.get_visible_rect().size.y / 3.0)
	var item_view = load("res://scripts/ui/item_view.gd")   # by path: autoloads are not up when this script compiles
	var ids := ["largemouth_bass", "black_crappie", "chain_pickerel", "yellow_perch", "brown_bullhead", "banded_sunfish", "largemouth_bass", "smallmouth_bass"]
	for i in ids.size():
		var sp: Resource = load("res://data/species/%s.tres" % ids[i]) as Resource
		var v: Control = item_view.make(sp, cell - Vector2(8, 8), "bampy" if i == 6 else "")
		v.position = Vector2((i % 3) * cell.x + 4, (i / 3) * cell.y + 4)
		bg.add_child(v)
	for k in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/fish_cards.png" % shots_dir)
