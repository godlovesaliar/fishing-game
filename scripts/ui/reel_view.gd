class_name ReelView
extends TextureRect
## The reel on your rod, in the corner of the fishing view (models built by
## tools/blender/build_fight_reels.py). It carries what the bars used to:
##  - the line left on the spool: a long cast strips it down, reeling fills it back up
##  - the drag knob (spinning) or star (baitcaster) turns with the drag setting
##  - the handle and rotor turn as line comes in; when a fish takes line the spool
##    spins backward (and when the drag slips)
## Feed it `line_out_m` and `drag` each frame; it eases toward them.

const MODEL_DIR := "res://assets/models/reels/"
## Arbor (empty) and lip (full) radii, in step with build_fight_reels.py.
const SPIN_ARBOR := 0.0075
const SPIN_LIP := 0.0225
const CAST_ARBOR := 0.0055
const CAST_LIP := 0.0185
const LINE_COLORS := {"mono": Color("d8dcc8"), "fluorocarbon": Color("c9d6d4"), "braid": Color("56704a")}

var line_out_m := 0.0        # target: line off the reel right now
var capacity_m := 150.0      # line the spool holds when full
var spooled_m := 150.0       # line actually on the reel (less after cut-offs)
var drag := 0.7

var _shown_out := 0.0
var _vp: SubViewport
var _cam: Camera3D
var _spinning := true
var _spincast := false       # the push-button reel (SpincastReel), seen through its cover
var _parts := {}
var _crank := 0.0            # handle angle
var _spool := 0.0            # spool angle (spins back when line goes out)


static func make(reel: ReelData, line: LineData, px: Vector2) -> ReelView:
	var v := ReelView.new()
	v.custom_minimum_size = px
	v.size = px
	v._build(reel, line)
	return v


## How much line a reel holds (m). Spinning reels hold more than baitcasters; heavier
## line takes more room; braid is thinner for its strength, so more of it fits.
static func capacity_for(reel: ReelData, line: LineData) -> float:
	# (game scale, not tackle-shop scale: a long cast on the pond is ~25 m, and that has
	# to show plainly on the spool)
	var base := 60.0 if reel == null or reel.reel_type == "spinning" else (30.0 if reel.reel_type == "spincast" else 48.0)
	var lb := line.strength_lb if line else 6.0
	var k := pow(6.0 / maxf(lb, 1.0), 0.35)
	if line and line.line_type == "braid":
		k *= 1.3
	return base * k


func _build(reel: ReelData, line: LineData) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	_spinning = reel == null or reel.reel_type == "spinning"
	_spincast = reel != null and reel.reel_type == "spincast"
	capacity_m = capacity_for(reel, line)
	spooled_m = capacity_m
	_vp = SubViewport.new()
	# (rendered at the size it shows on screen, not the 480x270 canvas size: see _fit_resolution)
	_vp.size = Vector2i(custom_minimum_size * 3.0)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	texture = _vp.get_texture()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.86, 0.84, 0.8)
	env.environment.ambient_light_energy = 0.6
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.2
	_vp.add_child(sun)
	var id := String(reel.id) if reel else "basic_spinning"
	var path := MODEL_DIR + id + ".glb"
	if not ResourceLoader.exists(path):
		path = MODEL_DIR + ("basic_spinning" if _spinning else "basic_baitcast") + ".glb"
	var scn: Node3D
	if _spincast:
		scn = SpincastReel.make(LINE_COLORS.get(line.line_type, Color("d8dcc8")) if line else Color("d8dcc8"), true)
	else:
		scn = (load(path) as PackedScene).instantiate() as Node3D
	_vp.add_child(scn)
	for n in scn.find_children("*", "MeshInstance3D", true, false):
		_parts[String(n.name)] = n
	if _parts.has("Line") and line:
		var m := StandardMaterial3D.new()
		m.albedo_color = LINE_COLORS.get(line.line_type, Color("d8dcc8"))
		m.roughness = 0.55
		(_parts["Line"] as MeshInstance3D).material_override = m
	_cam = Camera3D.new()
	_cam.fov = 26.0
	_cam.near = 0.01
	_cam.far = 5.0
	_vp.add_child(_cam)
	if _spincast:
		# from the crank side, a little in front and above: the line shows through the cover
		_cam.look_at_from_position(Vector3(0.16, 0.13, -0.24), Vector3(0.008, 0.036, -0.006))
		_cam.fov = 30.0   # (wide enough that the crank stays in frame as it turns)
	elif _spinning:
		# from the handle side, a little in front and below: the line's height shows
		# against the spool's lip
		_cam.look_at_from_position(Vector3(0.15, -0.05, 0.34), Vector3(0.014, 0.024, 0.0))
	else:
		# from in front and above, looking down past the level wind onto the spool
		_cam.look_at_from_position(Vector3(0.2, 0.2, -0.13), Vector3(0.004, -0.004, -0.008))
	_shown_out = 0.0
	_apply(0.0)


func _process(dt: float) -> void:
	_fit_resolution()
	var before := _shown_out
	_shown_out = move_toward(_shown_out, line_out_m, maxf(4.0, absf(line_out_m - _shown_out) * 6.0) * dt)
	_apply(_shown_out - before)


## The game canvas is 480x270 scaled up to the window (x5 on a 2K screen), and the
## project draws textures with nearest filtering, so a small render blown up shows stair-
## stepped edges. The reel renders 1:1 with the pixels it covers on screen instead
## (re-checked every frame, so it follows window resizes and fullscreen).
func _fit_resolution() -> void:
	var k := get_global_transform_with_canvas().get_scale().x * get_viewport().get_final_transform().get_scale().x
	var want := Vector2i((size * maxf(k, 1.0)).round())
	want = want.clamp(Vector2i(64, 64), Vector2i(1024, 1024))
	if want != _vp.size:
		_vp.size = want


## `delta_m`: line that went out (+) or came in (-) since the last frame.
func _apply(delta_m: float) -> void:
	var r_arbor := SpincastReel.ARBOR if _spincast else (SPIN_ARBOR if _spinning else CAST_ARBOR)
	var r_lip := SpincastReel.LIP if _spincast else (SPIN_LIP if _spinning else CAST_LIP)
	var on_reel := clampf(spooled_m - _shown_out, 0.0, capacity_m)
	# (cubed rather than true to line volume, which hardly moves near full: the first
	# metres off a full spool take a big, plain bite, so a long cast reads at a glance)
	var fill := clampf(on_reel / maxf(capacity_m, 1.0), 0.0, 1.0)
	var r := lerpf(r_arbor, r_lip, fill * fill * fill)
	if _parts.has("Line"):
		var ln: MeshInstance3D = _parts["Line"]
		ln.visible = on_reel > 0.05
		ln.scale = Vector3(1, r, r) if (_spinning or _spincast) else Vector3(r, r, 1)
	# turning: a metre of line is about 1 / (2 pi r) turns of the spool
	var turns := delta_m / (TAU * maxf(r, 0.005))
	if delta_m < 0.0:
		_crank += -turns * TAU / 5.0   # (a handle turn winds several spool turns: gearing)
		if not _spinning:
			_spool += turns * TAU
	else:
		_spool += turns * TAU
	if _spincast:
		_set_rot("Spool", Vector3(_spool, 0, 0))
		_set_rot("Line", Vector3(_spool, 0, 0))
		_set_rot("Handle", Vector3(0, 0, _crank))
		_set_rot("Drag", Vector3(0, 0, -drag * 3.0))
	elif _spinning:
		_set_rot("Rotor", Vector3(-_crank * 5.0, 0, 0))
		_set_rot("Spool", Vector3(_spool, 0, 0))
		_set_rot("Handle", Vector3(0, 0, _crank))
		_set_rot("Drag", Vector3(-drag * 4.0, 0, 0))
	else:
		_set_rot("Spool", Vector3(0, 0, _spool))
		_set_rot("Handle", Vector3(0, 0, _crank))
		_set_rot("Drag", Vector3(0, 0, -drag * 3.0))


func _set_rot(part: String, r: Vector3) -> void:
	if _parts.has(part):
		(_parts[part] as Node3D).rotation = r
