class_name MapMenu
extends MenuBase
## The paper map, unfolded over the scene. It's a printed survey sheet of the whole
## pond from the start; the ground you've walked or boated past is painted in, in color
## (see ExploreMap and paper_map.gdshader). On painted-in ground you can stick pins
## (fish, bait, a spot, a snag, a camp, a note) and scribble in pencil.
##
## Pad: left stick moves the cursor (the sheet slides when you push the edge), right
## stick up / down zooms, Cross pins (or opens the pin under the cursor),
## hold Square to draw, hold Triangle to rub out, L3 finds you again, Circle or Create
## folds it away. Mouse: point, left click pins, hold right to draw, hold middle to rub
## out, wheel zooms, WASD slides the sheet, V finds you, Esc or M folds it.

const PAGE := Vector2(464, 258)
const VIEW := Rect2(10, 10, 444, 222)        # the part of the sheet the survey is drawn in
const ZOOM_MAX := 9.0                        # canvas units per tile, closest in
const CURSOR_SPEED := 150.0                  # canvas units a second at full stick
const EDGE := 18.0                           # push the cursor this close to the edge to slide
const PENCIL := Color(0.3, 0.29, 0.3, 0.9)
const PIN_COLORS := {
	&"fish": Color("b5473a"), &"bait": Color("8a5a3c"), &"spot": Color("3f6b3a"),
	&"snag": Color("4a4440"), &"camp": Color("c08a2e"), &"note": Color("3d5a80"),
}
## Button names on the prompt strip (glyph names, like GameInput's).
const PAD_KEYS := {"pin": "Cross", "pencil": "Square", "erase": "Triangle", "zoom": "R-Stick", "center": "L3", "close": "Circle"}
const KBM_KEYS := {"pin": "LMB", "pencil": "RMB", "erase": "MMB", "zoom": "Wheel", "center": "V", "close": "Esc"}

var explore: ExploreMap
var map: LakeMap
var map_data: MapData
var player: Player
## The lake's boat (your canoe, or the boatyard's): drawn on the sheet while you're away from it.
var boat: Boat
var spare: Callable   # -> your other boat at Turner (main._spare_boat)

var sheet: MapSheet
var center := Vector2.ZERO      # tile at the middle of the view
var zoom := 1.0                 # canvas units per tile
var cursor := Vector2.ZERO      # in view coordinates
var _ground: Control
var _ink: Control
var _mat: ShaderMaterial
var _card: Control
var _card_pin := -1             # pin being edited, -1 for a new one
var _card_pos := Vector2.ZERO   # tile the card's pin goes in
var _card_label: Label
var _note_edit: LineEdit
var _drawing := false
var _warn_t := 0.0
var _hover_pin := -1
var _explored_label: Label
var _mouse_mode := false


func _init() -> void:
	open_sound = "ui_map_open"
	close_sound = "ui_journal_close"


func title() -> String:
	return ""


func page_size() -> Vector2:
	return PAGE


func open() -> void:
	sheet = MapSheet.for_map(map, map_data)
	_card = null
	_card_pin = -1
	_drawing = false
	await super.open()


func build() -> void:
	var fit := fit_zoom()
	zoom = maxf(fit, minf(fit * 2.5, 3.0)) if zoom <= 0.0 else clampf(zoom, fit, ZOOM_MAX)
	center_on_player()
	cursor = VIEW.size * 0.5
	# the sheet: a slightly bigger, crumpled-edged paper behind the printed area
	Paper.panel(canvas, Rect2(Vector2.ZERO, PAGE), Paper.box(Paper.PAPER, Color("b9a57e"), 1, 1, true))
	_ground = Control.new()
	_ground.position = VIEW.position
	_ground.size = VIEW.size
	_ground.clip_contents = true
	_ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/paper_map.gdshader")
	_mat.set_shader_parameter("data_a", sheet.data_a)
	_mat.set_shader_parameter("data_b", sheet.data_b)
	_mat.set_shader_parameter("terrain", sheet.terrain)
	_mat.set_shader_parameter("explored", explore.texture)
	_mat.set_shader_parameter("map_tiles", sheet.tiles)
	_ground.material = _mat
	_ground.draw.connect(func(): _ground.draw_texture_rect(sheet.data_a, Rect2(Vector2.ZERO, _ground.size), false))
	canvas.add_child(_ground)
	_ink = Control.new()
	_ink.position = VIEW.position
	_ink.size = VIEW.size
	_ink.clip_contents = true
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink.draw.connect(_draw_ink)
	canvas.add_child(_ink)
	# neatline: the printed double border round the survey
	var frame := Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = PAGE
	frame.draw.connect(_draw_frame.bind(frame))
	canvas.add_child(frame)
	# title cartouche, top left
	var tl := Paper.text(canvas, VIEW.position + Vector2(8, 4), MapText.get_text("sheet_title"), 12, Paper.INK, true)
	tl.add_theme_color_override("font_outline_color", Paper.PAPER)
	tl.add_theme_constant_override("outline_size", 4)
	var st := Paper.text(canvas, VIEW.position + Vector2(9, 18), MapText.get_text("sheet_subtitle"), 7, Paper.INK_SOFT)
	st.add_theme_color_override("font_outline_color", Paper.PAPER)
	st.add_theme_constant_override("outline_size", 3)
	# how much is painted in: top right, like the title
	_explored_label = Paper.text(canvas, Vector2(VIEW.end.x - 158, VIEW.position.y + 4), "", 8, Paper.INK)
	_explored_label.size.x = 150
	_explored_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_explored_label.add_theme_color_override("font_outline_color", Paper.PAPER)
	_explored_label.add_theme_constant_override("outline_size", 3)
	# legend: what each pin means, bottom left
	_build_legend()
	# prompt strip along the bottom margin
	var keys := PAD_KEYS if GameInput.using_pad else KBM_KEYS
	var parts: PackedStringArray = []
	for k in ["pin", "pencil", "erase", "zoom", "center", "close"]:
		parts.append("%s %s" % [keys[k], MapText.get_text("prompt_" + k)])
	Paper.text(canvas, Vector2(12, VIEW.end.y + 5), "    ".join(parts), 7, Paper.INK_SOFT, false, PAGE.x - 24)
	_update_explored_label()
	_apply_view()


func _build_legend() -> void:
	var kinds := ExploreMap.PIN_KINDS
	var r := Rect2(VIEW.position + Vector2(6, VIEW.size.y - 8 - kinds.size() * 11 - 4), Vector2(96, kinds.size() * 11 + 6))
	Paper.panel(canvas, r, Paper.box(Color(Paper.PAPER, 0.92), Paper.INK_SOFT, 1, 1))
	for k: int in kinds.size():
		var kind: StringName = kinds[k]
		var icon := Control.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.position = r.position + Vector2(3, 3 + k * 11)
		icon.size = Vector2(12, 11)
		icon.draw.connect(func(): draw_pin(icon, kind, Vector2(6, 10), 0.75))
		canvas.add_child(icon)
		var l := Paper.text(canvas, r.position + Vector2(17, 1 + k * 11), MapText.get_text("pin_" + String(kind)), 7, Paper.INK)
		l.size.x = r.size.x - 19
		l.clip_text = true


func fit_zoom() -> float:
	if sheet == null:
		return 1.0
	return minf(VIEW.size.x / sheet.tiles.x, VIEW.size.y / sheet.tiles.y)


func center_on_player() -> void:
	if player:
		center = player.position / float(LakeMap.TILE)
	_clamp_center()


func _clamp_center() -> void:
	if sheet == null:
		return
	var half := VIEW.size * 0.5 / zoom
	var pad := half * 0.5   # let the sheet slide a little past the survey's edge
	for i in 2:
		var lo: float = half[i] - pad[i]
		var hi: float = sheet.tiles[i] - half[i] + pad[i]
		center[i] = sheet.tiles[i] * 0.5 if lo > hi else clampf(center[i], lo, hi)


## View coordinates <-> tiles.
func to_view(t: Vector2) -> Vector2:
	return (t - center) * zoom + VIEW.size * 0.5


func to_tile(v: Vector2) -> Vector2:
	return (v - VIEW.size * 0.5) / zoom + center


func _apply_view() -> void:
	if _mat == null:
		return
	var span := VIEW.size / zoom
	_mat.set_shader_parameter("view_tl", center - span * 0.5)
	_mat.set_shader_parameter("view_span", span)
	var screen_scale := get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 3.0
	_mat.set_shader_parameter("px_per_tile", zoom * screen_scale)
	_ground.queue_redraw()
	_ink.queue_redraw()


func zoom_by(factor: float, about: Vector2) -> void:
	var before := to_tile(about)
	zoom = clampf(zoom * factor, fit_zoom(), ZOOM_MAX)
	center += before - to_tile(about)
	_clamp_center()
	_apply_view()


func _update_explored_label() -> void:
	if _explored_label:
		var s := MapText.get_text("explored")
		_explored_label.text = s % int(round(explore.explored_fraction() * 100.0)) if s.contains("%d") else s


# ------------------------------------------------------------ input

func _process(dt: float) -> void:
	if not visible or _ground == null:
		return
	_warn_t = maxf(0.0, _warn_t - dt)
	if _card:
		_ink.queue_redraw()
		return
	# cursor: stick / WASD (the mouse sets it directly, in _input)
	var mv := GameInput.raw_move_vector()
	if mv.length() > 0.15:
		_mouse_mode = false
		cursor += mv * CURSOR_SPEED * dt * (0.6 if _drawing else 1.0)
		# pushing past the edge slides the sheet under the cursor
		var slide := Vector2.ZERO
		for i in 2:
			if cursor[i] < EDGE:
				slide[i] = cursor[i] - EDGE
			elif cursor[i] > VIEW.size[i] - EDGE:
				slide[i] = cursor[i] - (VIEW.size[i] - EDGE)
		cursor = cursor.clamp(Vector2(EDGE, EDGE) * 0.5, VIEW.size - Vector2(EDGE, EDGE) * 0.5)
		if slide != Vector2.ZERO:
			center += slide / EDGE * CURSOR_SPEED * dt / zoom
			_clamp_center()
			_apply_view()
	# zoom: right stick up / down (Q / E on the keyboard)
	var rs := GameInput.right_stick()
	if absf(rs.y) > 0.3:
		zoom_by(pow(1.8, -rs.y * dt * 2.0), cursor)
	if GameInput.using_pad:
		pass
	elif Input.is_action_pressed("drag_up"):
		zoom_by(pow(1.8, dt * 2.0), cursor)
	elif Input.is_action_pressed("drag_down"):
		zoom_by(pow(1.8, -dt * 2.0), cursor)
	if Input.is_action_just_pressed("map_center"):
		center_on_player()
		if player:
			cursor = to_view(player.position / float(LakeMap.TILE)).clamp(Vector2.ZERO, VIEW.size)
		_apply_view()
	var at := to_tile(cursor)
	# pencil (Square / F / right mouse) and rubber (Triangle / Tab / middle mouse)
	var pencil := Input.is_action_pressed("interact") or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var rubber := Input.is_action_pressed("tackle") or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if pencil and not rubber:
		if not _drawing:
			_drawing = true
			if not explore.begin_stroke(at):
				_warn()
		else:
			explore.extend_stroke(at, 1.2 / zoom)
	elif _drawing:
		_drawing = false
		explore.end_stroke()
	if rubber:
		explore.erase_at(at, 5.0 / zoom)
	if Input.is_action_just_pressed("confirm"):
		_primary(at)
	if Input.is_action_just_pressed("map"):
		close()
		return
	_hover_pin = explore.pin_at(at, 6.0 / zoom)
	_ink.queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or _ground == null:
		return
	if event is InputEventMouseMotion and _card == null:
		var local: Vector2 = _ground.get_global_transform_with_canvas().affine_inverse() * event.position
		if Rect2(Vector2.ZERO, VIEW.size).has_point(local):
			cursor = local
			_mouse_mode = true
	elif event is InputEventMouseButton and event.pressed and _card == null:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.2, cursor)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.0 / 1.2, cursor)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _card and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_close_card()
		return
	super._unhandled_input(event)


## Cross / left click: open the pin under the cursor, or start a new one here.
func _primary(at: Vector2) -> void:
	var i := explore.pin_at(at, 6.0 / zoom)
	if i >= 0:
		_open_card(i, Vector2(explore.pins[i].pos))
	elif explore.can_mark(at):
		_open_card(-1, at)
	else:
		_warn()


func _warn() -> void:
	_warn_t = 1.6
	Sfx.play("ui_deny_01", 0.35)


func close() -> void:
	if _drawing:
		_drawing = false
		explore.end_stroke()
	_card = null
	explore.save_state()
	super.close()


# ------------------------------------------------------------ the pin card

## A little card by the cursor: the six kinds of pin, a line for a note and, for a pin
## that's already in, a way to pull it out.
func _open_card(pin: int, pos: Vector2) -> void:
	_card_pin = pin
	_card_pos = pos
	_card = Control.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_card)
	var kinds := ExploreMap.PIN_KINDS
	var w := 6.0 + kinds.size() * 24.0 + (24.0 if pin >= 0 else 0.0)
	var h := 64.0
	var anchor := VIEW.position + to_view(pos)
	var r := Rect2(anchor + Vector2(10, -h * 0.5), Vector2(w, h))
	if r.end.x > PAGE.x - 6:
		r.position.x = anchor.x - 10 - w
	r.position.y = clampf(r.position.y, 6, PAGE.y - h - 6)
	var bg := Paper.panel(_card, r, Paper.box(Paper.PAPER_HI, Color("b9ab8a"), 1, 2, true))
	bg.rotation = -0.01
	_card_label = Paper.text(_card, r.position + Vector2(6, 2), "", 8, Paper.INK, true)
	var normal := Paper.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 1, 2)
	var focus := Paper.box(Color(0.88, 0.66, 0.23, 0.28), Paper.GOLD, 1, 2)
	var first: Button = null
	var current: StringName = explore.pins[pin].kind if pin >= 0 else &""
	for k: int in kinds.size():
		var kind: StringName = kinds[k]
		var b := Paper.button(_card, Rect2(r.position + Vector2(5 + k * 24, 14), Vector2(22, 22)), normal, focus)
		var icon := Control.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.size = Vector2(22, 22)
		icon.draw.connect(func(): draw_pin(icon, kind, Vector2(11, 17), 1.0))
		b.add_child(icon)
		b.focus_entered.connect(func(): _card_label.text = MapText.get_text("pin_" + String(kind)))
		b.pressed.connect(_choose_kind.bind(kind))
		if first == null or kind == current:
			first = b
	if pin >= 0:
		var rm := Paper.button(_card, Rect2(r.position + Vector2(5 + kinds.size() * 24, 14), Vector2(22, 22)), normal, focus)
		var x := Control.new()
		x.mouse_filter = Control.MOUSE_FILTER_IGNORE
		x.size = Vector2(22, 22)
		x.draw.connect(func():
			x.draw_line(Vector2(6, 6), Vector2(16, 16), Paper.RED, 2.0, true)
			x.draw_line(Vector2(16, 6), Vector2(6, 16), Paper.RED, 2.0, true))
		rm.add_child(x)
		rm.focus_entered.connect(func(): _card_label.text = MapText.get_text("pin_remove"))
		rm.pressed.connect(func():
			explore.remove_pin(_card_pin)
			Sfx.play("ui_back_01", 0.35)
			_close_card())
	# the note: typed on the keyboard; it's written on the map beside the pin
	_note_edit = LineEdit.new()
	_note_edit.position = r.position + Vector2(5, 40)
	_note_edit.size = Vector2(w - 10, 16)
	_note_edit.custom_minimum_size = _note_edit.size
	_note_edit.max_length = 60
	_note_edit.placeholder_text = MapText.get_text("note_hint")
	_note_edit.text = String(explore.pins[pin].note) if pin >= 0 else ""
	_note_edit.add_theme_font_override("font", UiTheme.body_font())
	_note_edit.add_theme_font_size_override("font_size", 8)
	_note_edit.add_theme_color_override("font_color", Paper.INK)
	_note_edit.add_theme_color_override("font_placeholder_color", Paper.INK_SOFT)
	_note_edit.add_theme_color_override("caret_color", Paper.INK)
	var ln := Paper.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0)
	ln.border_color = Paper.RULE * Color(1, 1, 1, 2.0)
	ln.border_width_bottom = 1
	ln.content_margin_left = 2
	_note_edit.add_theme_stylebox_override("normal", ln)
	var lnf := ln.duplicate() as StyleBoxFlat
	lnf.bg_color = Color(0.88, 0.66, 0.23, 0.18)
	_note_edit.add_theme_stylebox_override("focus", lnf)
	_note_edit.text_submitted.connect(func(_t): _close_card())
	_card.add_child(_note_edit)
	# the note line's height comes from the font: size the card to fit it
	var nh := _note_edit.get_combined_minimum_size().y
	_note_edit.size.y = nh
	bg.size.y = 40.0 + nh + 3.0
	var over := r.position.y + bg.size.y - (PAGE.y - 6.0)
	if over > 0.0:
		_card.position.y -= over
	first.grab_focus()


func _choose_kind(kind: StringName) -> void:
	if _card_pin < 0:
		_card_pin = explore.add_pin(kind, _card_pos, _note_edit.text if _note_edit else "")
	else:
		explore.set_pin_kind(_card_pin, kind)
	Sfx.play("ui_map_pin_01", 0.5)
	_close_card()


func _close_card() -> void:
	if _card == null:
		return
	if _card_pin >= 0 and _note_edit and _card_pin < explore.pins.size():
		explore.set_pin_note(_card_pin, _note_edit.text)
	_card.queue_free()
	_card = null
	_note_edit = null
	_card_pin = -1
	# the button that closed the card shouldn't also drop a pin
	set_process(false)
	await get_tree().process_frame
	set_process(true)


# ------------------------------------------------------------ drawing

func _draw_frame(c: Control) -> void:
	var r := VIEW.grow(1.5)
	c.draw_rect(r, Paper.INK, false, 1.0)
	c.draw_rect(VIEW.grow(4.0), Paper.INK_SOFT, false, 0.5)
	# folds: the sheet was folded in three across and in half down
	for i: int in [1, 2]:
		var x := PAGE.x * i / 3.0
		c.draw_line(Vector2(x, 0), Vector2(x, PAGE.y), Color(0, 0, 0, 0.07), 1.0)
		c.draw_line(Vector2(x + 1, 0), Vector2(x + 1, PAGE.y), Color(1, 1, 1, 0.12), 1.0)
	c.draw_line(Vector2(0, PAGE.y * 0.5), Vector2(PAGE.x, PAGE.y * 0.5), Color(0, 0, 0, 0.06), 1.0)
	c.draw_line(Vector2(0, PAGE.y * 0.5 + 1), Vector2(PAGE.x, PAGE.y * 0.5 + 1), Color(1, 1, 1, 0.1), 1.0)
	# north arrow, bottom right of the survey
	var n := VIEW.end - Vector2(16, 22)
	c.draw_colored_polygon(PackedVector2Array([n + Vector2(0, -10), n + Vector2(4, 4), n + Vector2(0, 1)]), Paper.INK)
	c.draw_polyline(PackedVector2Array([n + Vector2(0, -10), n + Vector2(-4, 4), n + Vector2(0, 1)]), Paper.INK, 1.0, true)
	c.draw_arc(n + Vector2(0, -2), 8.0, 0.0, TAU, 24, Paper.INK_SOFT, 0.6, true)


func _draw_ink() -> void:
	var c := _ink
	# pencil
	for s in explore.strokes:
		if s.size() < 2:
			continue
		var pts := PackedVector2Array()
		for p in s:
			pts.append(to_view(p))
		c.draw_polyline(pts, PENCIL, clampf(zoom * 0.35, 0.8, 1.6), true)
	# pins (the hovered one on top, with its note written beside it)
	for i in explore.pins.size():
		if i != _hover_pin:
			draw_pin(c, explore.pins[i].kind, to_view(explore.pins[i].pos), 0.85)
	if _hover_pin >= 0 and _hover_pin < explore.pins.size():
		var p: Dictionary = explore.pins[_hover_pin]
		var at := to_view(p.pos)
		draw_pin(c, p.kind, at, 1.1)
		var note := String(p.note)
		if note != "":
			var f := UiTheme.body_font()
			var w := f.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			var tp := at + Vector2(9, 3)
			if tp.x + w > VIEW.size.x - 4:
				tp.x = at.x - 9 - w
			c.draw_string_outline(f, tp, note, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Paper.PAPER)
			c.draw_string(f, tp, note, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Paper.INK)
	# where a new story sends you first: ringed, with its name written out
	if Story.active() and Story.goal_open("bait_shop"):
		for p in explore.pins:
			if String(p.note) == Story.SHOP_PIN:
				var at := to_view(p.pos)
				c.draw_arc(at + Vector2(0, -4), 11.0, 0.0, TAU, 28, Color(Paper.RED, 0.85), 1.2, true)
				c.draw_string_outline(UiTheme.body_font(), at + Vector2(14, 0), Story.SHOP_PIN, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Paper.PAPER)
				c.draw_string(UiTheme.body_font(), at + Vector2(14, 0), Story.SHOP_PIN, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Paper.INK)
	# your boat, when it's somewhere you aren't
	var hidden := Story.active() and GameState.at_home() and boat and boat.kind == &"canoe" and not Story.flag("canoe_found")   # (nobody's told you about it yet)
	if boat and player and not hidden and boat.position.x > -1000.0 and not player.in_boat and not boat.carried:
		draw_boat(c, to_view(boat.position / float(LakeMap.TILE)), boat.heading,
				boat.display_name, VIEW.size.x)
	var sp: Dictionary = spare.call() if spare.is_valid() and player else {}
	if not sp.is_empty():   # (Turner can have your canoe and your own boat)
		draw_boat(c, to_view(sp.pos / float(LakeMap.TILE)), sp.heading, Boat.KINDS[sp.kind].name, VIEW.size.x)
	# your truck: where it's parked on this lake, or which lake you left it at
	if Story.truck_runs() and player:
		if Story.truck_here():
			if not player.driving:
				draw_truck(c, to_view(Story.truck_spot()), -Story.truck_yaw(), VIEW.size.x)
		elif DB.maps.has(Story.truck_at):
			var f := UiTheme.body_font()
			var note := "Truck: %s" % DB.maps[Story.truck_at].display_name
			var tp := Vector2(8, VIEW.size.y - 8)
			c.draw_string_outline(f, tp, note, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Paper.PAPER)
			c.draw_string(f, tp, note, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Paper.INK)
	# you are here
	if player:
		var me := to_view(player.position / float(LakeMap.TILE))
		var dir: Vector2 = player.facing if player.facing != Vector2.ZERO else Vector2.UP
		dir = dir.normalized()
		var side := dir.orthogonal()
		c.draw_circle(me, 4.5, Color(Paper.RED, 0.18))
		c.draw_colored_polygon(PackedVector2Array([me + dir * 5.0, me - dir * 3.0 + side * 3.2, me - dir * 1.5, me - dir * 3.0 - side * 3.2]), Paper.RED)
	# cursor: a pencil-drawn ring with a dot, red when you can't mark there
	if _card == null:
		var at := to_tile(cursor)
		var ok := explore.can_mark(at)
		var col := Paper.INK if ok else Color(Paper.RED, 0.8)
		var rad := 5.0 if not _drawing else 2.5
		c.draw_arc(cursor, rad, 0.0, TAU, 20, col, 1.0, true)
		c.draw_circle(cursor, 0.9, col)
		if _warn_t > 0.0:
			var f := UiTheme.body_font()
			var s := MapText.get_text("not_explored")
			var tp := cursor + Vector2(8, -6)
			var a := clampf(_warn_t / 0.4, 0.0, 1.0)
			c.draw_string_outline(f, tp, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Color(Paper.PAPER, a))
			c.draw_string(f, tp, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(Paper.RED, a))


## The boat, drawn in ink: a little hull pointing the way it lies, ringed, and its name
## beside it (kept on the sheet, `width` wide).
static func draw_boat(c: CanvasItem, at: Vector2, heading: float, label: String, width: float) -> void:
	var dir := Vector2.from_angle(heading)
	var side := dir.orthogonal()
	var hull := PackedVector2Array()
	for k: int in 9:   # pointed bow, rounded stern
		var t := -1.0 + k * 0.25
		hull.append(at + dir * t * 5.0 + side * sqrt(maxf(0.0, 1.0 - t * t)) * 2.0)
	for k: int in 9:
		var t := 1.0 - k * 0.25
		hull.append(at + dir * t * 5.0 - side * sqrt(maxf(0.0, 1.0 - t * t)) * 2.0)
	c.draw_circle(at, 7.5, Color(PIN_COLORS[&"note"], 0.16))
	c.draw_arc(at, 7.5, 0.0, TAU, 24, Color(PIN_COLORS[&"note"], 0.7), 0.8, true)
	c.draw_colored_polygon(hull, Color("8a5a3c"))
	hull.append(hull[0])
	c.draw_polyline(hull, Paper.INK, 0.8, true)
	var f := UiTheme.body_font()
	var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
	var tp := at + Vector2(10, 3)
	if tp.x + w > width - 4:
		tp.x = at.x - 10 - w
	c.draw_string_outline(f, tp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, 3, Paper.PAPER)
	c.draw_string(f, tp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Paper.INK)


## The truck, drawn in ink from above: blue cab and bed pointing the way it's parked,
## ringed like the boat, "Truck" beside it.
static func draw_truck(c: CanvasItem, at: Vector2, heading: float, width: float) -> void:
	var dir := Vector2.from_angle(heading)
	var side := dir.orthogonal()
	var box := func(a: float, b: float, w: float) -> PackedVector2Array:
		return PackedVector2Array([at + dir * a + side * w, at + dir * b + side * w, at + dir * b - side * w, at + dir * a - side * w])
	c.draw_circle(at, 7.5, Color(PIN_COLORS[&"note"], 0.16))
	c.draw_arc(at, 7.5, 0.0, TAU, 24, Color(PIN_COLORS[&"note"], 0.7), 0.8, true)
	var body: PackedVector2Array = box.call(-5.0, 5.0, 2.4)
	c.draw_colored_polygon(body, Color("2f55a4"))
	c.draw_colored_polygon(box.call(0.2, 2.4, 2.0), Color("1d3566"))   # the cab roof
	body.append(body[0])
	c.draw_polyline(body, Paper.INK, 0.8, true)
	var f := UiTheme.body_font()
	var label := "Truck"
	var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
	var tp := at + Vector2(10, 3)
	if tp.x + w > width - 4:
		tp.x = at.x - 10 - w
	c.draw_string_outline(f, tp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, 3, Paper.PAPER)
	c.draw_string(f, tp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Paper.INK)


## A map tack: a little shadow, the needle, and a colored head stamped with what it marks.
static func draw_pin(c: CanvasItem, kind: StringName, at: Vector2, s: float) -> void:
	var col: Color = PIN_COLORS.get(kind, Paper.INK)
	var head := at + Vector2(0, -6) * s
	c.draw_line(at, head, Color(0.3, 0.3, 0.32), 1.0 * s, true)
	c.draw_circle(at + Vector2(1.5, 0.5) * s, 1.2 * s, Color(0, 0, 0, 0.25))
	c.draw_circle(head + Vector2(0.8, 1.0) * s, 5.0 * s, Color(0, 0, 0, 0.22))
	c.draw_circle(head, 5.0 * s, col)
	c.draw_arc(head, 5.0 * s, 0.0, TAU, 20, col.darkened(0.35), 0.8, true)
	var g := Paper.PAPER_HI
	var u := 1.0 * s
	match kind:
		&"fish":
			var body := PackedVector2Array()
			for k: int in 12:
				var a := TAU * k / 12.0
				body.append(head + Vector2(cos(a) * 2.6, sin(a) * 1.4) * u + Vector2(-0.6, 0) * u)
			c.draw_colored_polygon(body, g)
			c.draw_colored_polygon(PackedVector2Array([head + Vector2(1.6, 0) * u, head + Vector2(3.4, -1.6) * u, head + Vector2(3.4, 1.6) * u]), g)
		&"bait":
			var pts := PackedVector2Array()
			for k: int in 9:
				var x := -3.0 + k * 0.75
				pts.append(head + Vector2(x, sin(x * 2.0) * 1.1) * u)
			c.draw_polyline(pts, g, 1.1 * s, true)
		&"spot":
			var star := PackedVector2Array()
			for k: int in 10:
				var a := -PI / 2.0 + TAU * k / 10.0
				var rr := 3.2 if k % 2 == 0 else 1.3
				star.append(head + Vector2(cos(a), sin(a)) * rr * u)
			c.draw_colored_polygon(star, g)
		&"snag":
			c.draw_arc(head + Vector2(0, 0.6) * u, 1.6 * u, 0.0, PI, 10, g, 1.0 * s, true)
			c.draw_line(head + Vector2(1.6, 0.6) * u, head + Vector2(1.6, -2.8) * u, g, 1.0 * s, true)
			c.draw_line(head + Vector2(-1.6, 0.6) * u, head + Vector2(-2.4, -0.4) * u, g, 1.0 * s, true)
		&"camp":
			c.draw_colored_polygon(PackedVector2Array([head + Vector2(0, -2.8) * u, head + Vector2(3, 2.2) * u, head + Vector2(-3, 2.2) * u]), g)
			c.draw_line(head + Vector2(0, -0.4) * u, head + Vector2(0, 2.2) * u, col, 0.9 * s, true)
		_:
			for k: int in 3:
				var y := (-1.5 + k * 1.5) * u
				c.draw_line(head + Vector2(-2.4 * u, y), head + Vector2((2.4 - k * 0.8) * u, y), g, 0.9 * s, true)
