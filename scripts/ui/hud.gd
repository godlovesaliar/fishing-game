class_name Hud
extends Control
## The on-screen layer, kept out of the way: most of the time only a wristwatch in the
## corner (time, the day in its date window, energy and hunger as two arcs round the
## bezel). Everything else shows up when it's needed:
##  - a button prompt for something you can do right here (board the boat, set the
##    hook) sits on the thing itself, or by the angler when there's no thing; prompts you
##    already know (walk, cast, reel) stay hidden. A filled-in button is one you hold.
##  - the bait tag shows while you aim, and for a moment after you change lures
##  - cash shows for a moment when it changes
##  - stand still a few seconds and it all fades in: time and weather, cash, the bait
##    tag and the usual prompts
## Text is written straight on the picture in light ink with a soft shadow, no cards.

const IDLE_PEEK := 4.0       # seconds with no input before everything fades in
const SHOW_FOR := 4.0        # how long a change (lure, cash) stays up
## Buttons the player learns in the first minute: shown only when peeking (unless the
## prompt says {"show": true}; {"quiet": true} hides any other the same way).
const FAMILIAR := ["move", "jog", "cast", "tackle", "pack", "fish_log", "map", "swap_rod", "camp", "steer", "throttle", "aim",
	"cancel", "reel", "rod", "drag_down", "drag_up"]

var depth_label: Label
var toast_label: Label
## Set by main each frame: where the angler is on screen (INF when not shown), and
## whether the bait tag should be up (aiming a cast).
var anchor := Vector2.INF
var show_tag := false
## Set by main: a spot in the world ([map tiles, height]) -> where it is on screen, and how
## far along a held button is (action -> 0..1).
var spot_on_screen: Callable
var holding := {}
var fishing := false   # in the side view: the reel shows the gear there, so no bait tag
## 0..1: how far the "stand still and everything fades in" view is showing.
var peek := 0.0

var _toast_t := 0.0
var _idle := 0.0
var _cash_t := 0.0
var _lure_t := 0.0
var _context: Array = []
var _familiar: Array = []
var _tag: Control
var _tag_name: Label
var _lure_pic: Control
var _lure_id := &"-"
var _thought: Label
var _thought_t := 0.0
var _stage_head: Label    # story mode: the water reached a new stage (Booker's heading + line)
var _stage_line: Label
var _stage_t := 0.0
const STAGE_FOR := 8.0
var _journal_t := 0.0     # the notebook by the watch: something new in the journal
const JOURNAL_FOR := 8.0


## A small ink-outlined bar on paper (the camp journal's meters).
class Meter extends Control:
	var value := 1.0
	var color := Color("3f6b3a")

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.23, 0.17, 0.13, 0.25))
		draw_rect(Rect2(Vector2(1, 1), Vector2((size.x - 2) * clampf(value, 0.0, 1.0), size.y - 2)), color)
		for k in range(1, 4):   # quarter ticks
			var x := size.x * k / 4.0
			draw_line(Vector2(x, 1), Vector2(x, size.y - 1), Color(0.23, 0.17, 0.13, 0.35), 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Paper.INK, false, 1.0)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# bait tag, bottom right: a kraft luggage tag with the lure on it
	_tag = Control.new()
	_tag.position = Vector2(352, 222)
	_tag.size = Vector2(118, 34)
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag.draw.connect(_draw_tag)
	_tag.rotation = 0.04
	add_child(_tag)
	_tag_name = Paper.text(_tag, Vector2(14, 18), "", 8, Gauges.DARK, true)
	_tag_name.size = Vector2(100, 12)
	_tag_name.clip_text = true
	# depth readout (depth finder), right side above the tag
	depth_label = _ink_label(Vector2(296, 208), Vector2(178, 12), 8)
	depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# messages, written across the top
	toast_label = _ink_label(Vector2(20, 18), Vector2(440, 14), 9)
	toast_label.add_theme_font_override("font", UiTheme.hud_font(true))
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate.a = 0.0
	GameState.cash_changed.connect(func(_c): _cash_t = SHOW_FOR)
	# a thought (story mode), in handwriting under the messages
	_thought = Paper.text(self, Vector2(60, 40), "", 10, Gauges.INK)
	_thought.size = Vector2(360, 14)
	_thought.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thought.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_thought.add_theme_color_override("font_shadow_color", Gauges.SHADOW)
	_thought.add_theme_constant_override("shadow_offset_y", 1)
	_thought.add_theme_constant_override("shadow_outline_size", 2)
	_thought.modulate.a = 0.0
	_stage_head = Paper.text(self, Vector2(40, 92), "", 20, Color(0.97, 0.94, 0.86))
	_stage_head.add_theme_font_override("font", UiTheme.stamp_font())
	_stage_line = Paper.text(self, Vector2(40, 122), "", 10, Color(0.97, 0.94, 0.86))
	for l in [_stage_head, _stage_line]:
		l.size = Vector2(400, 24)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.add_theme_constant_override("shadow_outline_size", 3)
		l.modulate.a = 0.0


func _ink_label(pos: Vector2, sz: Vector2, font_size: int) -> Label:
	var l := Paper.text(self, pos, "", font_size, Gauges.INK)
	l.add_theme_font_override("font", UiTheme.hud_font())
	l.size = sz
	l.add_theme_color_override("font_shadow_color", Gauges.SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)
	return l


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	var moved := event is InputEventJoypadMotion and absf(event.axis_value) > 0.35
	if moved or (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed):
		_idle = 0.0


func _process(dt: float) -> void:
	if not visible:
		_idle = 0.0
		peek = 0.0
	_idle += dt
	var peek_target := 1.0 if _idle > IDLE_PEEK else 0.0
	peek = move_toward(peek, peek_target, dt * (2.0 if peek_target > peek else 4.0))
	_cash_t = maxf(0.0, _cash_t - dt)
	_lure_t = maxf(0.0, _lure_t - dt)
	var lure := GameState.lure()
	var lid: StringName = lure.id if lure else &"-"
	if lid != _lure_id:
		_lure_t = SHOW_FOR if _lure_id != &"-" else 0.0   # (not on the first frame)
		_lure_id = lid
		if _lure_pic:
			_lure_pic.queue_free()
			_lure_pic = null
		if lure:
			_lure_pic = ItemView.make(lure, Vector2(40, 16))
			_lure_pic.position = Vector2(16, 2)
			_tag.add_child(_lure_pic)
	_tag_name.text = ("%s  x%d" % [lure.display_name, GameState.lure_count(lure.id)]) if lure else "No lure"
	var tag_a := 0.0 if fishing else maxf(peek, 1.0 if show_tag else minf(_lure_t, 1.0))
	_tag.modulate.a = move_toward(_tag.modulate.a, tag_a, dt * 5.0)
	_tag.visible = _tag.modulate.a > 0.01
	if _toast_t > 0.0:
		_toast_t -= dt
		toast_label.modulate.a = clampf(_toast_t, 0.0, 1.0)
	if _thought_t > 0.0:
		_thought_t -= dt
		_thought.modulate.a = clampf(_thought_t, 0.0, 1.0)
	if _stage_t > 0.0:
		_stage_t -= dt
		var a := clampf(minf(_stage_t, (STAGE_FOR - _stage_t) * 1.5), 0.0, 1.0)
		_stage_head.modulate.a = a
		_stage_line.modulate.a = clampf(minf(_stage_t, (STAGE_FOR - 1.2 - _stage_t) * 1.5), 0.0, 1.0)
	_journal_t = maxf(0.0, _journal_t - dt)
	queue_redraw()


## The watch as it stands now: the time, energy and hunger (the inventory shows it too).
static func draw_watch(ci: CanvasItem, c: Vector2) -> void:
	var e := -1.0
	var f := -1.0
	var ec := Gauges.MOSS
	var fc := Gauges.RUST
	if Camp.enabled:
		e = Camp.energy / 100.0
		f = Camp.fullness / 100.0
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.006)
		if Camp.energy < Camp.ENERGY_LOW:
			ec = Gauges.RUST.lerp(Color("e07a5a"), pulse)
		elif Camp.is_well_rested():
			ec = Gauges.SLATE   # (well rested: the energy hand goes blue, like well fed's)
		if Camp.is_well_fed():
			fc = Gauges.SLATE
		elif Camp.fullness < 25.0:
			fc = Gauges.RUST.lerp(Color("e07a5a"), pulse)
	Gauges.watch(ci, c, WorldClock.minutes, WorldClock.day, e, f, ec, fc)


func _draw() -> void:
	# the watch, bottom left
	var c := Vector2(24, 233)
	Hud.draw_watch(self, c)
	if _journal_t > 0.0:   # a little notebook by the watch: something new in the journal
		var a := clampf(_journal_t, 0.0, 1.0)
		var nb := Rect2(c + Vector2(16, -30), Vector2(10, 13))
		draw_rect(Rect2(nb.position + Vector2(1, 1), nb.size), Color(0, 0, 0, 0.4 * a))
		draw_rect(nb, Color(Paper.LEATHER, a))
		draw_rect(Rect2(nb.position + Vector2(2, 1), Vector2(7, 11)), Color(Paper.PAGE, a))
		for k in 3:
			draw_line(nb.position + Vector2(3, 4 + k * 3), nb.position + Vector2(8, 4 + k * 3), Color(Paper.INK, 0.5 * a), 1.0)
	# time, weather and cash beside it when peeking; cash alone right after it changes
	var x := c.x + 22.0
	if peek > 0.01:
		var col := Color(Gauges.INK, peek)
		Gauges.ink(self, Vector2(x, 230), WorldClock.time_text(), 10, col, true)
		Gauges.ink(self, Vector2(x, 241), "Day %d  ·  %s  ·  water %d°F" % [WorldClock.day, WorldClock.weather_text(), int(round(WorldClock.water_temp_f()))], 7, Color(Gauges.INK_DIM, peek))
	var cash_a := maxf(peek, minf(_cash_t, 1.0))
	if cash_a > 0.01:
		Gauges.ink(self, Vector2(x, 252), "$%d" % GameState.cash, 8, Color("c9d6a8", cash_a), true)
	# prompts: what you can do right here, by the angler (or bottom centre)
	_draw_context()
	if peek > 0.01 and not _familiar.is_empty():
		var w2 := Gauges.prompt_row_width(_familiar)
		Gauges.prompt_row(self, Vector2(240.0 - w2 * 0.5, 262.0), _familiar, peek)


## The prompts for right here, a row on each thing they're for. Little arrows either side
## of a row: the D-pad switches to something else in reach.
func _draw_context() -> void:
	var rows := []   # [spot or null, pairs]
	for p in _context:
		var at: Variant = p[2].get("at") if p.size() > 2 else null
		var row: Array = []
		for r in rows:
			if r[0] == at:
				row = r
		if row.is_empty():
			row = [at, []]
			rows.append(row)
		row[1].append(p)
	var taken: Array[Rect2] = []
	for r in rows:
		var w := Gauges.prompt_row_width(r[1])
		var c := Vector2(240.0, 258.0)
		if r[0] != null and spot_on_screen.is_valid():
			c = spot_on_screen.call(r[0])
		elif anchor != Vector2.INF:
			c = anchor - Vector2(0, 16.0)
		var at := Vector2(clampf(c.x - w * 0.5, 14.0, 466.0 - w), clampf(c.y, 14.0, 258.0))
		for t in taken:   # (two things side by side: one row under the other)
			if t.intersects(Rect2(at.x - 10, at.y - 6, w + 20, 12)):
				at.y = t.end.y + 7.0 if t.end.y < 240.0 else t.position.y - 7.0
		taken.append(Rect2(at.x - 10, at.y - 6, w + 20, 12))
		Gauges.prompt_row(self, at, r[1])
		var x := at.x
		for p in r[1]:
			var f := float(holding.get(p[0], 0.0))
			if f > 0.0:
				Gauges.hold_ring(self, Vector2(x, at.y), f)
			x += Gauges.prompt_row_width([p]) + 10.0
		if r[1].any(func(p): return p.size() > 2 and p[2].get("switch", false)):
			for s in [-1.0, 1.0]:
				var tip := Vector2(at.x + w * 0.5 + s * (w * 0.5 + 8.0), at.y)
				var tri := PackedVector2Array([tip, tip + Vector2(-3.0 * s, -2.6), tip + Vector2(-3.0 * s, 2.6)])
				draw_colored_polygon(tri * Transform2D(0.0, Vector2(-0.6, -0.8)), Gauges.SHADOW)
				draw_colored_polygon(tri, Gauges.INK)


func _draw_tag() -> void:
	var s := _tag.size
	var pts := PackedVector2Array([Vector2(8, 0), Vector2(s.x, 0), Vector2(s.x, s.y), Vector2(8, s.y), Vector2(0, s.y * 0.5)])
	_tag.draw_colored_polygon(pts + PackedVector2Array([Vector2(1, 2), Vector2(1, 2), Vector2(1, 2), Vector2(1, 2), Vector2(1, 2)]), Color(0.1, 0.08, 0.06, 0.35))
	_tag.draw_colored_polygon(pts, Gauges.KRAFT)
	_tag.draw_circle(Vector2(6, s.y * 0.5), 1.6, Color("4f463a"), true, -1.0, true)
	_tag.draw_line(Vector2(6, s.y * 0.5), Vector2(-4, s.y * 0.5 - 14), Color("8d8172"), 0.8, true)


## `pairs`: [action, label] or [action, label, {at, switch, show, quiet}]. `at` is the
## [map tiles, height] the prompt sits on, `switch` means the D-pad has other choices.
## `all`: show every one of them, the familiar ones too.
func set_prompts(pairs: Array, all := false) -> void:
	_context = []
	_familiar = []
	for p in pairs:
		var o: Dictionary = p[2] if p.size() > 2 else {}
		if not all and not o.get("show", false) and (p[0] in FAMILIAR or o.get("quiet", false)):
			_familiar.append(p)
		else:
			_context.append(p)


## Is a message up?
func toasting() -> bool:
	return _toast_t > 0.0


func toast(text: String, secs: float = 3.5) -> void:
	toast_label.text = text
	_toast_t = secs
	toast_label.modulate.a = 1.0


## A thought (story mode): the angler's own words, in handwriting, for a few seconds.
func thought(text: String, secs := 5.0) -> void:
	_thought.text = text
	_thought_t = secs
	_thought.modulate.a = 1.0


## The catch of a lifetime (Bampy): the moment stops like a photo, the color drains to an
## old print's, and the angler's line is written under it. Calls done after `secs`.
func freeze_frame(text: String, secs: float, done: Callable) -> void:
	# (no messages or thoughts in the photo)
	_toast_t = 0.0
	_thought_t = 0.0
	toast_label.modulate.a = 0.0
	_thought.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var screen := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"), ProjectSettings.get_setting("display/window/size/viewport_height"))   # (the HUD's own units)
	var pic := TextureRect.new()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE   # (before the size: else it can't be smaller than the image)
	pic.texture = ImageTexture.create_from_image(img)
	pic.size = screen
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.pivot_offset = screen / 2.0
	var sh := ShaderMaterial.new()
	sh.shader = Shader.new()
	sh.shader.code = """shader_type canvas_item;
uniform float k = 0.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float g = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	vec3 sep = vec3(g * 1.07, g * 0.93, g * 0.74);
	vec2 d = UV - 0.5;
	float vig = 1.0 - dot(d, d) * 1.6;
	COLOR = vec4(mix(c.rgb, sep * vig, k), 1.0);
}"""
	pic.material = sh
	add_child(pic)
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0.9)
	flash.size = screen
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)
	var cap := Paper.text(self, Vector2(30, 214), text, 10, Color(0.97, 0.94, 0.86))
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.custom_minimum_size = Vector2(420, 0)
	cap.size = Vector2(420, 40)
	cap.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	cap.add_theme_constant_override("shadow_outline_size", 3)
	cap.modulate.a = 0.0
	Sfx.play("rod_bail_close_01", 0.6)
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.0, 0.5)
	tw.parallel().tween_method(func(v: float): sh.set_shader_parameter("k", v), 0.0, 1.0, 1.2)
	tw.parallel().tween_property(pic, "scale", Vector2.ONE * 1.06, secs)
	tw.parallel().tween_property(cap, "modulate:a", 1.0, 0.8).set_delay(0.9)
	tw.tween_callback(func():
		for n in [pic, flash, cap]:
			n.queue_free()
		done.call())


## Story mode: the water reached the next stage of clean.
func stage_card(head: String, line: String) -> void:
	_stage_head.text = head
	_stage_line.text = line
	_stage_t = STAGE_FOR
	Sfx.play("rod_bail_close_01", 0.5)


## Something new in the journal: a page-flip and a notebook by the watch for a while.
func journal_cue() -> void:
	_journal_t = JOURNAL_FOR
	Sfx.play("rod_bail_open_01", 0.3)
