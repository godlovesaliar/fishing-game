class_name HomeInterior
extends Control
## Inside your shack (and any home after it): a room of its own that main.gd loads in
## place of the lake. You walk about, use the furniture with Square, and R1 turns on
## arranging: the stick picks a piece, Cross lifts it, the stick slides it over the floor
## (or along the walls), L1 / R1 turn it, Cross sets it down, Square puts it away, and
## Triangle brings out something new. What's in the room is HomeBase.room (HomeRoom);
## the models are HomeKit. Units are real metres; the room's middle is the origin.

signal message(text: String)
signal left                              # out of the door
signal slept(hours: float)
signal list_wanted(page: Callable)       # open the paper list (main.gd) with this page
signal changed                           # something was moved, built or stored: save

const WALK := 1.55            # metres a second
const RADIUS := 0.17          # the angler's, for bumping into things
const REACH := 0.62           # from the edge of a piece
const PASS_TIME := 30.0       # game minutes a second, sitting with the button held
const SIT_REST := 4.0         # energy an hour in a chair
const LAMP_ENERGY := 2.6
const FOV := 34.0
const OK_TINT := Color(0.55, 0.95, 0.5, 0.33)
const BAD_TINT := Color(1.0, 0.25, 0.2, 0.42)
const PICK_TINT := Color(1.0, 0.86, 0.5, 0.26)
enum { WALKING, SITTING, WAKING, PICKING, CARRYING }

var active := false           # main.gd: this is what's on screen, with no menu over it
var angler: Angler
var _eat: EatPose            # something to eat or drink in hand (Camp.held)
var doing := WALKING
var _vp: SubViewport
var _view: TextureRect
var _world: Node3D
var _cam: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
var _window: SpotLight3D
var _lamp: OmniLight3D
var _pane: ShaderMaterial
var _post: ShaderMaterial
var _nodes: Array = []        # [piece, Node3D]: the furniture as drawn
var _pos := Vector3.ZERO      # the angler's feet
var _yaw := PI
var _pace := 0.0
var _near := {}               # the piece Square would use
var _seat := {}
var _picked := {}
var _held := {}               # what's being placed, and where it was ({} if it's new)
var _held_from := {}
var _held_node: Node3D
var _tints := {}
var _t := 0.0
var _lid := 0.0
var _wake_t := 0.0
var _bed_hold := -1.0        # Square is down by the bed: let go for sleep, hold to rest
var _hush := 0               # frames after arranging that its last button is still ignored


func room() -> Dictionary:
	return HomeRoom.room_for(HomeBase.home_level)


func half() -> Vector2:
	return Vector2(room().cols, room().rows) * HomeRoom.CELL * 0.5


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Builds the room. `look` is the game's look (main.gd LOOK_NAMES) and `post` its filter.
func build(look: int, post: ShaderMaterial) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	HomeBase.room.furnish()
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.positional_shadow_atlas_size = 2048
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_view = TextureRect.new()
	_view.texture = _vp.get_texture()
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_fit()
	_world = Node3D.new()
	_vp.add_child(_world)
	var shell := HomeKit.shell(room(), WorldClock.season)
	_world.add_child(shell.root)
	_pane = shell.pane
	_lights(shell.glass)
	_cam = Camera3D.new()
	_cam.fov = FOV
	_cam.near = 0.1
	_cam.far = 40.0
	_vp.add_child(_cam)
	angler = Angler.new()
	angler.scale = Vector3.ONE * (Angler.RIG_HEIGHT / Angler.HEIGHT)
	angler.show_rod = false
	_world.add_child(angler)
	angler.restyle()
	angler.stepped.connect(func(): Sfx.play_any("step_dock", 0.22))
	dress()
	_place_all()
	_pos = _door()
	_yaw = PI
	set_look(look, post)
	_tick_light()
	_place_angler()
	_aim_camera(1.0)


## The look: the painterly filter over the room, or just its color grade in the others
## (everything in here is close up, so the Hybrid look would keep it all crisp).
func set_look(look: int, post: ShaderMaterial) -> void:
	if _post == null:
		var copy := BackBufferCopy.new()
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		add_child(copy)
		var r := ColorRect.new()
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_post = post.duplicate() as ShaderMaterial
		r.material = _post
		add_child(r)
	_post.set_shader_parameter("mode", look)
	_post.set_shader_parameter("paint", 0.0)
	_post.set_shader_parameter("haze", 0.0)


func dress() -> void:
	WornGear.dress(angler, GameState.worn)


## The room is drawn at the size it covers on screen.
func _fit() -> void:
	var win := Vector2(get_window().size)
	var k := maxf(1.0, floorf(minf(win.x / 480.0, win.y / 270.0)))
	var want := Vector2i(Vector2(480, 270) * k)
	if _vp.size != want:
		_vp.size = want


func _door() -> Vector3:
	var r := room()
	return Vector3((r.door[0] + r.door[1]) * 0.5 * HomeRoom.CELL - half().x, 0, half().y - 0.3)


# ------------------------------------------------------------ light

func _lights(glass: Vector3) -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.045, 0.038, 0.035)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = _env
	_vp.add_child(we)
	# daylight from the open front, soft, and a shaft through the window
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-50, 7, 0)
	_sun.shadow_enabled = true
	_sun.shadow_blur = 2.5
	_sun.directional_shadow_max_distance = 16.0
	_world.add_child(_sun)
	_window = SpotLight3D.new()
	_window.position = glass + Vector3(-0.35, 1.15, -1.3)
	_window.spot_range = 7.0
	_window.spot_angle = 30.0
	_window.shadow_enabled = true
	_world.add_child(_window)
	_window.look_at_from_position(_window.position, glass + Vector3(0.0, 0.0, 0.0))
	_lamp = OmniLight3D.new()
	_lamp.light_color = Color(1.0, 0.82, 0.6)
	_lamp.omni_range = 6.0
	_lamp.omni_attenuation = 0.9
	_lamp.shadow_enabled = true
	_lamp.shadow_blur = 1.5
	_world.add_child(_lamp)


func _tick_light() -> void:
	var day := WorldClock.daylight()
	var grey := WorldClock.weather in [&"overcast", &"rain", &"foggy"]
	var warm := clampf(1.0 - absf(WorldClock.hour() - 13.0) / 7.0, 0.0, 1.0)
	_sun.light_energy = lerpf(0.09, 0.5 if grey else 0.56, day)
	_sun.light_color = Color(0.5, 0.6, 0.95).lerp(Color(1.0, 0.93, 0.84), day)
	_window.light_energy = lerpf(0.25, 1.2 if grey else 3.2, day)
	_window.light_color = Color(0.55, 0.66, 1.0).lerp(Color(1.0, 0.72, 0.45).lerp(Color(1.0, 0.95, 0.85), warm), day)
	_env.ambient_light_color = Color(0.3, 0.36, 0.55).lerp(Color(0.86, 0.82, 0.78), day)
	_env.ambient_light_energy = lerpf(0.34, 0.46, day)
	_pane.set_shader_parameter("day", day)
	var sky := Color(0.03, 0.04, 0.09).lerp(Color(0.72, 0.75, 0.77) if grey else Color(0.62, 0.76, 0.9).lerp(Color(0.95, 0.72, 0.52), 1.0 - warm), day)
	_pane.set_shader_parameter("sky", sky)
	var on := HomeBase.room.light and _lamp.has_meta("up")
	_lamp.visible = on
	_lamp.light_energy = LAMP_ENERGY * lerpf(1.0, 0.18, day) * (1.0 + 0.025 * sin(_t * 7.0) + 0.015 * sin(_t * 17.3))
	for e in _nodes:
		if e[0].kind == "lantern":
			var m := (e[1].get_node("Glass") as MeshInstance3D).material_override as StandardMaterial3D
			m.emission_energy_multiplier = 1.6 if on else 0.0


# ------------------------------------------------------------ the furniture

func _place_all() -> void:
	for e in _nodes:
		e[1].queue_free()
	_nodes.clear()
	_lamp.remove_meta("up")
	for p in HomeBase.room.pieces:
		_draw_piece(p)


func _draw_piece(p: Dictionary) -> Node3D:
	var n := HomeKit.make(p)
	if p.kind == "pegs":
		var first := 0
		for q in HomeBase.room.pieces:
			if is_same(q, p):
				break
			if q.kind == "pegs":
				first += HomeRoom.RODS_PER_PEGS
		HomeKit.hang_rods(n, HomeBase.room.hung.slice(first, first + HomeRoom.RODS_PER_PEGS))
	_world.add_child(n)
	_stand(n, p)
	_nodes.append([p, n])
	return n


func _stand(n: Node3D, p: Dictionary) -> void:
	n.transform = place_of(p)
	if p.kind == "lantern":
		_lamp.position = n.transform * Vector3(0, 1.7, 0.24)
		_lamp.set_meta("up", true)


## Where a piece stands in the room.
func place_of(p: Dictionary) -> Transform3D:
	var h := half()
	var c := HomeRoom.CELL
	if HomeRoom.is_wall(p.kind):
		var wide: int = HomeRoom.PIECES[p.kind].wall
		var r := room()
		var mid: float = p.slot + wide * 0.5
		match HomeRoom.wall_of(p.slot, wide, r):
			0:
				return Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-h.x, 0, h.y - mid * c))
			2:
				return Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(h.x, 0, (mid - r.rows - r.cols) * c - h.y))
		return Transform3D(Basis.IDENTITY, Vector3((mid - r.rows) * c - h.x, 0, -h.y))
	var rect := HomeRoom.rect_of(p)
	var at := Vector2(rect.position) * c + Vector2(rect.size) * c * 0.5 - h
	return Transform3D(Basis(Vector3.UP, -PI / 2.0 * p.rot), Vector3(at.x, 0, at.y))


func _node_of(p: Dictionary) -> Node3D:
	for e in _nodes:
		if is_same(e[0], p):
			return e[1]
	return null


## A piece's floor in metres (a wall piece: a sliver along its wall).
func _area(p: Dictionary) -> Rect2:
	if HomeRoom.is_wall(p.kind):
		var t := place_of(p)
		var along: Vector3 = t.basis.x * float(HomeRoom.PIECES[p.kind].wall) * HomeRoom.CELL * 0.5
		var a := Vector2(t.origin.x - along.x, t.origin.z - along.z)
		return Rect2(a, Vector2.ZERO).expand(Vector2(t.origin.x + along.x, t.origin.z + along.z))
	var r := HomeRoom.rect_of(p)
	return Rect2(Vector2(r.position) * HomeRoom.CELL - half(), Vector2(r.size) * HomeRoom.CELL)


func _redraw(p: Dictionary) -> void:
	for i in _nodes.size():
		if is_same(_nodes[i][0], p):
			_nodes[i][1].queue_free()
			_nodes.remove_at(i)
			break
	_draw_piece(p)


## A soft wash of color over a piece: picked, or whether it can go there.
func _tint(n: Node3D, c: Color) -> void:
	if n == null:
		return
	var m: Material = null
	if c.a > 0.0:
		if not _tints.has(c):
			var sm := StandardMaterial3D.new()
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			sm.albedo_color = c
			_tints[c] = sm
		m = _tints[c]
	for mi in n.find_children("*", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).material_overlay = m


# ------------------------------------------------------------ each frame

func _process(dt: float) -> void:
	_t += dt
	_hush = maxi(0, _hush - 1)
	_fit()
	_tick_light()
	match doing:
		WALKING:
			_walk(dt)
		SITTING:
			_sit(dt)
		WAKING:
			_wake(dt)
	if doing in [PICKING, CARRYING]:
		angler.locomote(0.0, false)
	if _eat == null and Camp.is_holding():
		_eat = EatPose.on(angler)
	if _eat:
		_eat.free = doing in [WALKING, SITTING]
	_place_angler()
	_aim_camera(clampf(dt * 3.0, 0.0, 1.0))
	for e in _nodes:
		if e[0].kind == "chest":
			(e[1].get_node("Lid") as Node3D).rotation.x = -1.25 * smoothstep(0.0, 1.0, _lid)
	if active:
		_lid = move_toward(_lid, 0.0, dt * 3.0)
	elif _lid > 0.0:
		_lid = minf(1.0, _lid + dt * 3.0)


func _place_angler() -> void:
	angler.position = _pos
	angler.rotation.y = _yaw


## The camera hangs over the open front and leans a little after you.
func _aim_camera(k: float) -> void:
	var h := half()
	var lean := Vector3(_pos.x * 0.16, 0, _pos.z * 0.1)
	var eye := Vector3(0, 4.35, h.y + 4.3) + lean
	var at := Vector3(0, 0.78, -0.1) + lean
	var want := Transform3D(Basis.IDENTITY, eye).looking_at(at)
	_cam.transform = want if k >= 1.0 else _cam.transform.interpolate_with(want, k)


func _walk(dt: float) -> void:
	var push := GameInput.raw_move_vector() if active else Vector2.ZERO
	_pace = lerpf(_pace, WALK * minf(push.length(), 1.0), clampf(dt * 10.0, 0.0, 1.0)) if push.length() > 0.05 else 0.0
	var went := 0.0
	if _pace > 0.0:
		var step := push.normalized() * _pace * dt
		var was := _pos
		for axis in [Vector3(step.x, 0, 0), Vector3(0, 0, step.y)]:
			if _clear(_pos + axis) or not _clear(_pos):   # (never stuck inside something)
				_pos += axis
		_pos = _keep_in(_pos)
		went = _pos.distance_to(was) / maxf(dt, 0.0001)
		_yaw = lerp_angle(_yaw, atan2(push.x, push.y), clampf(dt * 12.0, 0.0, 1.0))
	angler.locomote(went / angler.scale.x, false)
	_near = _find_near()
	if not active or _hush > 0:
		return
	if _pos.z > half().y + 0.04:
		left.emit()
		return
	if _bed_hold >= 0.0:
		_bed_hold += dt
		if not _near.is_empty() and _near.kind == "cot":
			if not Input.is_action_pressed("interact"):
				_bed_hold = -1.0
				use(_near)
			elif _bed_hold >= Player.HOLD_TO_CHOP:
				_bed_hold = -1.0
				_seat = _near
				doing = SITTING
				Sfx.play("ui_move_01", 0.2)
		else:
			_bed_hold = -1.0
	elif Input.is_action_just_pressed("interact") and not _near.is_empty() and _near.kind == "cot":
		_bed_hold = 0.0
	elif Input.is_action_just_pressed("interact") and not _near.is_empty():
		use(_near)
	elif Input.is_action_just_pressed("interact") and _by_door():
		left.emit()
	elif Input.is_action_just_pressed("drag_up"):
		arrange()


func _keep_in(p: Vector3) -> Vector3:
	var h := half()
	var d := _door()
	var in_door := absf(p.x - d.x) < HomeRoom.CELL - 0.08
	p.x = clampf(p.x, -h.x + RADIUS + 0.03, h.x - RADIUS - 0.03)
	p.z = clampf(p.z, -h.y + RADIUS + 0.03, h.y + (0.1 if in_door else -RADIUS))
	return p


func _by_door() -> bool:
	return absf(_pos.x - _door().x) < 0.4 and _pos.z > half().y - 0.7


func _clear(at: Vector3) -> bool:
	for p in HomeBase.room.pieces:
		if HomeRoom.is_wall(p.kind) or HomeRoom.is_rug(p.kind):
			continue
		if _gap(_area(p), at) < RADIUS:
			return false
	return true


static func _gap(r: Rect2, at: Vector3) -> float:
	var q := Vector2(at.x, at.z)
	return q.distance_to(q.clamp(r.position, r.end))


## The nearest clear bit of floor.
func _free_near(at: Vector3) -> Vector3:
	for ring in 24:
		for i in maxi(1, ring * 6):
			var a := TAU * i / maxf(1.0, ring * 6.0) + PI / 2.0
			var p := _keep_in(at + Vector3(cos(a), 0, sin(a)) * ring * 0.1)
			p.z = minf(p.z, half().y - RADIUS)
			if _clear(p):
				return p
	return _door()


func _find_near() -> Dictionary:
	var best := {}
	var best_d := REACH
	var ahead := Vector2(sin(_yaw), cos(_yaw))
	for p in HomeBase.room.pieces:
		if String(HomeRoom.PIECES[p.kind].use) == "":
			continue
		var r := _area(p)
		var d := _gap(r, _pos)
		if d > REACH:
			continue
		# (what you're facing comes first)
		var to := Vector2(_pos.x, _pos.z).clamp(r.position, r.end) - Vector2(_pos.x, _pos.z)
		if to.length() > 0.02:
			d += 0.2 * (1.0 - to.normalized().dot(ahead))
		if d < best_d or best.is_empty():
			best_d = d
			best = p
	return best


# ------------------------------------------------------------ using things

func use(p: Dictionary) -> void:
	match String(HomeRoom.PIECES[p.kind].use):
		"sleep":
			list_wanted.emit(_sleep_page)
		"sit":
			_seat = p
			doing = SITTING
			Sfx.play("ui_move_01", 0.2)
		"light":
			HomeBase.room.light = not HomeBase.room.light
			Sfx.play("ui_move_01", 0.35)
			changed.emit()
		"store":
			_lid = 0.01
			list_wanted.emit(_chest_page)
		"rods":
			list_wanted.emit(_rods_page)
		"shelf":
			list_wanted.emit(_shelf_page.bind(p))


func _use_label(p: Dictionary) -> String:
	match String(HomeRoom.PIECES[p.kind].use):
		"sleep": return "Sleep"
		"sit": return "Sit"
		"light": return "Put out" if HomeBase.room.light else "Light"
		"store": return "Open"
		"rods": return "Rods"
		"shelf": return "Shelf"
	return ""


## Where you sit on a piece, facing +Z: on the bed, its edge, toward the open floor.
func _seat_at() -> Transform3D:
	var t := place_of(_seat)
	if _seat.kind != "cot":
		return t
	var side := 1.0
	var open := t * Vector3(0.75, 0, 0.1)
	if not _clear(open) or _keep_in(open).distance_to(open) > 0.01:
		side = -1.0
	return t * Transform3D(Basis(Vector3.UP, side * PI / 2.0), Vector3(side * 0.24, 0, 0.1))


func _sit(dt: float) -> void:
	var t := _seat_at()
	_pos = _pos.lerp(t.origin + t.basis.z * (0.02 if _seat.kind == "stool" else -0.02), clampf(dt * 9.0, 0.0, 1.0))
	_yaw = lerp_angle(_yaw, t.basis.get_euler().y, clampf(dt * 9.0, 0.0, 1.0))
	angler.locomote(0.0, false)
	angler.seated = true
	angler.pose.chair_hip = (HomeKit.COT_TOP if _seat.kind == "cot" else HomeKit.SEAT[_seat.kind]) + 0.1
	if _seat.kind == "cot" and active:
		Camp.rest(dt)
	if not active:
		return
	if Input.is_action_pressed("reel"):
		var mins := PASS_TIME * dt
		if Camp.enabled:
			Camp.energy = minf(100.0, Camp.energy + mins / 60.0 * SIT_REST)
		WorldClock.advance(mins)
	elif GameInput.raw_move_vector().length() > 0.5:
		stand_up()


func stand_up() -> void:
	if doing != SITTING:
		return
	var t := _seat_at()
	doing = WALKING
	angler.seated = false
	_pos = _free_near(t.origin + t.basis.z * 0.45)
	_seat = {}


## In bed, then up: `quiet` skips straight to standing beside it.
func wake() -> void:
	angler.seated = false
	for p in HomeBase.room.pieces:
		if p.kind == "cot":
			_seat = p
			doing = WAKING
			_wake_t = 0.0
			angler.wake_up()
			_lie()
			_place_angler()
			return
	doing = WALKING


## Lying on the cot, head on the pillow.
func _lie() -> void:
	var t := place_of(_seat)
	_pos = t * Vector3(0, HomeKit.COT_TOP + 0.03, 0.05)
	_yaw = t.basis.get_euler().y


func _wake(dt: float) -> void:
	_wake_t += dt
	if _wake_t < 2.0:
		return
	# out of bed: a quick turn of the covers, and you're standing beside it
	var t := place_of(_seat)
	angler.cancel_sleep()
	doing = WALKING
	_pos = _free_near(t * Vector3(0.65, 0, 0.2))
	_yaw = t.basis.get_euler().y + PI / 2.0
	_seat = {}


func _sleep_page() -> Dictionary:
	var rows: Array = []
	var h := WorldClock.hour()
	var first := 0 if h >= 19.0 or h < 5.0 else (1 if h < 11.0 else (2 if h < 17.0 else 3))
	for i in 4:
		var when: String = TentMenu.WAKE[(first + i) % 4]
		var mins := fposmod(float(Camp.SLEEP_TIMES[when]) * 60.0 - WorldClock.minutes, 1440.0)
		if mins <= 30.0:
			mins += 1440.0
		rows.append({"label": TentMenu.WAKE_NAMES[when], "right": "%d h" % roundi(mins / 60.0), "act": _sleep.bind(when)})
	var bag := Camp.bag_here("home")
	if GameState.has_gear(&"sleeping_bag"):
		rows.append({"head": "Sleeping bag"})
		if bag:
			rows.append({"label": "Roll it up", "act": func():
				Camp.roll_bag()
				_bed_made()})
		else:
			rows.append({"label": "Lay it out", "ok": Camp.bag_loose(), "right": "" if Camp.bag_loose() else "In the tent", "act": func():
				Camp.lay_bag("home")
				_bed_made()})
	var notes := ["Rest +%d%%" % roundi((_rest() - 1.0) * 100.0)]
	if bag:
		notes.append("Sleeping bag: rest +%d%%" % roundi((Camp.BAG_REST - 1.0) * 100.0))
	if Camp.enabled and Camp.fullness < 30.0:
		notes.append("Hungry: less rest")
	return {"title": "Sleep until", "notes": notes, "rows": rows}


func _rest() -> float:
	return float(HomeBase.LEVELS[HomeBase.home_level].sleep)


func _bed_made() -> void:
	Sfx.play("camp_sleepbag_01", 0.5)
	for p in HomeBase.room.pieces:
		if p.kind == "cot":
			_redraw(p)
			break
	changed.emit()


func _sleep(when: String) -> bool:
	var hours := Camp.sleep_until(when, _rest(), Camp.bag_here("home"))
	Sfx.play("sleep_transition_01", 0.5, 0.0)
	slept.emit.call_deferred(hours)   # (once the list has closed)
	return true


func _chest_page() -> Dictionary:
	var r := HomeBase.room
	var rows: Array = [{"head": "With you"}]
	for id in Camp.food:
		if int(Camp.food[id]) > 0 and DB.food.has(id):
			rows.append({"label": DB.food[id].display_name, "right": "x%d" % int(Camp.food[id]), "ok": r.meals() < HomeRoom.CHEST_MEALS, "act": _move_food.bind(id, true)})
	for id in GameState.tackle:
		var n := GameState.lure_count(id)
		if n > 0 and DB.lure(id):
			var tied := GameState.tied_count(id)
			rows.append({"label": DB.lure(id).display_name, "right": ("x%d, tied on" if tied > 0 else "x%d") % n, "ok": n > tied, "act": _move_tackle.bind(id, true)})
	if rows.size() == 1:
		rows.append({"label": "Nothing", "ok": false, "act": Callable()})
	rows.append({"head": "In the chest"})
	var had := rows.size()
	for key in r.chest.food:
		if DB.food.has(StringName(key)):
			rows.append({"label": DB.food[StringName(key)].display_name, "right": "x%d" % int(r.chest.food[key]), "ok": Camp.food_count() < Camp.food_capacity(), "act": _move_food.bind(StringName(key), false)})
	for key in r.chest.tackle:
		if DB.lure(StringName(key)):
			rows.append({"label": DB.lure(StringName(key)).display_name, "right": "x%d" % int(r.chest.tackle[key]), "act": _move_tackle.bind(StringName(key), false)})
	if rows.size() == had:
		rows.append({"label": "Empty", "ok": false, "act": Callable()})
	return {"title": "Storage Chest", "notes": ["Pack %d/%d meals   Chest %d/%d" % [Camp.food_count(), Camp.food_capacity(), r.meals(), HomeRoom.CHEST_MEALS]], "rows": rows}


func _move_food(id: StringName, put_in: bool) -> void:
	if HomeBase.room.store_food(id, put_in):
		changed.emit()


func _move_tackle(id: StringName, put_in: bool) -> void:
	if HomeBase.room.store_tackle(id, put_in):
		changed.emit()


func _rods_page() -> Dictionary:
	var r := HomeBase.room
	var rows: Array = []
	var with_you := GameState.rod_choices()
	for id in GameState.owned_rods:
		var rod := DB.rod(id)
		if rod == null:
			continue
		var up := r.is_hung(id)
		var where := "Hung" if up else ("In hand" if GameState.equipped_rod == id else "With you")
		var ok: bool = up or (r.hung.size() < r.peg_room() and with_you.size() > 1 and id in with_you)
		rows.append({"label": rod.display_name, "right": where, "ok": ok, "act": func():
			if up:
				r.take_down(id)
			else:
				r.hang(id)
			Sfx.play("ui_equip_rod_01", 0.5)
			for p in r.pieces.duplicate():
				if p.kind == "pegs":
					_redraw(p)
			changed.emit()})
	if rows.is_empty():
		rows.append({"label": "No rods", "ok": false, "act": Callable()})
	return {"title": "Rod Pegs", "notes": ["%d of %d pegs used" % [r.hung.size(), r.peg_room()]], "rows": rows}


func _shelf_page(p: Dictionary) -> Dictionary:
	var rows: Array = []
	var on: Array = p.get("show", [])
	for g in DB.by_price(DB.gear):
		if not GameState.has_gear(g.id) or g.id in [&"rug", &"door", &"tar_paper", &"hand_cart"]:
			continue
		var key := String(g.id)
		rows.append({"label": g.display_name, "right": "On the shelf" if key in on else "", "ok": key in on or on.size() < HomeRoom.SHELF_HOLDS, "act": func():
			if HomeBase.room.show_on(p, key):
				for q in HomeBase.room.pieces.duplicate():
					if q.kind == "shelf":
						_redraw(q)
				changed.emit()})
	if rows.is_empty():
		rows.append({"label": "Nothing to set out", "ok": false, "act": Callable()})
	return {"title": "Shelf", "notes": ["%d of %d" % [on.size(), HomeRoom.SHELF_HOLDS]], "rows": rows}


# ------------------------------------------------------------ arranging

func arrange() -> void:
	stand_up()
	doing = PICKING
	_picked = {}
	var best := INF
	for p in HomeBase.room.pieces:   # (start on what's nearest you)
		var d := _gap(_area(p), _pos)
		if d < best:
			best = d
			_picked = p
	_tint(_node_of(_picked), PICK_TINT)
	Sfx.play("ui_select_01", 0.35)


func _done_arranging() -> void:
	_tint(_node_of(_picked), Color(0, 0, 0, 0))
	_picked = {}
	doing = WALKING
	_hush = 2
	if not _clear(_pos):
		_pos = _free_near(_pos)
	Sfx.play("ui_back_01", 0.3)


func _unhandled_input(event: InputEvent) -> void:
	if not active or not doing in [PICKING, CARRYING]:
		return
	var dir := GameInput.nav_dir(event)
	var ok := event.is_action_pressed("ui_accept") or event.is_action_pressed("confirm")
	if doing == PICKING:
		if dir != Vector2i.ZERO:
			_pick_next(dir)
		elif ok:
			if not _picked.is_empty():
				_lift(_picked)
		elif event.is_action_pressed("tackle"):
			list_wanted.emit(_make_page)
		elif event.is_action_pressed("interact"):
			if not _picked.is_empty():
				_put_away(_picked)
		elif event.is_action_pressed("cancel"):
			_done_arranging()
		else:
			return
	else:
		if dir != Vector2i.ZERO:
			_slide(dir)
		elif ok:
			_set_down()
		elif event.is_action_pressed("drag_up"):
			_turn(1)
		elif event.is_action_pressed("drag_down"):
			_turn(-1)
		elif event.is_action_pressed("interact"):
			_stow_held()
		elif event.is_action_pressed("cancel"):
			_back_down()
		else:
			return
	get_viewport().set_input_as_handled()


func _on_screen(p: Dictionary) -> Vector2:
	var t := place_of(p)
	return _cam.unproject_position(t.origin + Vector3(0, 1.5 if HomeRoom.is_wall(p.kind) else 0.3, 0))


func _pick_next(dir: Vector2i) -> void:
	var best := {}
	var best_d := INF
	var from := _on_screen(_picked) if not _picked.is_empty() else Vector2(_vp.size) * 0.5
	for p in HomeBase.room.pieces:
		if is_same(p, _picked):
			continue
		var d := _on_screen(p) - from
		var ahead := d.dot(Vector2(dir))
		var off := absf(d.dot(Vector2(dir).orthogonal()))
		if ahead < 4.0 or off > ahead * 2.5:
			continue
		if ahead + off * 2.0 < best_d:
			best_d = ahead + off * 2.0
			best = p
	if best.is_empty():
		return
	_tint(_node_of(_picked), Color(0, 0, 0, 0))
	_picked = best
	_tint(_node_of(_picked), PICK_TINT)
	Sfx.play("ui_move_01", 0.25)


func _lift(p: Dictionary) -> void:
	_held_from = p
	_held = p.duplicate(true)
	_held_node = _node_of(p)
	doing = CARRYING
	Sfx.play("ui_select_01", 0.35)
	_show_held()


## Something new in your hands (from the list): where there's room first, to slide from there.
func _bring(kind: String) -> bool:
	var p := HomeBase.room.free_place(kind, room())
	if p.is_empty():
		message.emit("No room")
		return true
	_tint(_node_of(_picked), Color(0, 0, 0, 0))
	_picked = {}
	_held_from = {}
	_held = p
	_held_node = HomeKit.make(p)
	_world.add_child(_held_node)
	doing = CARRYING
	_show_held()
	return true


func _fits() -> bool:
	return HomeBase.room.fits(_held, room(), _held_from)


func _show_held() -> void:
	_stand(_held_node, _held)
	_held_node.position.y += 0.0 if HomeRoom.is_wall(_held.kind) else 0.06
	_tint(_held_node, OK_TINT if _fits() else BAD_TINT)


func _slide(dir: Vector2i) -> void:
	var r := room()
	if HomeRoom.is_wall(_held.kind):
		var wide: int = HomeRoom.PIECES[_held.kind].wall
		# along the wall you see it on: on the side walls up and down work too, and a side
		# press at a corner carries on round it
		var wall := HomeRoom.wall_of(_held.slot, wide, r)
		var step := dir.x
		if dir.y != 0:
			step = 0 if wall == 1 else (-dir.y if wall == 0 else dir.y)
		if step == 0:
			return
		var s: int = _held.slot + step
		while s >= 0 and s + wide <= HomeRoom.wall_spots(r) and HomeRoom.wall_of(s, wide, r) < 0:
			s += step
		if HomeRoom.wall_of(s, wide, r) < 0:
			return
		_held.slot = s
	else:
		var f := HomeRoom.footprint(_held.kind, _held.rot)
		_held.x = clampi(_held.x + dir.x, 0, r.cols - f.x)
		_held.y = clampi(_held.y + dir.y, 0, r.rows - f.y)
	Sfx.play("ui_move_01", 0.2)
	_show_held()


func _turn(way: int) -> void:
	if HomeRoom.is_wall(_held.kind):
		return
	# (about its middle, kept inside the walls)
	var was := HomeRoom.footprint(_held.kind, _held.rot)
	_held.rot = posmod(_held.rot + way, 4)
	var f := HomeRoom.footprint(_held.kind, _held.rot)
	_held.x = clampi(_held.x + (was.x - f.x) / 2, 0, room().cols - f.x)
	_held.y = clampi(_held.y + (was.y - f.y) / 2, 0, room().rows - f.y)
	Sfx.play("ui_move_01", 0.3)
	_show_held()


func _set_down() -> void:
	if not _fits():
		Sfx.play("ui_deny_01", 0.35)
		return
	if _held_from.is_empty():
		_held_node.queue_free()
		_held_node = null
		if not HomeBase.room.add(_held, room(), HomeBase.home_tile):
			Sfx.play("ui_deny_01", 0.35)
			_picked = {}
			doing = PICKING
			return
		_draw_piece(_held)
		_picked = _held
	else:
		for k in ["x", "y", "rot", "slot"]:
			if _held.has(k):
				_held_from[k] = _held[k]
		_picked = _held_from
	Sfx.play("uw_wood_knock_01", 0.5)
	_settle()
	changed.emit()


func _back_down() -> void:
	if _held_from.is_empty():
		_held_node.queue_free()
		_picked = {}
	else:
		_picked = _held_from
	Sfx.play("ui_back_01", 0.3)
	_settle()


func _settle() -> void:
	_held = {}
	_held_from = {}
	_held_node = null
	doing = PICKING
	if not _picked.is_empty():
		_stand(_node_of(_picked), _picked)
		_tint(_node_of(_picked), PICK_TINT)


func _stow_held() -> void:
	if _held_from.is_empty():
		_back_down()
		return
	var p := _held_from
	_back_down()
	_put_away(p)


func _put_away(p: Dictionary) -> void:
	HomeBase.room.put_away(p)
	_picked = {}
	Sfx.play("ui_back_01", 0.35)
	_place_all()
	message.emit("%s put away" % HomeRoom.PIECES[p.kind].name)
	changed.emit()


## What you can bring out or build.
func _make_page() -> Dictionary:
	var r := HomeBase.room
	var at := HomeBase.home_tile
	var ready: Array = []
	var build: Array = []
	for kind in HomeRoom.PIECES:
		var d: Dictionary = HomeRoom.PIECES[kind]
		if r.spare(kind) > 0:
			ready.append({"label": d.name, "right": "x%d" % r.spare(kind), "act": _bring.bind(kind)})
		elif d.has("cost"):
			var cost: Array = []
			for k in d.cost:
				cost.append("%d %s" % [d.cost[k], k if int(d.cost[k]) > 1 else String(k).trim_suffix("s")])
			var full: bool = r.placed(kind) >= int(d.max)
			build.append({"label": d.name, "right": "%d built" % r.placed(kind) if full else ", ".join(cost), "ok": r.can_make(kind, at), "act": _bring.bind(kind)})
		elif d.has("gear") and r.placed(kind) == 0:
			build.append({"label": d.name, "right": "Bait shop $%d" % DB.gear[StringName(d.gear)].price, "ok": false, "act": Callable()})
	var rows: Array = []
	if not ready.is_empty():
		rows.append({"head": "Put away"})
		rows.append_array(ready)
	rows.append({"head": "Build"})
	rows.append_array(build)
	return {"title": "Furniture", "notes": ["You have %d logs, %d sticks" % [HomeBase.have("logs", at), HomeBase.have("sticks", at)]], "rows": rows}


# ------------------------------------------------------------ for the HUD

## Nothing under way: the pack, journal and pause buttons work.
func idle() -> bool:
	return doing in [WALKING, SITTING] and _hush <= 0


func prompts() -> Array:
	match doing:
		WALKING:
			var out: Array = [["move", "Walk"]]
			if not _near.is_empty():
				out.append(["interact", _use_label(_near)])
				if _near.kind == "cot":
					out.append(["interact_hold", "Rest"])
			elif _by_door():
				out.append_array([["interact", "Outside"], ["drag_up", "Arrange", {"show": true}]])
			return out + Camp.bite_prompt()
		SITTING:
			return [["reel", "Pass time"]] + Camp.bite_prompt()
		PICKING:
			var out: Array = [["move", "Choose"]]
			if not _picked.is_empty():
				out.append_array([["accept", "Move"], ["interact", "Put away"]])
			return out + [["tackle", "Add"], ["cancel", "Done"]]
		CARRYING:
			var out: Array = [["move", "Slide"]]
			if not HomeRoom.is_wall(_held.kind):
				out.append(["drag_up", "Turn"])
			return out + [["accept", "Place"], ["cancel", "Back"]]
	return []


## Over the angler's head, in the HUD's units (Vector2.INF: the prompts go along the bottom).
func anchor() -> Vector2:
	if doing != WALKING:
		return Vector2.INF
	return _cam.unproject_position(_pos + Vector3(0, 1.95, 0)) * 480.0 / _vp.size.x
