class_name IsoSlice
extends Node3D
## The side-on fishing view drawn as a cross-section of the 3D lake.
##
## UnderwaterView still runs the 2D game (x along the cast, y down into the
## water) and samples the lakebed from the map along the cast line. This node
## builds that same bed profile in 3D, with the same low-poly weeds, rocks,
## logs, dock, boat and angler as the isometric overworld, and mirrors the
## lure, bobber and fish into it as 3D models. It shares the overworld's sun,
## sky, fog and painterly filter, so the two views read as one world.
## One underwater-view pixel = S units; the slice sits far from the lake so
## the isometric camera never sees it.

const S := 0.02
const HOME := Vector3(-600.0, 0.0, -600.0)
const Z_BACK := -1.8        # back wall of the water column
const Z_FRONT := 0.7        # the cut face, toward the camera
const PITCH := deg_to_rad(6.0)
const INTRO_TIME := 0.32
const STEP := 4.0           # px between bed profile samples
## The angler and boat next to the fish. The fish, bobber and worm are drawn bigger than
## life so they read, so the angler is too (Booker 2026-12-19: 1.1 looked tiny beside
## them): about 1.8 m x 1.6 = 60 px tall, which still fits above the water line (SURF_Y).
const WADE_MIN_PX := 6.0       # the least water drawn round the legs when wading, in this view
const PEOPLE_SCALE := 1.6

const ICE_TOP := 0.07        # the ice's top over the waterline
const ICE_CUT := -0.12       # z of the hole's back edge: the ice in front of it is cut away at the hole
const ICE_HOLE := 8.0        # px from the hole's middle to its side

const SliceBank := preload("res://scripts/iso/slice_bank.gd")   # everything above the water
const SliceDeep := preload("res://scripts/iso/slice_deep.gd")   # the detailed water and bottom (a test spot for now)
const SideTackle := preload("res://scripts/iso/side_tackle.gd")
const FISH_SHADER := preload("res://assets/shaders/fish.gdshader")
## Only for ItemView's stand-in when a species has no built model.
const FISH_COLORS := {
	"largemouth": [Color(0.36, 0.43, 0.25), Color(0.80, 0.80, 0.66), Color(0.17, 0.2, 0.13)],
	"smallmouth": [Color(0.50, 0.42, 0.26), Color(0.78, 0.72, 0.58), Color(0.27, 0.21, 0.13)],
	"black_crappie": [Color(0.42, 0.47, 0.2), Color(0.82, 0.84, 0.56), Color(0.06, 0.07, 0.05)],
	"chain_pickerel": [Color(0.37, 0.45, 0.25), Color(0.8, 0.78, 0.6), Color(0.15, 0.2, 0.1)],
	"yellow_perch": [Color(0.66, 0.6, 0.27), Color(0.88, 0.85, 0.66), Color(0.2, 0.22, 0.1)],
	"brown_bullhead": [Color(0.33, 0.26, 0.18), Color(0.66, 0.6, 0.48), Color(0.17, 0.13, 0.1)],
	"banded_sunfish": [Color(0.4, 0.39, 0.27), Color(0.68, 0.65, 0.5), Color(0.1, 0.11, 0.08)],
	"white_perch": [Color(0.55, 0.58, 0.55), Color(0.88, 0.89, 0.86), Color(0.3, 0.34, 0.31)],
	"bluegill": [Color(0.3, 0.4, 0.32), Color(0.85, 0.66, 0.36), Color(0.1, 0.14, 0.12)],
	"pumpkinseed": [Color(0.46, 0.52, 0.28), Color(0.9, 0.58, 0.25), Color(0.1, 0.12, 0.08)],
	"common_carp": [Color(0.52, 0.44, 0.24), Color(0.84, 0.76, 0.52), Color(0.28, 0.22, 0.1)],
	"bowfin": [Color(0.33, 0.4, 0.23), Color(0.78, 0.76, 0.6), Color(0.16, 0.22, 0.11)],
	"white_sucker": [Color(0.42, 0.38, 0.32), Color(0.86, 0.84, 0.77), Color(0.22, 0.2, 0.16)],
	"northern_pike": [Color(0.3, 0.38, 0.18), Color(0.88, 0.87, 0.68), Color(0.1, 0.15, 0.07)],
	"rainbow_trout": [Color(0.45, 0.53, 0.42), Color(0.93, 0.93, 0.91), Color(0.8, 0.35, 0.4)],
	"brown_trout": [Color(0.55, 0.42, 0.2), Color(0.92, 0.82, 0.52), Color(0.2, 0.14, 0.08)],
	"brook_trout": [Color(0.28, 0.34, 0.24), Color(0.94, 0.6, 0.34), Color(0.13, 0.17, 0.11)],
	"tiger_trout": [Color(0.45, 0.33, 0.16), Color(0.94, 0.74, 0.4), Color(0.86, 0.72, 0.38)],
	"rock_bass": [Color(0.48, 0.42, 0.22), Color(0.84, 0.77, 0.5), Color(0.14, 0.13, 0.07)],
	"redbreast": [Color(0.38, 0.44, 0.3), Color(0.95, 0.55, 0.22), Color(0.12, 0.14, 0.1)],
	"channel_catfish": [Color(0.42, 0.46, 0.47), Color(0.88, 0.88, 0.84), Color(0.2, 0.22, 0.24)],
	"american_eel": [Color(0.3, 0.29, 0.17), Color(0.78, 0.72, 0.46), Color(0.17, 0.16, 0.1)],
}

var iso: IsoWorld
var uw: UnderwaterView
var camera: Camera3D
var active := false
var scene: Node3D            # rebuilt for every cast
var props: Node3D            # angler, boat, lure: kept between casts
var angler: Angler
var boat: Node3D
var lure_model: SideLure
var bobber_model: Node3D
var bait_model: Node3D       # what hangs under the bobber: a worm, a live baitfish, or a SideLure (bread, dough)
var fish_models := {}        # FishActor -> Node3D
var prey_models := {}        # PreyField item id -> Node3D
var _fish_scenes := {}       # model -> PackedScene
var junk_models := {}        # junk id -> Node3D (junk on the bottom you can snag and reel in)
var weeds: Array[Node3D] = []
var _worm: ShaderMaterial    # the worm on the hook, when that's the bait
var _worm_phase := 0.0
var _bait_swim: Array = []   # a live baitfish's materials (see _swimmer), its heading and tail beat
var _bait_yaw := 0.0
var _bait_beat := 0.0
var _bait_was := Vector2.ZERO
const BAITFISH_LEN := 0.2
var _glow_mats: Array[StandardMaterial3D] = []   # unshaded water layers, dimmed at night
var _intro := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _built_lure := ""
var bank: SliceBank
var deep: SliceDeep          # null where the water is still drawn the plain way


## The world's boat changed kind: the side view's copy follows.
func rebuild_boat() -> void:
	var vis := boat.visible
	boat.queue_free()
	boat = iso._make_boat()
	boat.scale = Vector3.ONE * PEOPLE_SCALE
	boat.visible = vis
	props.add_child(boat)


func build(world: IsoWorld) -> void:
	iso = world
	position = HOME
	visible = false
	camera = Camera3D.new()
	camera.cull_mask = 0xFFFFF & ~(Angler.LAYER | Angler.OCCLUDER)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.05
	camera.far = 40.0
	add_child(camera)
	props = Node3D.new()
	LookMask.tag(props)   # angler, boat, lure, bobber: crisp in the Hybrid look
	add_child(props)
	angler = Angler.new()
	angler.scale = Vector3.ONE * PEOPLE_SCALE
	props.add_child(angler)
	boat = iso._make_boat()
	boat.scale = Vector3.ONE * PEOPLE_SCALE
	props.add_child(boat)
	bobber_model = SideTackle.bobber()
	props.add_child(bobber_model)
	SliceBank.read_map(iso.map)
	SliceDeep.warm()
	# the fish load in the background, so the first cast doesn't stall on them
	for f in ResourceLoader.list_directory(ItemView.MODEL_DIR + "species"):
		if f.ends_with(".glb"):
			ResourceLoader.load_threaded_request(ItemView.MODEL_DIR + "species/" + f)


## Draws a scrap of everything the fishing view is made of, one a frame, into a tiny picture
## nobody sees. The graphics driver has to compile each shader the first time it is drawn
## (once per version of the game, up to a second each), and without this it did them all
## on the first cast. Under the load screen.
static var _compiled := false

func precompile() -> void:
	if _compiled:
		return
	_compiled = true
	var at := HOME + Vector3(0, -300, 0)
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 36)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_parent().add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	vp.add_child(cam)
	cam.position = at + Vector3(0, 0, 3)
	cam.current = true
	var quad := QuadMesh.new()
	# [shader or material, drawn in batches]
	for s in [["slice_sky", false], ["slice_water", false], ["slice_cut", false], ["ground", false], ["slice_plants", true], ["tree", true],
			["slice_column", false], ["slice_front", false], ["slice_bed", false], ["slice_weed", true], ["slice_cover", false],
			["slice_bubbles", true], ["slice_school", true], ["fish", false], ["worm", false], ["soft_bait", false],
			[SliceDeep.silt_mat(), true], [_water_mat(0.5, true), false], [_water_mat(0.5), false]]:
		var mat: Material = s[0] if s[0] is Material else null
		if mat == null:
			mat = ShaderMaterial.new()
			(mat as ShaderMaterial).shader = load("res://assets/shaders/%s.gdshader" % s[0])
		var gi: GeometryInstance3D
		if s[1]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = quad
			mm.instance_count = 1
			mm.set_instance_transform(0, Transform3D.IDENTITY)
			mm.set_instance_color(0, Color.WHITE)
			mm.set_instance_custom_data(0, Color(0.5, 1, 1, 0))
			gi = MultiMeshInstance3D.new()
			(gi as MultiMeshInstance3D).multimesh = mm
		else:
			gi = MeshInstance3D.new()
			(gi as MeshInstance3D).mesh = quad
		gi.material_override = mat
		gi.extra_cull_margin = 5.0
		get_parent().add_child(gi)
		gi.position = at
		await get_tree().process_frame
		await get_tree().process_frame
		gi.queue_free()
	vp.queue_free()


## Px in the underwater view -> local 3D point (surface at y = 0).
static func px(p: Vector2, z: float = 0.0) -> Vector3:
	return Vector3(p.x * S, -(p.y - UnderwaterView.SURF_Y) * S, z)


func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	visible = on
	camera.current = on


func begin(view: UnderwaterView) -> void:
	uw = view
	# same cast line, same slice: seed from where the angler stands and the cast direction
	_rng.seed = hash([Vector2i(uw._origin.round()), int(round(uw._line_dir.angle() * 20.0))])
	if scene:
		scene.queue_free()
	for f in fish_models:
		fish_models[f].queue_free()
	fish_models.clear()
	prey_models.clear()   # freed with the old scene
	weeds.clear()
	_glow_mats.clear()
	scene = Node3D.new()
	add_child(scene)
	bank = SliceBank.new()
	scene.add_child(bank)
	bank.build(self)
	deep = null
	if SliceDeep.here(uw):
		deep = SliceDeep.new()
		scene.add_child(deep)
		deep.build(self)
	else:
		_build_bed()
		_build_water()
	_build_cover()
	if uw.ice:
		_build_ice()
		if uw.in_shack:
			_build_shack()
	_place_angler()
	if uw.phase == UnderwaterView.Phase.CAST:
		angler.cast_through()
	_angler_phase = uw.phase
	_kick = Vector2.ZERO
	_kick_v = Vector2.ZERO
	_build_lure()
	_intro = INTRO_TIME
	_t = 0.0
	_update(0.0)


# ------------------------------------------------------------ building

func _bed_top(x: float) -> float:
	if uw.depth_at_x(x) <= 0.05:
		return UnderwaterView.SURF_Y - 8.0   # land above the waterline, as in the 2D view
	var y := uw.bottom_y(x)
	if not uw.in_boat and iso.ow.player.wading():
		# Shallow water is drawn taller than life in this view (uw.vppm) and the angler
		# isn't, so the bottom rises to a shoal under their feet, as far up them as on the map.
		var wade := maxf(WADE_MIN_PX, iso.ow.player.wade_depth() * PEOPLE_SCALE / S)
		var k := 1.0 - smoothstep(16.0, 70.0, absf(x - uw.angler_x))
		y = lerpf(y, minf(y, UnderwaterView.SURF_Y + wade), k)
	return y


func _build_bed() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := -STEP * 6.0
	var bottom := px(Vector2(0, uw.world_h + 40.0)).y
	while x < uw.world_w + STEP * 6.0:
		var x2 := x + STEP
		var y1 := _bed_top(x)
		var y2 := _bed_top(x2)
		var land := uw.depth_at_x(x) <= 0.05
		var d := uw.depth_at_x(x) / 7.5
		var top_col: Color = iso.pal["grass"] if land else Color(0.38, 0.35, 0.26).lerp(Color(0.16, 0.19, 0.17), clampf(d, 0.0, 1.0))
		var face_col: Color = Color(0.36, 0.28, 0.2) if land else top_col.darkened(0.25)
		var n := _rng.randf_range(-0.015, 0.015)
		top_col = Color(top_col.r + n, top_col.g + n, top_col.b + n)
		var a := px(Vector2(x, y1), Z_FRONT)
		var b := px(Vector2(x2, y2), Z_FRONT)
		var a2 := px(Vector2(x, y1), Z_BACK - 3.0)
		var b2 := px(Vector2(x2, y2), Z_BACK - 3.0)
		if land:
			x = x2
			continue   # dry ground is SliceBank's
		_quad(st, a2, b2, b, a, top_col)   # top surface, receding from the cut
		var a3 := Vector3(a.x, bottom, Z_FRONT)
		var b3 := Vector3(b.x, bottom, Z_FRONT)
		_quad(st, a, b, b3, a3, face_col)  # the cut face
		x = x2
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = iso._vc_material()
	scene.add_child(mi)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


func _water_mat(alpha: float, unshaded := false) -> StandardMaterial3D:
	var m := iso._vc_material(unshaded)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _build_water() -> void:
	# back wall and front tint follow the water column (the surface is SliceBank's)
	var back := SurfaceTool.new()
	back.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front := SurfaceTool.new()
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shallow: Color = uw.map_data.water_shallow.darkened(0.1)
	var deep: Color = uw.map_data.water_deep.darkened(0.3)
	var x := -STEP * 6.0
	while x < uw.world_w + STEP * 6.0:
		var x2 := x + STEP
		if uw.depth_at_x(x) > 0.05 or uw.depth_at_x(x2) > 0.05:
			var y1 := maxf(_bed_top(x), UnderwaterView.SURF_Y)
			var y2 := maxf(_bed_top(x2), UnderwaterView.SURF_Y)
			var k1 := clampf(uw.depth_at_x(x) / 7.5, 0.0, 1.0)
			var k2 := clampf(uw.depth_at_x(x2) / 7.5, 0.0, 1.0)
			var s1 := px(Vector2(x, UnderwaterView.SURF_Y))
			var s2 := px(Vector2(x2, UnderwaterView.SURF_Y))
			var bdeep := px(Vector2(0, uw.world_h + 40.0)).y
			for st_z in [[back, Z_BACK, 1.0], [front, Z_FRONT - 0.02, 0.0]]:
				var st: SurfaceTool = st_z[0]
				var z: float = st_z[1]
				var top_c := shallow
				# (past 25 ft the light keeps going)
				var bot1 := shallow.lerp(deep.darkened(clampf((uw.depth_at_x(x) - 7.5) / 25.0, 0.0, 0.5)), k1)
				var bot2 := shallow.lerp(deep.darkened(clampf((uw.depth_at_x(x2) - 7.5) / 25.0, 0.0, 0.5)), k2)
				if st_z[2] == 0.0:   # front tint: clear near the top, murkier down deep
					top_c = Color(shallow, 0.12)
					bot1 = Color(deep, lerpf(0.15, 0.5, k1))
					bot2 = Color(deep, lerpf(0.15, 0.5, k2))
				var bb1 := y1 if st_z[2] == 0.0 else uw.world_h + 40.0
				var bb2 := y2 if st_z[2] == 0.0 else uw.world_h + 40.0
				var p1 := Vector3(s1.x, s1.y, z)
				var p2 := Vector3(s2.x, s2.y, z)
				var q1 := px(Vector2(x, bb1), z)
				var q2 := px(Vector2(x2, bb2), z)
				if st_z[2] != 0.0:
					q1.y = bdeep
					q2.y = bdeep
				for pair in [[p1, top_c], [p2, top_c], [q2, bot2], [p1, top_c], [q2, bot2], [q1, bot1]]:
					st.set_color(pair[1])
					st.add_vertex(pair[0])
		x = x2
	var mb := MeshInstance3D.new()
	mb.mesh = back.commit()
	mb.material_override = iso._vc_material(true)
	_glow_mats.append(mb.material_override)
	mb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(mb)
	var mf := MeshInstance3D.new()
	mf.mesh = front.commit()
	mf.material_override = _water_mat(1.0, true)
	_glow_mats.append(mf.material_override)
	mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(mf)
	# the waterline along the cut, a soft bright edge
	var line := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3((uw.world_w + STEP * 12.0) * S, 0.012, 0.01)
	line.mesh = lm
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.albedo_color = Color(0.85, 0.92, 0.9, 0.55)
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line.material_override = lmat
	line.position = Vector3(uw.world_w * 0.5 * S, 0.0, Z_FRONT)
	scene.add_child(line)


## The ice, cut through at the hole: clear grey-blue with snow on top, and slush round the lip.
func _build_ice() -> void:
	var under := UnderwaterView.ICE_UNDER * S
	var clear := Color(0.66, 0.78, 0.85)
	var snow := Color(0.76, 0.82, 0.9)
	var x0 := uw.hole_x
	var x1 := uw.hole_x
	while x0 > -STEP * 20.0 and uw.depth_at_x(x0 - STEP) > 0.05:
		x0 -= STEP
	while x1 < uw.world_w + STEP * 20.0 and uw.depth_at_x(x1 + STEP) > 0.05:
		x1 += STEP
	var z := (Z_FRONT + ICE_CUT) * 0.5
	var deep := Z_FRONT - ICE_CUT
	for run: Vector2 in [Vector2(x0, uw.hole_x - ICE_HOLE), Vector2(uw.hole_x + ICE_HOLE, x1)]:
		var wide := (run.y - run.x) * S
		if wide <= 0.0:
			continue
		var mid := (run.x + run.y) * 0.5 * S
		_box(scene, Vector3(wide, under + ICE_TOP - 0.03, deep), Vector3(mid, (ICE_TOP - 0.03 - under) * 0.5, z), clear)
		_box(scene, Vector3(wide, 0.03, deep), Vector3(mid, ICE_TOP - 0.015, z), snow)
	# the far side of the hole, and the ice running on behind it
	_box(scene, Vector3((x1 - x0) * S, under + ICE_TOP - 0.01, 0.04), Vector3((x0 + x1) * 0.5 * S, (ICE_TOP - 0.01 - under) * 0.5, ICE_CUT - 0.02), clear.darkened(0.3))
	for k in 12:
		var side := -1.0 if k % 2 == 0 else 1.0
		var r := _rng.randf_range(0.02, 0.045)
		_sphere(scene, r, Vector3((uw.hole_x + side * (ICE_HOLE + _rng.randf_range(0.0, 7.0))) * S, ICE_TOP + r * 0.3, _rng.randf_range(ICE_CUT, Z_FRONT - 0.1)), snow.darkened(_rng.randf() * 0.1), Vector3(1.2, 0.7, 1.0))


## Inside Wayne's shack, its near wall cut away: boards, a window, a bench and the stove.
func _build_shack() -> void:
	var mid := (uw.hole_x + uw.angler_x) * 0.5 * S
	var wood := Color(0.55, 0.4, 0.26)
	var wide := 2.7
	var tall := 1.62
	var back := -0.75
	for k in 9:
		_box(scene, Vector3(wide / 9.0 - 0.008, tall, 0.04), Vector3(mid - wide * 0.5 + (k + 0.5) * wide / 9.0, ICE_TOP + tall * 0.5, back), wood.darkened(_rng.randf() * 0.14))
	_box(scene, Vector3(wide, tall, 0.02), Vector3(mid, ICE_TOP + tall * 0.5, back - 0.03), wood.darkened(0.6))
	for side in [-1.0, 1.0]:
		_box(scene, Vector3(0.05, tall, Z_FRONT - back - 0.1), Vector3(mid + side * wide * 0.5, ICE_TOP + tall * 0.5, (Z_FRONT + back) * 0.5 - 0.05), wood.darkened(0.3))
	_box(scene, Vector3(wide + 0.24, 0.05, Z_FRONT - back), Vector3(mid, ICE_TOP + tall + 0.02, (Z_FRONT + back) * 0.5), Color(0.3, 0.24, 0.18))
	_box(scene, Vector3(wide + 0.26, 0.07, Z_FRONT - back), Vector3(mid, ICE_TOP + tall + 0.08, (Z_FRONT + back) * 0.5), Color(0.93, 0.95, 0.98))
	var d := signf(uw.dir)
	# a window on the ice, with the light coming in
	var win := Vector3(mid + d * 0.35, ICE_TOP + 1.02, back + 0.03)
	_box(scene, Vector3(0.52, 0.4, 0.02), win, Color(0.8, 0.76, 0.68))
	var lum := StandardMaterial3D.new()
	lum.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lum.albedo_color = Color(0.72, 0.82, 0.9)
	_glow_mats.append(lum)
	_box(scene, Vector3(0.44, 0.32, 0.03), win, Color.WHITE).material_override = lum
	_box(scene, Vector3(0.02, 0.32, 0.04), win, Color(0.8, 0.76, 0.68))
	# the stove in the far corner, and its pipe up through the roof
	var stove := Vector3(mid + d * 1.02, ICE_TOP + 0.24, back + 0.3)
	_box(scene, Vector3(0.36, 0.3, 0.3), stove, Color(0.13, 0.13, 0.14))
	for lx in [-0.14, 0.14]:
		_box(scene, Vector3(0.03, 0.12, 0.03), stove + Vector3(lx, -0.2, 0.1), Color(0.13, 0.13, 0.14))
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = Color(1.0, 0.5, 0.14)
	_box(scene, Vector3(0.18, 0.08, 0.02), stove + Vector3(0, 0, 0.15), Color.WHITE).material_override = fire
	_cyl(scene, 0.045, tall - 0.3, stove + Vector3(0, 0.15 + (tall - 0.3) * 0.5, -0.05), Color(0.16, 0.16, 0.17))
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.62, 0.3)
	glow.light_energy = 0.7
	glow.omni_range = 2.2
	glow.position = stove + Vector3(-d * 0.2, 0.25, 0.4)
	scene.add_child(glow)
	# the bench behind you, a bucket under it
	var bench := Vector3(mid - d * 0.95, ICE_TOP + 0.36, back + 0.28)
	_box(scene, Vector3(0.62, 0.04, 0.3), bench, wood.lightened(0.12))
	for lx in [-0.26, 0.26]:
		_box(scene, Vector3(0.04, 0.34, 0.26), bench + Vector3(lx, -0.18, 0), wood.darkened(0.2))
	_cyl(scene, 0.09, 0.2, bench + Vector3(0.04, -0.25, 0.02), Color(0.85, 0.84, 0.8))


func _build_cover() -> void:
	var blade := BoxMesh.new()
	blade.size = Vector3(0.018, 1.0, 0.018)
	var x := 0.0
	var i := 0
	var jeep_done := false
	junk_models.clear()
	for j in uw.junk:
		var jm := PondContent.junk_model(String(j.kind))
		var mj := 2.3   # meters per map unit for these small models
		jm.scale = Vector3(mj * uw.hppm * S, mj * uw.vppm * S, mj * uw.hppm * S)
		if deep:
			jm.scale = Vector3.ONE * mj * uw.hppm * S * 1.3   # (not stretched tall with the water)
		jm.position = px(Vector2(float(j.x), uw.bottom_y(float(j.x))), -0.2)
		jm.rotation.y = float(hash(String(j.id)) % 628) / 100.0
		if deep and String(j.kind) == "bucket":   # (mouth toward us, sunk a little in the silt)
			jm.rotation.y = 2.45 if hash(String(j.id)) % 2 else 0.7
			jm.position.y -= 0.03
		scene.add_child(jm)
		junk_models[String(j.id)] = jm
	while x <= uw.world_w:
		var cv := uw.cover_at_x(x)
		var by := uw.bottom_y(x)
		if deep and cv in ["weeds", "lily", "rock", "wood"]:
			cv = ""   # (SliceDeep has put its own there)
		match cv:
			"jeep":   # Bampy's lair: the rusted jeep on the bottom, drawn once where the line first crosses it
				if not jeep_done:
					jeep_done = true
					var run := x
					while run + STEP <= uw.world_w and uw.cover_at_x(run + STEP) == "jeep":
						run += STEP
					var mid := (x + run) * 0.5
					var jeep := PondContent.jeep_model(true)
					if jeep:
						var m := 2.1   # meters per model unit (a CJ is about 3.4 m long)
						jeep.scale = Vector3(m * uw.hppm * S, m * uw.vppm * S, m * uw.hppm * S)
						jeep.position = px(Vector2(mid, uw.bottom_y(mid)), -0.5)
						jeep.rotation.y = 0.35
						scene.add_child(jeep)
			"weeds":
				for k in 2:
					var top := UnderwaterView.SURF_Y + 6.0 + _rng.randf() * 14.0
					var h := (by - top) * S
					if h <= 0.05:
						continue
					var w := Node3D.new()
					w.position = px(Vector2(x + _rng.randf_range(-2, 2), by), _rng.randf_range(-1.6, 0.4))
					var mi := MeshInstance3D.new()
					mi.mesh = blade
					mi.scale = Vector3(1, h, 1)
					mi.position.y = h * 0.5
					mi.material_override = iso._mat(Color(0.28, 0.43, 0.24).lightened(_rng.randf() * 0.15))
					w.add_child(mi)
					w.set_meta("phase", _rng.randf() * TAU)
					scene.add_child(w)
					weeds.append(w)
			"lily":
				if i % 3 == 0:
					var pad := _cyl(scene, 0.11, 0.008, px(Vector2(x, UnderwaterView.SURF_Y), _rng.randf_range(-1.8, 0.3)) + Vector3(0, 0.006, 0), Color(0.33, 0.5, 0.28))
					pad.scale = Vector3(1, 1, _rng.randf_range(0.8, 1.2))
					var stem_h := (by - UnderwaterView.SURF_Y) * S
					var stem := _box(scene, Vector3(0.008, stem_h, 0.008), pad.position - Vector3(0, stem_h * 0.5, 0), Color(0.3, 0.42, 0.24))
					stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"rock":
				if i % 2 == 0:
					var r := (4.0 + absf(sin(i * 3.1)) * 5.0) * S
					var rock := _sphere(scene, r, px(Vector2(x, by), _rng.randf_range(-1.5, 0.3)) + Vector3(0, r * 0.3, 0), Color(0.45, 0.45, 0.43).lightened(_rng.randf() * 0.15), Vector3(1.2, 0.8, 1.0))
					rock.rotation.y = _rng.randf() * TAU
			"wood":
				if i % 5 == 0:
					var top := maxf(UnderwaterView.SURF_Y + 4.0, by - 1.6 * uw.vppm)
					var a := px(Vector2(x - 10, by), _rng.randf_range(-1.2, 0.2))
					var b := px(Vector2(x + 14, top), a.z - 0.3)
					_stick(scene, a, b, 0.045, Color(0.36, 0.28, 0.2))
					var mid := a.lerp(b, 0.55)
					_stick(scene, mid, mid + Vector3(-0.18, 0.12, 0.1), 0.015, Color(0.33, 0.26, 0.19))
			"dock":
				if i % 2 == 0:
					_box(scene, Vector3(STEP * 2.0 * S, 0.05, 1.1), px(Vector2(x, UnderwaterView.SURF_Y - 4.0), -0.4), IsoWorld.C_PLANK)
				if i % 6 == 0:
					var ph := (by - UnderwaterView.SURF_Y + 6.0) * S
					for z in [-0.9, 0.1]:
						_cyl(scene, 0.03, ph, px(Vector2(x, UnderwaterView.SURF_Y - 6.0), z) - Vector3(0, ph * 0.5, 0), IsoWorld.C_POST)
		x += STEP
		i += 1


## The overworld's color for a map tile's ground.
func _ground_color(ch: String, pal: Dictionary) -> Color:
	match ch:
		"s", "K", "@":
			return pal["sand"]
		"m":
			return IsoWorld.C_MUD
		"p":
			return pal["path"]
		"=", "U", "Z", "R":
			return IsoWorld.C_RAMP
		"M":
			return pal["fen"]
		"C":
			return pal["moss"]
		"T":
			return (pal["grass"] as Color).darkened(0.12)
	return pal["grass"]


func _place_angler() -> void:
	var base := Vector2(uw.angler_x, UnderwaterView.SURF_Y)
	boat.visible = uw.in_boat
	angler.seated = uw.in_boat and iso.is_canoe()
	if uw.in_boat:
		# aboard at the same spot as in the world: the canoe's stern seat, the jon boat's
		# floor between the benches, the bass boat's casting deck
		var spot := iso.boat_stand() * IsoWorld.BOAT_SCALE * PEOPLE_SCALE
		boat.position = px(base) + Vector3(-signf(uw.dir) * spot.x, -0.07, 0)
		boat.rotation.y = 0.0 if uw.dir > 0.0 else PI
	elif uw.on_dock:
		_box(scene, Vector3(60.0 * S, 0.06, 1.0), px(Vector2(base.x, UnderwaterView.SURF_Y - 4.0), -0.25), IsoWorld.C_PLANK)
		for dx in [-24.0, 20.0]:
			_cyl(scene, 0.03, 40.0 * S, px(Vector2(base.x + dx, UnderwaterView.SURF_Y + 14.0), 0.15), IsoWorld.C_POST)
		base.y -= 6.0
	elif uw.ice:
		base.y -= ICE_TOP / S
	elif iso.ow.player.wading():
		base.y = _bed_top(uw.angler_x)   # wading: feet on the bottom (see _bed_top)
	else:
		base.y = UnderwaterView.SURF_Y - bank.near_y(uw.angler_x, 0.15) / S
	angler.position = px(base, 0.15)
	if uw.in_boat:
		angler.position = boat.transform * (iso.boat_stand() * IsoWorld.BOAT_SCALE)
	angler.rotation.y = PI / 2.0 if uw.dir > 0.0 else -PI / 2.0   # Mixamo rig faces +Z
	angler.set_fishing(true)   # rod aimed, hands on grip and reel (angler.gd, angler_pose.gd)


func _build_lure() -> void:
	var l := uw.lure
	if lure_model:
		lure_model.queue_free()
		lure_model = null
	if bait_model:
		bait_model.queue_free()
		bait_model = null
	_worm = null
	_bait_swim.clear()
	uw.lure_tie = Vector2.INF
	if not l.uses_bobber:
		lure_model = SideLure.make(l)
		props.add_child(lure_model)
		return
	if SideLure.has(l):   # a pinch of bread or dough, moulded round its hook
		bait_model = SideLure.make(l)
	else:
		bait_model = Node3D.new()
		if l.swims:
			_bait_swim = _swimmer(bait_model, "lures/" + String(l.id), BAITFISH_LEN)
		else:
			_worm = _add_worm(bait_model, SideTackle.worm(true, 0.3, 0.019, l.color_a, l.color_b, 0.0, 1.0))
	props.add_child(bait_model)


func _add_worm(parent: Node3D, worm: MeshInstance3D) -> ShaderMaterial:
	parent.add_child(worm)
	return worm.material_override


func _make_fish(f: FishActor) -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var tex := f.species.sprite
	var sc := f.sprite.scale.x
	var length := (tex.get_width() if tex else 30) * sc * S * 1.05
	# The map's legend has its own model, named after it (bampy.glb).
	var id := f.species.resource_path.get_file().get_basename()
	if f.has_meta("rec") and (f.get_meta("rec") as Dictionary).has("legend"):
		var legend := String(f.get_meta("rec").legend).to_lower()
		if ResourceLoader.exists(ItemView.MODEL_DIR + "species/" + legend + ".glb"):
			id = legend
	if f.species.model != "":   # a baitfish swims as its live-bait model (lures/shiners)
		root.set_meta("swim", _swimmer(body, f.species.model, 9.0 * S * f.length_in / 3.5))
	else:
		root.set_meta("swim", _swimmer(body, "species/" + id, length))
	root.set_meta("yaw", 0.0 if f.sprite.flip_h else PI)
	root.set_meta("pitch", 0.0)
	root.set_meta("roll", 0.0)
	root.set_meta("beat", randf() * TAU)
	root.set_meta("snake", f.species.snake)
	root.set_meta("last", f.position)
	root.set_meta("vel", Vector2.ZERO)
	root.set_meta("haze", -1.0)
	scene.add_child(root)
	return root


## Hangs a built fish model (tools/blender/build_fish.py; one unit long, nose at +X)
## under `parent`, `length` long, and returns its materials. The fish shader bends
## the body to swim it: set "bend" and "bend_tip" on these (see _beat).
func _swimmer(parent: Node3D, model: String, length: float) -> Array:
	var mats: Array = []
	if not _fish_scenes.has(model):   # (kept, or every cast would read the same fish off the disk again)
		var path: String = ItemView.MODEL_DIR + model + ".glb"
		var asked := ResourceLoader.load_threaded_get_status(path) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]
		_fish_scenes[model] = ResourceLoader.load_threaded_get(path) if asked else load(path)
	var scn := _fish_scenes[model] as PackedScene
	if scn == null:
		_sphere(parent, 0.5, Vector3.ZERO, Color(0.45, 0.48, 0.4), Vector3(length, length * 0.3, length * 0.16))
		return mats
	var inst := scn.instantiate() as Node3D
	inst.scale = Vector3.ONE * length
	parent.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for k in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(k) as BaseMaterial3D
			var mat := ShaderMaterial.new()
			mat.shader = FISH_SHADER
			if src:
				mat.set_shader_parameter("tex", src.albedo_texture)
				mat.set_shader_parameter("cut", 0.0 if src.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED else 1.0)
			mi.set_surface_override_material(k, mat)
			mats.append(mat)
	return mats


# ------------------------------------------------------------ per frame

func _process(dt: float) -> void:
	if active and uw and uw.visible:
		_update(dt)


func _update(dt: float) -> void:
	_t += dt
	_intro = maxf(0.0, _intro - minf(dt, 0.034))
	# camera: drops from a high look across the lake down to the waterline
	var k := 1.0 - _intro / INTRO_TIME
	k = 1.0 - pow(1.0 - k, 3.0)
	var pitch := lerpf(deg_to_rad(26.0), PITCH, k)
	_kick_v += (-_kick * 420.0 - _kick_v * 24.0) * minf(dt, 0.03)
	_kick += _kick_v * minf(dt, 0.03)
	uw.position = -Vector2(uw.cam_x, uw.cam_y).round() - _kick      # the line moves with the view,
	uw.overlay.position = Vector2(uw.cam_x, uw.cam_y).round() + _kick   # the gauges don't
	_mid_px = Vector2(uw.cam_x + UnderwaterView.W * 0.5, uw.cam_y + UnderwaterView.H * 0.5) + _kick
	var target := px(_mid_px)
	camera.size = UnderwaterView.H * S * cos(pitch) * lerpf(1.2, 1.0, k)
	var eye := target + Vector3(0, sin(pitch), cos(pitch)) * 7.0
	camera.look_at_from_position(global_position + eye, global_position + target, Vector3.UP)
	uw.modulate.a = clampf((k - 0.3) / 0.4, 0.0, 1.0)
	var lum := clampf(iso.env.ambient_light_color.get_luminance() * 1.6, 0.12, 1.0)
	bank.tick(camera.size)
	if deep:
		deep.tick(lum)
	for m in _glow_mats:
		m.albedo_color = Color(lum, lum, lum, m.albedo_color.a)
	# weeds sway
	for w in weeds:
		w.rotation.z = sin(_t * 1.5 + float(w.get_meta("phase"))) * 0.08
	# lure, bobber, bait
	var l := uw.lure
	bobber_model.visible = l.uses_bobber
	var fought: bool = uw.fight != null and uw.hooked != null
	if bait_model:
		bait_model.visible = not fought
		if bait_model is SideLure:
			(bait_model as SideLure).tick(dt, px(uw.bait_pos), -signf(uw.dir), _bed_line)
		else:
			bait_model.position = px(uw.bait_pos)
			if l.swims:
				_swim_bait(dt)
	else:
		lure_model.visible = not fought
		if GameInput.rod_pressed() and uw.twitched_recently():
			lure_model.twitch()
		lure_model.tick(dt, px(uw.lure_pos), -signf(uw.dir), _bed_line, uw.phase == UnderwaterView.Phase.CAST)
		var knot := lure_model.knot() / S
		uw.lure_tie = Vector2(knot.x, UnderwaterView.SURF_Y - knot.y) if lure_model.visible else Vector2.INF
		if not uw.snag_junk.is_empty() and junk_models.has(String(uw.snag_junk.id)):
			(junk_models[String(uw.snag_junk.id)] as Node3D).position = px(uw.lure_pos + Vector2(0, 4), 0.0)
	if _worm:
		var stir := 0.6 + (0.6 if uw.twitched_recently() else 0.0) + uw.lure_speed_norm() * 0.5
		_worm_phase += dt * (2.5 + 5.0 * stir)
		_worm.set_shader_parameter("phase", _worm_phase)
		_worm.set_shader_parameter("lively", stir)
	# the angler works the rod; the 2D line leaves from its tip
	_drive_angler(dt)
	if l.uses_bobber:   # after the rod, since with a fish on it rides the line
		bobber_model.position = px(uw.bobber_draw_pos(), 0.0)
		var axis := uw.bobber_axis()
		bobber_model.rotation.z = atan2(-axis.x, -axis.y)
	# fish
	var seen := {}
	for f in uw.fish:
		if not is_instance_valid(f):
			continue
		seen[f] = true
		var m: Node3D = fish_models.get(f)
		if m == null:
			m = _make_fish(f)
			LookMask.tag(m)
			fish_models[f] = m
		m.visible = f.visible
		if uw.fight and f == uw.hooked:
			_animate_hooked(f, m, dt)
		else:
			_animate_swim(f, m, dt)
	for f in fish_models.keys():
		if not seen.has(f):
			fish_models[f].queue_free()
			fish_models.erase(f)
	_update_prey()


## The bottom's height at an x, where the lure comes down.
func _bed_line(x: float) -> float:
	return px(Vector2(x, _bed_top(clampf(x / S, 0.0, uw.world_w)))).y


## The shiner or mumper under the bobber: it turns to where it's going, beats harder when
## something is after it, and once it's spent hangs belly up.
func _swim_bait(dt: float) -> void:
	var v := (uw.bait_pos - _bait_was) / maxf(dt, 0.001)
	_bait_was = uw.bait_pos
	if v.length() > 400.0:
		v = Vector2.ZERO
	if uw.bait_alive and absf(v.x) > 3.0:
		_bait_yaw = lerp_angle(_bait_yaw, 0.02 if v.x > 0.0 else PI - 0.02, clampf(dt * 7.0, 0.0, 1.0))
	var hard := clampf(v.length() / 60.0, 0.0, 1.0) if uw.bait_alive else 0.0
	_bait_beat += dt * TAU * lerpf(2.5, 11.0, hard)
	var amp := lerpf(0.2, 0.5, hard) if uw.bait_alive else 0.0
	for mat in _bait_swim:
		(mat as ShaderMaterial).set_shader_parameter("bend", sin(_bait_beat) * amp)
		(mat as ShaderMaterial).set_shader_parameter("bend_tip", sin(_bait_beat - 0.9) * amp)
	var nose := clampf(-v.y / 60.0, -0.45, 0.45) if uw.bait_alive else -0.15
	bait_model.basis = Basis(Vector3.UP, _bait_yaw) * Basis(Vector3.BACK, nose) * Basis(Vector3.RIGHT, 0.0 if uw.bait_alive else PI * 0.9)


## Baitfish, crayfish and bugs from the side view's PreyField.
func _update_prey() -> void:
	if uw.prey == null:
		return
	var seen := {}
	for it in uw.prey.items:
		var id: int = it.id
		seen[id] = true
		var m: Node3D = prey_models.get(id)
		if m == null:
			m = _make_prey("smelt" if it.get("smelt", false) else String(it.kind), it.get("herring", false) and not it.get("young", false))
			prey_models[id] = m
		var p: Vector2 = it.pos
		m.position = px(p, _lateral_z(float(it.lat)))
		var vx: float = Vector2(it.vel).x
		if it.kind == "shiners":
			if absf(vx) > 1.0:
				m.rotation.y = 0.0 if vx > 0.0 else PI
			var beat := _t * (9.0 + minf(absf(vx), 40.0) * 0.2) + float(it.phase)
			for mat in m.get_meta("swim"):
				(mat as ShaderMaterial).set_shader_parameter("bend", sin(beat) * 0.35)
				(mat as ShaderMaterial).set_shader_parameter("bend_tip", sin(beat - 0.9) * 0.35)
		elif it.kind == "crayfish":
			if absf(vx) > 1.0:
				m.rotation.y = PI if vx > 0.0 else 0.0   # it flees tail first
		else:
			m.rotation.y = float(it.phase)
	for id in prey_models.keys():
		if not seen.has(id):
			prey_models[id].queue_free()
			prey_models.erase(id)


func _make_prey(kind: String, big := false) -> Node3D:
	var root := Node3D.new()
	match kind:
		"shiners":   # (big: the 'Gwam's spring herring)
			root.set_meta("swim", _swimmer(root, "lures/shiners", (15.0 if big else 9.0) * S))
		"smelt":     # (Onota's: deep, silver, what the trout are down there for)
			root.set_meta("swim", _swimmer(root, "prey/smelt", 11.0 * S))
		"crayfish":
			var scn := load(ItemView.MODEL_DIR + "prey/crayfish.glb") as PackedScene
			if scn:
				var c := scn.instantiate() as Node3D
				c.scale = Vector3.ONE * 10.0 * S
				root.add_child(c)
		_:
			_sphere(root, 0.5, Vector3.ZERO, Color(0.14, 0.12, 0.1), Vector3(2.6 * S, 1.2 * S, 1.2 * S))
			_box(root, Vector3(1.6 * S, 0.2 * S, 3.4 * S), Vector3(0, 0.7 * S, 0), Color(0.82, 0.84, 0.86))
	scene.add_child(root)
	return root


# ------------------------------------------------------------ fish motion

## Front-to-back placement for a fish lateral_m meters off the cast line (minus is the
## far side, see SliceBank._back). Fish behind the line sit back toward the far wall, fish in front toward the cut
## face; the water column is deeper behind than in front, so the two sides scale
## differently to stay inside it.
func _lateral_z(lateral_m: float) -> float:
	var band := UnderwaterView.CORRIDOR_M + 0.5
	lateral_m = -lateral_m   # (the side view looks at the cast from its other side: east is right, north is back)
	if lateral_m >= 0.0:
		return lerpf(-0.05, Z_BACK + 0.2, clampf(lateral_m / band, 0.0, 1.0))
	return lerpf(-0.05, Z_FRONT - 0.15, clampf(-lateral_m / band, 0.0, 1.0))


## Fish farther back fade into the water colour.
func _haze(m: Node3D, lateral_m: float) -> void:
	var k := clampf(-lateral_m / (UnderwaterView.CORRIDOR_M + 0.5), 0.0, 1.0) * 0.6
	if absf(k - float(m.get_meta("haze"))) < 0.01:
		return
	m.set_meta("haze", k)
	var water: Color = uw.map_data.water_deep.darkened(0.2)
	for mat in m.get_meta("swim"):
		(mat as ShaderMaterial).set_shader_parameter("haze", k)
		(mat as ShaderMaterial).set_shader_parameter("haze_color", water)


## Eases a stored angle (or value) toward a goal and returns it.
func _ease(m: Node3D, key: String, goal: float, rate: float, angle := true) -> float:
	var cur := float(m.get_meta(key))
	var k := clampf(rate, 0.0, 1.0)
	var v := lerp_angle(cur, goal, k) if angle else lerpf(cur, goal, k)
	m.set_meta(key, v)
	return v


## Beats the tail: freq in beats per second, amp in radians. The head swings a
## little the other way so the whole fish flexes, not just the tail.
func _beat(m: Node3D, dt: float, freq: float, amp: float, head_yaw := 0.0, long_roll := 0.0) -> void:
	var ph := float(m.get_meta("beat")) + dt * freq * TAU
	m.set_meta("beat", fmod(ph, TAU * 64.0))
	var body := m.get_node("Body") as Node3D
	var snake := float(m.get_meta("snake", 0.0))
	if snake > 0.0:   # an eel: a wave runs down the whole body
		for mat in m.get_meta("swim"):
			(mat as ShaderMaterial).set_shader_parameter("snake", snake * (0.035 + 0.08 * amp))
			(mat as ShaderMaterial).set_shader_parameter("snake_phase", ph)
		body.rotation = Vector3(long_roll, head_yaw, 0.0)
		return
	for mat in m.get_meta("swim"):   # the shader bends the body; the tip trails by a fraction of a beat
		(mat as ShaderMaterial).set_shader_parameter("bend", sin(ph) * amp)
		(mat as ShaderMaterial).set_shader_parameter("bend_tip", sin(ph - 0.9) * amp)
	body.rotation = Vector3(long_roll, head_yaw - sin(ph) * amp * 0.22, 0.0)


## Orients the fish: yaw 0 faces right. pitch raises the nose; turn swings the
## body toward or away from the camera so it foreshortens.
func _pose(m: Node3D, yaw: float, pitch: float, turn := 0.0) -> void:
	var facing := signf(cos(yaw)) if absf(cos(yaw)) > 0.01 else 1.0
	m.basis = Basis(Vector3(0, 0, 1), pitch * facing) * Basis(Vector3.UP, yaw + turn)


## Free fish: cruise slow and loose, dart with fast hard beats, shake the
## head while holding a bait.
func _animate_swim(f: FishActor, m: Node3D, dt: float) -> void:
	var rate := dt * 8.0
	var yaw := _ease(m, "yaw", 0.0 if f.sprite.flip_h else PI, rate)
	var goal_pitch := clampf(atan2(-f.vel.y, absf(f.vel.x) + 4.0), -0.5, 0.5) * 0.6
	var pitch := _ease(m, "pitch", goal_pitch, dt * 5.0, false)
	_ease(m, "roll", 0.0, dt * 3.0, false)
	m.position = px(f.position, _lateral_z(f.lateral_m))
	_haze(m, f.lateral_m)
	var spd := clampf(f.vel.length() / 70.0, 0.0, 1.0)
	var freq := lerpf(2.2, 15.0, spd)
	var amp := lerpf(0.16, 0.42, spd)
	var head := 0.0
	var turn := 0.0
	match f.state:
		FishActor.State.BITE:   # mouthing the bait, head shaking
			head = sin(_t * 17.0) * 0.22
			freq = 6.0
		FishActor.State.SPOOKED:
			freq = 18.0
			amp = 0.5
		FishActor.State.CRUISE:
			turn = sin(_t * 0.4 + float(m.get_instance_id() % 97)) * 0.25   # idle drift side to side
	if f.state == FishActor.State.INTERESTED or f.state == FishActor.State.FOLLOW:
		# Fins flaring, tail ticking: a fish sizing something up.
		freq = maxf(freq, 4.0)
		amp = minf(amp, 0.22)
	_pose(m, yaw, pitch, turn)
	_beat(m, dt, freq, amp, head)


## The fish on the line. It reads the fight: runs and dives face away with a hard
## fast tail, being reeled in pulls it round by the mouth toward the rod, head
## shakes thrash the head, jumps follow the arc and rattle in the air, and as it
## tires the tail slows and it rolls onto its side, belly to the light.
func _animate_hooked(f: FishActor, m: Node3D, dt: float) -> void:
	var fight := uw.fight
	var dirv := uw.out_dir()
	m.position = px(f.position, _lateral_z(f.lateral_m))
	_haze(m, f.lateral_m)
	var last: Vector2 = m.get_meta("last")
	var raw := (f.position - last) / maxf(dt, 0.001)
	var vel: Vector2 = (m.get_meta("vel") as Vector2).lerp(raw, clampf(dt * 10.0, 0.0, 1.0))
	m.set_meta("vel", vel)
	m.set_meta("last", f.position)
	var fresh := clampf(fight.stamina, 0.0, 1.0)
	var tired := clampf((0.5 - fight.stamina) / 0.4, 0.0, 1.0)   # 0 while strong, 1 when spent
	var away := 0.0 if dirv > 0.0 else PI      # nose away from the angler
	var toward := PI - away                    # nose toward the angler
	# the line runs from the mouth up to the rod tip
	var line := uw.pulls_from() - f.position
	var line_pitch := clampf(atan2(-line.y, absf(line.x) + 1.0), -0.9, 0.9)
	var id := float(m.get_instance_id() % 97)
	var yaw_goal := toward
	var pitch_goal := line_pitch * clampf(fight.tension_frac() * 1.4, 0.0, 1.0)
	var turn := 0.0
	var head := 0.0
	var freq := lerpf(3.0, 9.0, fresh)
	var amp := lerpf(0.18, 0.4, fresh)
	var turn_rate := 6.0
	match fight.mode:
		FightLogic.Mode.RUN:
			yaw_goal = away
			pitch_goal = sin(_t * 1.7 + id) * 0.15
			turn = sin(_t * 2.3 + id) * 0.4   # veering as it bolts
			freq = lerpf(9.0, 19.0, fresh)
			amp = 0.52
		FightLogic.Mode.DIVE:
			yaw_goal = away
			pitch_goal = -0.75
			freq = lerpf(8.0, 16.0, fresh)
			amp = 0.48
		FightLogic.Mode.SHAKE:
			yaw_goal = toward
			head = sin(_t * 22.0) * 0.55
			turn = sin(_t * 11.0) * 0.35
			pitch_goal = line_pitch * 0.5 + sin(_t * 15.0) * 0.12
			freq = 13.0
			amp = 0.6
		FightLogic.Mode.JUMP:
			# Follow the arc: nose up on the way out, down on the way back in.
			pitch_goal = clampf(atan2(-vel.y, absf(vel.x) + 6.0), -1.25, 1.25)
			head = sin(_t * 26.0) * 0.45   # gill rattle
			turn = 0.5
			freq = 9.0
			amp = 0.75                     # body curled hard
			turn_rate = 3.0
		FightLogic.Mode.CHARGE:
			# swimming straight at you, line going slack
			yaw_goal = toward
			pitch_goal = fight.heading.y * 0.4
			turn = sin(_t * 3.1 + id) * 0.25
			freq = lerpf(10.0, 18.0, fresh)
			amp = 0.5
		_:
			if fight.slipping or fight.heading.x > 0.3:
				# Pulling against the drag: it swims away and the line pulls it back.
				yaw_goal = away
				pitch_goal = sin(_t * 1.3 + id) * 0.1
				freq = lerpf(7.0, 14.0, fresh)
				amp = 0.45
			else:
				# Being reeled: dragged round by the mouth, kicking against it.
				turn = sin(_t * 1.1 + id) * 0.3
	# A spent fish gives in: slow tail, rolls onto its side, nose up the line.
	freq = lerpf(freq, 2.0, tired * 0.8)
	amp = lerpf(amp, 0.2, tired * 0.6)
	if tired > 0.0 and fight.mode != FightLogic.Mode.JUMP:
		yaw_goal = lerp_angle(yaw_goal, toward, tired)
		pitch_goal = lerpf(pitch_goal, line_pitch, tired * 0.7)
	var yaw := _ease(m, "yaw", yaw_goal, dt * turn_rate)
	var pitch := _ease(m, "pitch", pitch_goal, dt * 6.0, false)
	var facing := signf(cos(yaw)) if absf(cos(yaw)) > 0.01 else 1.0
	var roll_goal := -facing * tired * 1.25   # belly toward the camera
	if fight.mode == FightLogic.Mode.SHAKE:
		roll_goal += sin(_t * 9.0) * 0.35
	var roll := _ease(m, "roll", roll_goal, dt * 3.0, false)
	_pose(m, yaw, pitch, turn * (1.0 - tired * 0.7))
	_beat(m, dt, freq, amp, head, roll)
	# Thrashing at the top throws water.
	var at_top := f.position.y < UnderwaterView.SURF_Y + 9.0
	if at_top and fight.mode != FightLogic.Mode.JUMP and (fight.mode == FightLogic.Mode.SHAKE or fresh > 0.4):
		if _rng.randf() < dt * (6.0 if fight.mode == FightLogic.Mode.SHAKE else 2.0):
			uw._splashes.append({"pos": Vector2(f.position.x + _rng.randf_range(-6, 6), UnderwaterView.SURF_Y), "age": 0.0})


# ------------------------------------------------------------ mesh helpers

func _sphere(parent: Node3D, r: float, pos: Vector3, col: Color, squash := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 8
	m.rings = 4
	mi.mesh = m
	mi.material_override = iso._mat(col)
	mi.position = pos
	mi.scale = squash
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	mi.mesh = m
	mi.material_override = iso._mat(col)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	return iso._box(parent, size, pos, col)


func _stick(parent: Node3D, a: Vector3, b: Vector3, r: float, col: Color) -> MeshInstance3D:
	var mi := _cyl(parent, r, 1.0, Vector3.ZERO, col)
	_orient_stick(mi, a, b)
	return mi


## Stretches a unit-height cylinder between two points.
func _orient_stick(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := maxf(0.001, d.length())
	var up := d / len
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var fwd := side.cross(up)
	mi.basis = Basis(side, up * len, fwd)
	mi.position = (a + b) * 0.5


# ------------------------------------------------------------ the angler at work

var _angler_phase := -1
var _fight_mode := -1
## A very light camera kick (px in the side view) on the hookset and when a fish bolts.
var _kick := Vector2.ZERO
var _kick_v := Vector2.ZERO
var _mid_px := Vector2.ZERO     # the middle of the screen, in the side view's px
const KICK_HOOKSET := 2.2
const KICK_RUN := 1.3


func kick_camera(d: Vector2, peak_px: float) -> void:
	_kick_v += d.normalized() * peak_px * 36.0   # (the spring peaks about 1/36 of the push)


## Feeds the angler what the rod is doing: reeling, twitches (the way the right stick
## was flicked), the hookset, the fight (load, the fish's direction, thrashing) and
## bowing to a jump. Then hands the 3D rod tip to the 2D line.
func _drive_angler(dt: float) -> void:
	var phase: int = uw.phase
	var fighting: bool = phase == UnderwaterView.Phase.FIGHT and uw.fight != null and uw.hooked != null
	var working: bool = phase in [UnderwaterView.Phase.RETRIEVE, UnderwaterView.Phase.BITE, UnderwaterView.Phase.FIGHT, UnderwaterView.Phase.SNAGGED]
	var reel := GameInput.reel_strength() * Camp.reel_mult() if working else 0.0
	var target := px(uw.bait_point(), 0.0)
	if fighting:
		target = px(uw.hooked.position, 0.0)
	elif uw.lure.uses_bobber:
		target = px(uw.bobber_draw_pos(), 0.0)
	var tension := 0.05 + 0.1 * reel
	if fighting:
		tension = uw.fight.tension_frac()
	elif phase == UnderwaterView.Phase.SNAGGED:
		tension = clampf(0.35 + uw.snag_tension, 0.0, 1.0)
	if fighting and _angler_phase != UnderwaterView.Phase.FIGHT:
		angler.hookset()
		kick_camera(Vector2(-uw.dir, -0.6), KICK_HOOKSET)
		_fight_mode = uw.fight.mode
	elif fighting:
		# with a fish on the stick holds the rod (no twitches); the button bows to a jump
		if Input.is_action_just_pressed("rod"):
			angler.lower_rod()
	elif GameInput.rod_pressed() and working:
		angler.twitch(_twitch_dir())
	if fighting and uw.fight.mode != _fight_mode:
		_fight_mode = uw.fight.mode
		if _fight_mode in [FightLogic.Mode.RUN, FightLogic.Mode.DIVE]:
			angler.yank(clampf(0.45 + uw.fight.stamina * 0.55, 0.0, 1.0))
			kick_camera(Vector2(uw.dir, 0.5), KICK_RUN)
	_lamp = move_toward(_lamp, 0.0 if uw.in_shack else IsoWorld.lamp_wanted(), dt * 3.0)
	angler.set_lamp(_lamp)
	angler.fight_hold = uw.fight.rod if fighting else Vector2.ZERO
	_angler_phase = phase
	var shaking: bool = fighting and uw.fight.mode == FightLogic.Mode.SHAKE
	angler.fish_tick(dt, reel, tension, to_global(target), fighting, shaking)
	# where the tip shows on screen: the camera looks down a few degrees, so a tip
	# nearer the camera than the cast line sits a little lower
	uw.rod_tip_3d = _screen_px(angler.rod_tip_position())
	uw.rod_line.clear()
	uw.rod_guides.clear()
	uw.rod_wraps.clear()
	if angler.rod and angler.rod.is_visible_in_tree():
		for p in angler.rod.blank_points():
			uw.rod_line.append(_screen_px(p))
		uw.rod_color = angler.rod.blank_color.lightened(0.12)
		uw.rod_wrap = angler.rod.wrap_color
		for g in angler.rod.guides:
			uw.rod_guides.append(_screen_px(g.global_position))
			uw.rod_wraps.append(_screen_px(g.get_parent().to_global(Vector3(0, g.position.y, 0))))


## A point of the angler's (global) -> px in the side view.
func _screen_px(at: Vector3) -> Vector2:
	var p := camera.global_transform.affine_inverse() * at
	return _mid_px + Vector2(p.x, -p.y) * UnderwaterView.H / camera.size


## The twitch as (toward the water, up): the way the right stick was flicked, or a
## snap of the tip downward for a button press.
var _lamp := 0.0   # the headlamp, as IsoWorld.lamp

func _twitch_dir() -> Vector2:
	if GameInput.rod_flick_this_frame:
		var st := GameInput.right_stick()
		return Vector2(st.x * uw.dir, -st.y)
	return Vector2(0.0, -1.0)
