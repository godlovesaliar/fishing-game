class_name HerringCount
extends MenuBase
## The 'Gwam's spring herring count (optional, once a spring once the ladder's fixed): you
## stand at the ladder with a clicker, like the real volunteers, and tap for every herring
## that runs up the steps. When time's up the real number shows and Story.on_counted pays
## by how close you came. Cross gives up (no pay, and you can count again).

signal counted(pay: int)

const COUNT_TIME := 25.0
const PAGE := Vector2(250, 196)
const LADDER := Rect2(84, 34, 82, 112)   # the drawn ladder, bottom (tidal) to top (pond)

var _strip: Control
var _clicks_label: Label
var _time_label: Label
var _result: Label
var _fish: Array = []      # {y, x, speed, wig}
var _t := 0.0
var _next := 0.0
var _actual := 0
var _clicks := 0
var _done := false
var _rng := RandomNumberGenerator.new()


func page_size() -> Vector2:
	return PAGE


func build() -> void:
	_rng.randomize()
	_fish.clear()
	_t = 0.0
	_next = 0.6
	_actual = 0
	_clicks = 0
	_done = false
	var c := canvas
	Paper.panel(c, Rect2(Vector2.ZERO, PAGE), Paper.box(Paper.PAPER, Paper.INK, 2, 4, true))
	Paper.text(c, Vector2(14, 8), "Herring count", 13, Paper.INK, true)
	_strip = Control.new()
	_strip.position = Vector2.ZERO
	_strip.size = PAGE
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.draw.connect(_draw_ladder)
	c.add_child(_strip)
	_clicks_label = Paper.text(c, Vector2(14, 60), "", 10, Paper.INK, true)
	_time_label = Paper.text(c, Vector2(14, 80), "", 9, Paper.INK)
	_result = Paper.text(c, Vector2(176, 60), "", 9, Paper.INK, false, 64.0)
	Paper.text(c, Vector2(14, 172), GameInput.prompt([["accept", "Click"], ["cancel", "Stop"]]), 8, Paper.INK)
	_refresh()


func _process(dt: float) -> void:
	if not visible or _done:
		return
	_t += dt
	_next -= dt
	if _next <= 0.0 and _t < COUNT_TIME - 1.5:
		# one at a time, or two or three close together (the hard part)
		var n := 1 if _rng.randf() < 0.7 else _rng.randi_range(2, 3)
		for k in n:
			_fish.append({"y": LADDER.end.y + 6.0 + k * 7.0, "x": _rng.randf_range(-14, 14), "speed": _rng.randf_range(34, 58), "wig": _rng.randf() * TAU})
		_actual += n
		_next = _rng.randf_range(0.35, 1.4)
	for f in _fish:
		f.y -= float(f.speed) * dt
		f.wig = float(f.wig) + dt * 14.0
	_fish = _fish.filter(func(f): return float(f.y) > LADDER.position.y - 8.0)
	if _t >= COUNT_TIME and _fish.is_empty():
		_finish()
	_refresh()


func _finish() -> void:
	_done = true
	var pay := Story.on_counted(_clicks, _actual)
	_result.text = "Real count: %d\nYours: %d\n+$%d" % [_actual, _clicks, pay]
	counted.emit(pay)


func _refresh() -> void:
	_clicks_label.text = "Clicks: %d" % _clicks
	_time_label.text = "Done" if _done else "%ds left" % ceili(maxf(0.0, COUNT_TIME - _t))
	_strip.queue_redraw()


func _draw_ladder() -> void:
	var s := _strip
	var r := LADDER
	s.draw_rect(r, Color(0.3, 0.4, 0.38))   # the water in the flume
	var steps := 6
	for k in steps + 1:
		var y := r.position.y + r.size.y * k / float(steps)
		s.draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(0.75, 0.74, 0.7), 2.0)   # baffles
	s.draw_rect(Rect2(r.position.x - 5, r.position.y - 4, 5, r.size.y + 8), Color(0.68, 0.67, 0.63))   # walls
	s.draw_rect(Rect2(r.end.x, r.position.y - 4, 5, r.size.y + 8), Color(0.68, 0.67, 0.63))
	var mid := r.position.x + r.size.x * 0.5
	for f in _fish:
		var y: float = f.y
		if y < r.position.y - 4.0 or y > r.end.y + 4.0:
			continue
		var x: float = mid + float(f.x) + sin(float(f.wig)) * 1.5
		s.draw_rect(Rect2(x - 1.5, y - 4, 3, 8), Color(0.78, 0.82, 0.86))   # a herring, nose up
		s.draw_rect(Rect2(x - 2.5, y + 3, 5, 2), Color(0.6, 0.66, 0.7))     # its tail
	s.draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.position.y - 8), "pond", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Paper.INK)
	s.draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.end.y + 14), "tidal river", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Paper.INK)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		if _done:
			close()
			return
		_clicks += 1
		Sfx.play("rod_bail_close_01", 0.3)
		_refresh()
		return
	super._unhandled_input(event)
