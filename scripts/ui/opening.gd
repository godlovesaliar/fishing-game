class_name Opening
extends Control
## The story's opening (a new game in story mode). Short and skippable, no voices:
##  1. Kitchen table, night: a blank envelope opens on a handwritten note and a $20 bill.
##  2. The Default Times: one front page per beat of what happened to the North End.
##  3. City Hall deeds counter: the deed for Plot #13426 is stamped; $13.00 paid,
##     $7.00 change. The clerk's line.
##     (then main.gd puts up Create an Angler, and calls resume() when it's done)
##  4. Arrival: the black lifts off the pond (main.gd flies the camera over it) and the
##     title card comes up.
## Every word the player reads is Booker's (Story.LINES), apart from short labels.
## Cross moves on, Circle / Esc skips the scenes (never Create an Angler).

signal make_angler   # the scenes are done; waits for resume()
signal arrive     # the scenes are done; the world is about to show
signal finished

const HOLD := [8.5, 2.6, 7.5, 5.0]   # seconds each part stays up before moving on
const PAGE_HOLD := 2.6               # each newspaper
const SCREEN := Vector2(480, 270)
const BACKDROP := Color(0.27, 0.33, 0.31)   # behind the angler while they're being made

var part := -1
var _t := 0.0
var _page := 0
var _bg: ColorRect
var _layer: Control                  # this part's pieces
var _table: Control
var _envelope: Control
var _note: Control
var _bill: Control
var _stamp: Control
var _receipt: Control
var _caption: Label
var _title: Label
var _prompts: Control
var _done := false
var _waiting := false                # the angler's being made
var _made := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size = SCREEN
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bg = ColorRect.new()
	_bg.color = Color(0.02, 0.02, 0.03)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.size = SCREEN
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_layer = Control.new()
	_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.size = SCREEN
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	_prompts = Control.new()
	_prompts.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prompts.size = SCREEN
	_prompts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompts.draw.connect(func():
		var pairs := [["confirm", "next"], ["cancel", "skip"]]
		var w := Gauges.prompt_row_width(pairs)
		Gauges.prompt_row(_prompts, Vector2(470.0 - w, 262.0), pairs, 0.7))
	add_child(_prompts)


func play() -> void:
	_go(0)


func _go(p: int) -> void:
	part = p
	_t = 0.0
	_page = 0
	for ch in _layer.get_children():
		ch.queue_free()
	_table = null
	if p == 3 and not _made:
		_waiting = true
		_prompts.visible = false
		create_tween().tween_property(_bg, "color", BACKDROP, 0.6)
		make_angler.emit()
		return
	match p:
		0: _kitchen()
		1: _papers()
		2: _deeds()
		3: _arrival()
		_: _finish()


## The angler's made: on to the arrival.
func resume() -> void:
	_made = true
	_waiting = false
	_prompts.visible = true
	_bg.color = Color(0.02, 0.02, 0.03)
	_go(3)


func _process(dt: float) -> void:
	if _done or _waiting:
		return
	_t += dt
	match part:
		0: _kitchen_tick()
		1: _papers_tick()
		2: _deeds_tick()
	if part >= 0 and part < HOLD.size() and part != 1 and _t >= HOLD[part]:
		_go(part + 1)


func _unhandled_input(event: InputEvent) -> void:
	if _done or _waiting or not visible:
		return
	if event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
		skip()
	elif event.is_action_pressed("confirm") or event.is_action_pressed("ui_accept"):
		next()
	else:
		return
	get_viewport().set_input_as_handled()


## On to the next part (or the next newspaper).
func next() -> void:
	if part == 1 and _page < Story.LINES.headlines.size() - 1:
		_page += 1
		_t = 0.0
		_paper(_page)
		return
	if part == 0 and _t < 3.2:
		_t = 3.2   # (let the note come out first)
		return
	_go(part + 1)


func skip() -> void:
	_go(3 if part < 3 else 4)


# ------------------------------------------------------------ 1. the kitchen table

## Top down on the table under the lamp, drawn like the other scenes: the envelope's
## flap lifts, the note and the $20 come out, and the view eases in on the note.
func _kitchen() -> void:
	_table = Control.new()
	_table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table.size = SCREEN
	_table.pivot_offset = Vector2(210, 150)
	_layer.add_child(_table)
	for k in 7:   # planks
		var plank := ColorRect.new()
		plank.color = Color(0.36, 0.23, 0.14).lerp(Color(0.43, 0.29, 0.18), float((k * 3) % 4) / 3.0)
		plank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plank.position = Vector2(-60, -60 + k * 58)
		plank.size = Vector2(600, 56)
		_table.add_child(plank)
	# the mug, top down: a ring and a handle
	var mug := Control.new()
	mug.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mug.position = Vector2(64, 70)
	mug.draw.connect(func():
		mug.draw_circle(Vector2(3, 4), 23, Color(0, 0, 0, 0.3))
		mug.draw_rect(Rect2(18, -5, 16, 10), Color(0.5, 0.57, 0.62))
		mug.draw_circle(Vector2.ZERO, 22, Color(0.55, 0.62, 0.68))
		mug.draw_circle(Vector2.ZERO, 17, Color(0.17, 0.1, 0.06)))
	_table.add_child(mug)
	# the note and the bill (under the envelope until it opens)
	_bill = _slip(Vector2(150, 50), Color(0.66, 0.73, 0.58))
	for side in [Vector2(10, 4), Vector2(122, 30)]:
		var twenty := Paper.text(_bill, side, "20", 14, Color(0.25, 0.35, 0.22), true)
		twenty.add_theme_font_override("font", UiTheme.slab_font(true))
	var oval := Panel.new()
	oval.mouse_filter = Control.MOUSE_FILTER_IGNORE
	oval.position = Vector2(58, 8)
	oval.size = Vector2(34, 34)
	var ob := Paper.box(Color(0.56, 0.64, 0.5), Color(0.4, 0.5, 0.36), 1, 17)
	oval.add_theme_stylebox_override("panel", ob)
	_bill.add_child(oval)
	_note = _slip(Vector2(200, 84), Color(0.97, 0.96, 0.9))
	Paper.text(_note, Vector2(12, 10), Story.LINES.note, 12, Color(0.12, 0.1, 0.16), false, 176)
	_envelope = Control.new()
	_envelope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_envelope.position = Vector2(110, 100)
	_envelope.size = Vector2(220, 120)
	_envelope.rotation = -0.04
	_envelope.draw.connect(_draw_envelope)
	_table.add_child(_envelope)
	# the lamp's pool of light, dark at the edges
	var glow := TextureRect.new()
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.width = 256
	g.height = 144
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.6, 0.0))
	grad.set_color(1, Color(0.02, 0.015, 0.01, 0.92))
	g.gradient = grad
	glow.texture = g
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.size = SCREEN
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	_layer.add_child(glow)
	_kitchen_tick()


func _slip(sz: Vector2, c: Color) -> Control:
	var s := Control.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.size = sz
	s.pivot_offset = sz * 0.5
	s.position = Vector2(220, 160) - sz * 0.5
	Paper.panel(s, Rect2(Vector2.ZERO, sz), Paper.box(c, Color(0, 0, 0, 0.12), 1, 1, true))
	_table.add_child(s)
	return s


## The envelope: its back, and the flap folding up off it as it opens.
func _draw_envelope() -> void:
	var w := _envelope.size.x
	var h := _envelope.size.y
	var paper := Color(0.93, 0.9, 0.82)
	_envelope.draw_rect(Rect2(3, 4, w, h), Color(0, 0, 0, 0.3))
	_envelope.draw_rect(Rect2(0, 0, w, h), paper)
	_envelope.draw_line(Vector2(0, h), Vector2(w * 0.5, h * 0.45), Color(0.8, 0.76, 0.66), 1.0)
	_envelope.draw_line(Vector2(w, h), Vector2(w * 0.5, h * 0.45), Color(0.8, 0.76, 0.66), 1.0)
	var open := clampf((_t - 1.0) / 0.9, 0.0, 1.0)
	var tip := lerpf(h * 0.55, -h * 0.5, open)   # the flap's point swings up past the top edge
	var shade := paper.darkened(0.08 + 0.1 * (1.0 - absf(1.0 - 2.0 * open)))
	_envelope.draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w * 0.5, tip)]), shade)
	_envelope.draw_polyline(PackedVector2Array([Vector2(0, 0), Vector2(w * 0.5, tip), Vector2(w, 0)]), Color(0.78, 0.73, 0.62), 1.0)


func _kitchen_tick() -> void:
	var t := _t
	_envelope.queue_redraw()
	# the note and the bill slide out of the top of the envelope
	var out := _ease(clampf((t - 2.0) / 1.2, 0.0, 1.0))
	if out > 0.5 and _note.get_index() < _envelope.get_index():   # (out of the envelope: on top of it)
		_table.move_child(_bill, -1)
		_table.move_child(_note, -1)
	_note.position = Vector2(120, 118).lerp(Vector2(92, 60), out)
	_note.rotation = lerpf(-0.04, 0.05, out)
	_bill.position = Vector2(145, 135).lerp(Vector2(300, 66), out)
	_bill.rotation = lerpf(-0.04, 0.22, out)
	# the view eases in on the note
	var push := _ease(clampf((t - 2.5) / 5.0, 0.0, 1.0))
	_table.scale = Vector2.ONE * lerpf(1.0, 1.3, push)
	_table.pivot_offset = Vector2(220, 130).lerp(Vector2(230, 100), push)


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


# ------------------------------------------------------------ 2. the newspapers

func _papers() -> void:
	var desk := ColorRect.new()
	desk.color = Color(0.2, 0.15, 0.11)
	desk.set_anchors_preset(Control.PRESET_FULL_RECT)
	desk.size = SCREEN
	desk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(desk)
	_paper(0)


## One front page slides in over the last.
func _paper(i: int) -> void:
	var page := Control.new()
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.size = Vector2(250, 190)
	page.pivot_offset = page.size * 0.5
	_layer.add_child(page)
	var tone := Color(0.93, 0.91, 0.84).lerp(Color(0.86, 0.82, 0.72), float(i) / 3.0)   # older pages yellower
	Paper.panel(page, Rect2(Vector2.ZERO, page.size), Paper.box(tone, Color(0, 0, 0, 0.15), 1, 0, true))
	var ink := Color(0.12, 0.11, 0.1)
	var mast := Paper.text(page, Vector2(0, 8), Story.LINES.paper, 18, ink, true, page.size.x)
	mast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mast.add_theme_font_override("font", UiTheme.slab_font(true))
	for y in [32.0, 35.0]:
		var rule := ColorRect.new()
		rule.color = ink
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule.position = Vector2(10, y)
		rule.size = Vector2(page.size.x - 20, 1)
		page.add_child(rule)
	var head := Paper.text(page, Vector2(12, 40), Story.LINES.headlines[i], 16, ink, true, page.size.x - 24)
	head.add_theme_font_override("font", UiTheme.stamp_font())
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# a photo box and grey columns of type below the headline
	var photo := ColorRect.new()
	photo.color = Color(0.55, 0.53, 0.5)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.position = Vector2(12, 96)
	photo.size = Vector2(110, 78)
	page.add_child(photo)
	for col in 2:
		for row in 11:
			var ln := ColorRect.new()
			ln.color = Color(ink, 0.28)
			ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var x0 := 132.0 + col * 56.0
			ln.position = Vector2(x0, 98 + row * 7)
			ln.size = Vector2(48 - (6 if row % 4 == 3 else 0), 2)
			page.add_child(ln)
	var rest := Vector2(115 + i * 6, 38 + i * 4)
	page.position = rest + Vector2(420, 30)
	page.rotation = 0.25
	var tw := create_tween().set_parallel()
	tw.tween_property(page, "position", rest, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(page, "rotation", [-0.05, 0.04, -0.02, 0.06][i % 4], 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	Sfx.play("ui_page_turn_01", 0.4)


func _papers_tick() -> void:
	if _t >= PAGE_HOLD:
		next()


# ------------------------------------------------------------ 3. the deeds counter

func _deeds() -> void:
	var wall := ColorRect.new()
	wall.color = Color(0.42, 0.44, 0.40)
	wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	wall.size = SCREEN
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(wall)
	var counter := ColorRect.new()
	counter.color = Color(0.33, 0.22, 0.14)
	counter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counter.position = Vector2(0, 120)
	counter.size = Vector2(480, 150)
	_layer.add_child(counter)
	var edge := ColorRect.new()
	edge.color = Color(0.45, 0.31, 0.2)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.position = Vector2(0, 118)
	edge.size = Vector2(480, 5)
	_layer.add_child(edge)
	# the deed
	var deed := Control.new()
	deed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	deed.position = Vector2(70, 40)
	deed.rotation = -0.03
	_layer.add_child(deed)
	Paper.panel(deed, Rect2(0, 0, 190, 200), Paper.box(Color(0.95, 0.93, 0.86), Color(0.5, 0.45, 0.35), 1, 0, true))
	var ink := Color(0.15, 0.13, 0.12)
	var h := Paper.text(deed, Vector2(0, 12), "Deed", 20, ink, true, 190)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_theme_font_override("font", UiTheme.slab_font(true))
	var plot := Paper.text(deed, Vector2(0, 40), "Plot #13426", 14, ink, true, 190)
	plot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plot.add_theme_font_override("font", UiTheme.slab_font(true))
	for row in 12:
		var ln := ColorRect.new()
		ln.color = Color(ink, 0.25)
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ln.position = Vector2(18, 70 + row * 8)
		ln.size = Vector2(154 - (40 if row % 5 == 4 else 0), 2)
		deed.add_child(ln)
	var sign := ColorRect.new()
	sign.color = Color(ink, 0.6)
	sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sign.position = Vector2(100, 180)
	sign.size = Vector2(72, 1)
	deed.add_child(sign)
	# the stamp comes down on it
	_stamp = Control.new()
	_stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp.position = Vector2(110, 160)
	_stamp.size = Vector2(80, 24)
	_stamp.pivot_offset = _stamp.size * 0.5
	_stamp.modulate.a = 0.0
	_stamp.rotation = -0.2
	_layer.add_child(_stamp)
	Paper.panel(_stamp, Rect2(Vector2.ZERO, _stamp.size), Paper.outline(Paper.RED, 2, 2))
	var st := Paper.text(_stamp, Vector2(0, 3), "RECORDED", 13, Paper.RED, true, 80)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.add_theme_font_override("font", UiTheme.stamp_font())
	# the receipt slides across the counter
	_receipt = Control.new()
	_receipt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_receipt.position = Vector2(500, 70)
	_receipt.rotation = 0.04
	_layer.add_child(_receipt)
	Paper.panel(_receipt, Rect2(0, 0, 110, 96), Paper.box(Color(0.98, 0.97, 0.93), Color(0, 0, 0, 0), 0, 0, true))
	var rows := [["Receipt", ""], ["Plot #13426", ""], ["Paid", "$13.00"], ["Change", "$7.00"]]
	for k in rows.size():
		var a := Paper.text(_receipt, Vector2(10, 8 + k * 20), rows[k][0], 10 if k > 0 else 11, ink, k == 0 or k == 3)
		a.add_theme_font_override("font", UiTheme.slab_font(k == 0 or k == 3))
		if rows[k][1] != "":
			var b := Paper.text(_receipt, Vector2(10, 8 + k * 20), rows[k][1], 10, ink, k == 3, 90)
			b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			b.add_theme_font_override("font", UiTheme.slab_font(k == 3))
	# the clerk's line, along the bottom
	_caption = Paper.text(_layer, Vector2(30, 216), "Clerk: \"%s\"" % Story.LINES.clerk, 10, UiTheme.TEXT, false, 420)
	_caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_caption.add_theme_constant_override("shadow_offset_y", 1)
	_caption.modulate.a = 0.0


func _deeds_tick() -> void:
	var s := clampf((_t - 0.8) / 0.25, 0.0, 1.0)   # the stamp: big and faint, then thump
	if _stamp:
		_stamp.modulate.a = s
		_stamp.scale = Vector2.ONE * lerpf(1.8, 1.0, s)
		if s >= 1.0 and not _stamp.has_meta("thump"):
			_stamp.set_meta("thump", true)
			Sfx.play("hookset_01", 0.4)
	if _receipt:
		var r := _ease(clampf((_t - 1.6) / 0.7, 0.0, 1.0))
		_receipt.position.x = lerpf(500.0, 300.0, r)
	if _caption:
		_caption.modulate.a = clampf((_t - 2.4) / 0.6, 0.0, 1.0)


# ------------------------------------------------------------ 4. arrival

func _arrival() -> void:
	arrive.emit()
	var tw := create_tween()
	tw.tween_property(_bg, "color:a", 0.0, 1.4)
	_title = Paper.text(_layer, Vector2(0, 96), DB.maps[GameState.map_id].display_name if DB.maps.has(GameState.map_id) else "Turner Pond", 28, UiTheme.TEXT, true, 480)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_title.add_theme_constant_override("shadow_offset_y", 2)
	_title.add_theme_constant_override("shadow_outline_size", 4)
	_title.modulate.a = 0.0
	var tt := create_tween()
	tt.tween_interval(1.2)
	tt.tween_property(_title, "modulate:a", 1.0, 0.8)
	tt.tween_interval(2.0)
	tt.tween_property(_title, "modulate:a", 0.0, 0.8)


func _finish() -> void:
	if _done:
		return
	_done = true
	if part != 4:
		pass
	_prompts.visible = false
	finished.emit()
