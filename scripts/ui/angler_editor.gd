class_name AnglerEditor
extends Control
## Create an Angler: a ruled card of choices on the left (body, build, skin, hair,
## facial hair, hat, shirt, vest, bottoms) and the angler turning on the right.
##
## Pad: Up / Down picks a row, Left / Right changes it, Square changes its colour,
## Triangle rolls a random angler, the right stick turns the angler, R3
## zooms between the face and the whole angler, Circle saves and goes back.
## Keyboard and mouse: arrows, Enter, F (colour), Tab (random), Q / E (turn), C (zoom),
## Esc; click a row to step it, click its swatch for the next colour, drag the angler
## to turn it, scroll over it to zoom.
##
## Opened from the main menu (TitleScreen), the pause menu, and in the middle of a new
## story's opening, where there's no backing out of it (`must`). Saves with AnglerLook.save() and tells
## every angler in the game to restyle; emits `closed` when it's done.

signal closed

const CARD := Rect2(12, 8, 200, 240)
const RULE0 := 18.0
const STEP := Paper.STEP
const PREVIEW := Rect2(214, 0, 266, 252)
## Rows that zoom the camera in on the face.
const FACE_ROWS := ["skin", "eyes", "hair", "beard", "hat"]
const TURN_SPEED := 2.4          # radians a second with L1 / R1 or the stick

var must := false                # a new story: only Done closes it
var look := {}
var _start := {}                 # the look when the editor opened (Cancel goes back to it)
var _card: Control
var _rows: Array = []            # {key, button, value: Label, swatch: ColorRect}
var _preview: TextureRect
var _vp: SubViewport
var _cam: Camera3D
var _angler: Node3D
var _turntable: Node3D
var _yaw := 0.0
var _zoom := 0.0                 # 0 = whole angler, 1 = face (eased toward _zoom_goal)
var _zoom_override := -1.0       # R3 / the wheel picks a framing until the row changes
var _dragging := false
var _leaving := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()
	look = AnglerLook.current()
	_start = look.duplicate()
	var dim := ColorRect.new()
	dim.color = Color(0.06, 0.07, 0.06, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_build_preview()
	_build_card()
	GameInput.device_changed.connect(func(_p): queue_redraw())
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)


# ------------------------------------------------------------ the angler

func _build_preview() -> void:
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# lit like the lake on a clear day (iso_world.gd): a warm sun over cool sky light, so
	# the colours picked here are the ones seen in play
	env.environment.ambient_light_color = Color(0.5, 0.62, 0.8)
	env.environment.ambient_light_energy = 0.5
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.adjustment_enabled = true
	env.environment.adjustment_saturation = 1.15
	env.environment.adjustment_contrast = 1.06
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 28, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.95, 0.86)
	_vp.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_energy = 0.28
	rim.light_color = Color(0.85, 0.9, 1.0)
	_vp.add_child(rim)
	_turntable = Node3D.new()
	_vp.add_child(_turntable)
	# a soft shadow to stand on
	var disc := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.2
	dm.bottom_radius = 0.2
	dm.height = 0.002
	disc.mesh = dm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.05, 0.05, 0.04, 0.35)
	disc.material_override = mat
	disc.scale = Vector3(1.0, 1.0, 0.75)
	_turntable.add_child(disc)
	_angler = load("res://scripts/iso/angler.gd").new()
	_turntable.add_child(_angler)
	_angler.restyle(look)
	_angler.play("idle", 0.0)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_cam.cull_mask = 0xFFFFF
	_vp.add_child(_cam)
	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE    # (before the texture, or it sizes the rect to it)
	_preview.stretch_mode = TextureRect.STRETCH_SCALE
	_preview.texture = _vp.get_texture()
	_preview.position = PREVIEW.position
	_preview.size = PREVIEW.size
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_preview.mouse_filter = Control.MOUSE_FILTER_STOP
	_preview.gui_input.connect(_preview_input)
	add_child(_preview)
	_fit_viewport()
	_frame(true)


## Renders the angler at the window's real resolution (the UI is drawn at 480 x 270
## and scaled up), so it stays crisp.
func _fit_viewport() -> void:
	var k := get_viewport().get_final_transform().get_scale()
	var want := Vector2i(maxi(1, roundi(PREVIEW.size.x * k.x)), maxi(1, roundi(PREVIEW.size.y * k.y)))
	if _vp.size != want:
		_vp.size = want
	_preview.size = PREVIEW.size


func _frame(snap := false) -> void:
	var goal := _zoom_override
	if goal < 0.0:
		var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
		goal = 1.0 if f and f.has_meta("row") and f.get_meta("row") in FACE_ROWS else 0.0
	_zoom = goal if snap else lerpf(_zoom, goal, 0.15)
	var h: float = 0.78    # Angler.HEIGHT
	var target := Vector3(0, lerpf(0.40, 0.66, _zoom) * h / 0.78, 0)
	var dist := lerpf(1.75, 0.80, _zoom)
	var lift := lerpf(0.20, 0.05, _zoom)
	_cam.look_at_from_position(target + Vector3(0, lift, dist), target)


func _process(dt: float) -> void:
	if _leaving:
		return
	_fit_viewport()
	var turn := 0.0 if GameInput.using_pad else Input.get_axis("drag_down", "drag_up")
	var rs: Vector2 = GameInput.right_stick() if GameInput.has_method("right_stick") else Vector2.ZERO
	if absf(rs.x) > 0.25:
		turn += rs.x
	_yaw += turn * TURN_SPEED * dt
	_turntable.rotation.y = _yaw
	_frame()


func _preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_override = 1.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_override = 0.0
	elif event is InputEventMouseMotion and _dragging:
		_yaw += (event as InputEventMouseMotion).relative.x * 0.03


# ------------------------------------------------------------ the card

func _page() -> Rect2:
	return Rect2(0, RULE0 - Paper.LINE0 - STEP, CARD.size.x, CARD.size.y)


func _build_card() -> void:
	_card = Control.new()
	_card.position = CARD.position
	_card.pivot_offset = CARD.size * 0.5
	_card.rotation = -0.012
	add_child(_card)
	var n := AnglerLook.ROWS.size() + 1
	_card.size = Vector2(CARD.size.x, RULE0 + n * STEP + 12.0)
	var r := Rect2(Vector2.ZERO, _card.size)
	Paper.panel(_card, r, Paper.box(Paper.PAGE, Color("b9ad8f"), 1, 2, true))
	Paper.ruled(_card, r, RULE0, STEP)
	for tp in [Vector2(-8, -5), Vector2(r.size.x - 16, -5)]:
		var tape := ColorRect.new()
		tape.color = Color(0.95, 0.9, 0.7, 0.75)
		tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tape.position = tp
		tape.size = Vector2(24, 9)
		tape.rotation = 0.35 if tp.x < 0 else -0.35
		_card.add_child(tape)
	Paper.on_line(_card, _page(), 0, 24, "Create an Angler", 13, Paper.INK, true)
	var buttons: Array = []
	for i in AnglerLook.ROWS.size():
		var row: Dictionary = AnglerLook.ROWS[i]
		var b := Paper.journal_button(_card, _page(), i + 1, 22, CARD.size.x - 28, row.label)
		b.set_meta("row", row.key)
		var v := Paper.text(b, Vector2.ZERO, "", 8, Paper.INK_SOFT)
		var sw := ColorRect.new()
		sw.size = Vector2(9, 7)
		sw.position = Vector2(b.size.x - 12, 5)
		sw.mouse_filter = Control.MOUSE_FILTER_STOP
		sw.visible = row.has("color")
		var edge := ReferenceRect.new()
		edge.border_color = Paper.INK
		edge.border_width = 1.0
		edge.editor_only = false
		edge.set_anchors_preset(Control.PRESET_FULL_RECT)
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sw.add_child(edge)
		b.add_child(sw)
		var key: String = row.key
		b.pressed.connect(func(): _change(key, 1))
		b.focus_entered.connect(func():
			_zoom_override = -1.0
			queue_redraw())
		sw.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				b.grab_focus()
				_recolor(key, 1)
				accept_event())
		_rows.append({"key": key, "button": b, "value": v, "swatch": sw})
		buttons.append(b)
	var done := Paper.journal_button(_card, _page(), AnglerLook.ROWS.size() + 1, 22, 70, "Done")
	done.pressed.connect(func(): _close(true))
	done.focus_entered.connect(func(): queue_redraw())
	var cancel := Paper.journal_button(_card, _page(), AnglerLook.ROWS.size() + 1, 100, 70, "Cancel")
	cancel.pressed.connect(func(): _close(false))
	cancel.focus_entered.connect(func(): queue_redraw())
	cancel.visible = not must
	buttons.append(done)
	_link(buttons, cancel)
	_refresh()
	_grab.call_deferred(buttons[0])


func _grab(b: Button) -> void:
	if is_instance_valid(b) and b.is_inside_tree():
		b.grab_focus()


## Up / down through the rows, wrapping; Done and Cancel sit side by side at the end.
func _link(buttons: Array, cancel: Button) -> void:
	var n := buttons.size()
	for i in n:
		var b: Button = buttons[i]
		var up: Button = buttons[(i - 1 + n) % n]
		var dn: Button = buttons[(i + 1) % n]
		b.focus_neighbor_top = b.get_path_to(up)
		b.focus_neighbor_bottom = b.get_path_to(dn)
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()
		b.focus_previous = b.get_path_to(up)
		b.focus_next = b.get_path_to(dn)
	var done: Button = buttons[n - 1]
	if must:
		return
	done.focus_neighbor_right = done.get_path_to(cancel)
	cancel.focus_neighbor_left = cancel.get_path_to(done)
	cancel.focus_neighbor_right = cancel.get_path()
	cancel.focus_neighbor_top = cancel.get_path_to(buttons[n - 2])
	cancel.focus_neighbor_bottom = cancel.get_path_to(buttons[0])
	cancel.focus_previous = cancel.get_path_to(done)
	cancel.focus_next = cancel.get_path_to(buttons[0])


func _refresh() -> void:
	for r in _rows:
		var row := AnglerLook.row(r.key)
		var label := ""
		for o in row.options:
			if o[0] == look[r.key]:
				label = o[1]
		var v: Label = r.value
		v.text = "<  %s  >" % label
		var right: float = (r.button as Button).size.x - (16.0 if row.has("color") else 4.0)
		v.position = Vector2(right - v.get_minimum_size().x, 3)
		var sw: ColorRect = r.swatch
		if row.has("color"):
			# (no colour to pick with nothing worn: the swatch hides, except hair, whose
			# colour also dyes the beard)
			var has: bool = look[r.key] != "" or row.color == "hair_color"
			sw.visible = has
			sw.color = AnglerLook.color_of(row.color, look) if row.color == "hair_color" else _shown(row.color)
	_angler.restyle(look)


## A swatch colour that reads like the cloth: the tint over the light neutral paint.
func _shown(color_key: String) -> Color:
	return AnglerLook.color_of(color_key, look) * Color(0.9, 0.9, 0.88)


func _change(key: String, dir: int) -> void:
	look = AnglerLook.step(look, key, dir)
	Sfx.play("ui_move_01", 0.25)
	_refresh()


func _recolor(key: String, dir: int) -> void:
	var row := AnglerLook.row(key)
	if not row.has("color"):
		return
	if look[key] == "" and row.color != "hair_color":
		return
	look = AnglerLook.step(look, row.color, dir)
	Sfx.play("ui_move_01", 0.25)
	_refresh()


func _randomize() -> void:
	look = AnglerLook.random(_rng)
	Sfx.play("ui_select_01", 0.35)
	_refresh()


func _close(keep: bool) -> void:
	if _leaving:
		return
	_leaving = true
	Sfx.play("ui_select_01" if keep else "ui_back_01", 0.4)
	if keep:
		AnglerLook.save(look)
	get_tree().call_group("angler", "restyle")
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func():
		closed.emit()
		queue_free())


func _focused_row() -> String:
	var f := get_viewport().gui_get_focus_owner()
	return String(f.get_meta("row")) if f and f.has_meta("row") else ""


func _input(event: InputEvent) -> void:
	if _leaving or not is_visible_in_tree():
		return
	var key := _focused_row()
	var handled := true
	var dir := 0 if event.is_echo() else GameInput.nav_dir(event).x
	if key != "" and dir != 0:
		_change(key, dir)
	elif key != "" and GameInput.is_stick_x(event):
		pass   # (handled: or the GUI would move focus with it)
	elif event.is_action_pressed("interact"):
		if key != "":
			_recolor(key, 1)
	elif event.is_action_pressed("tackle"):
		_randomize()
	elif event.is_action_pressed("cycle_look") or event.is_action_pressed("horn"):   # (R3)
		_zoom_override = 0.0 if _zoom > 0.5 else 1.0
	elif event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
		if not must:
			_close(true)
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _draw() -> void:
	if _leaving:
		return
	var pad: bool = GameInput.using_pad
	var pairs := [["cancel", "Done"], ["interact", "Color"], ["tackle", "Random"],
		["R-Stick" if pad else "Q / E", "Turn"], ["R3" if pad else "C", "Zoom"]]
	if must:
		pairs.remove_at(0)
	Gauges.prompt_row(self, Vector2(CARD.position.x + 4, 258), pairs)
