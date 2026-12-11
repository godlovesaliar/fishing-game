class_name Hud
extends Control
## The on-screen notes, in the same paper-and-ink look as the menus: a day card (cash,
## day, time, weather, water) with energy and hunger meters, a gear card (the lure on
## your line with its picture, rod, line, drag), button prompts as key chips along the
## bottom, the depth on a tag, and short messages pinned up as notes.

var depth_label: Label
var toast_label: Label
var _toast_t := 0.0

var _day: Label
var _sky: Label
var _cash: Label
var _energy: Meter
var _fed: Meter
var _meters: Control
var _lure_name: Label
var _rig: Label
var _drag: Meter
var _drag_txt: Label
var _lure_pic: Control
var _lure_id := &"-"
var _prompts: HBoxContainer
var _prompt_key := ""
var _toast_card: Panel
var _depth_card: Panel


## A small ink-outlined bar on paper.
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
	# day card, top left
	Paper.panel(self, Rect2(4, 4, 150, 32), Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	_day = Paper.text(self, Vector2(9, 4), "", 9, Paper.INK, true)
	_sky = Paper.text(self, Vector2(9, 18), "", 8, Paper.INK_SOFT)
	_cash = Paper.text(self, Vector2(104, 4), "", 9, Paper.GREEN, true)
	_cash.size = Vector2(46, 12)
	_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# energy and hunger meters, a card beside it
	_meters = Control.new()
	_meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_meters)
	Paper.panel(_meters, Rect2(158, 4, 96, 32), Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	Paper.text(_meters, Vector2(162, 4), "Energy", 8, Paper.INK)
	Paper.text(_meters, Vector2(162, 18), "Fed", 8, Paper.INK)
	_energy = _meter(_meters, Rect2(196, 8, 52, 8))
	_fed = _meter(_meters, Rect2(196, 22, 52, 8))
	# gear card, top right
	Paper.panel(self, Rect2(316, 4, 160, 32), Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	Paper.panel(self, Rect2(319, 7, 34, 26), Paper.box(Color("cfe0dc"), Paper.INK_SOFT, 1, 2))
	_lure_name = Paper.text(self, Vector2(357, 4), "", 9, Paper.INK, true)
	_lure_name.clip_text = true
	_lure_name.size = Vector2(116, 12)
	_rig = Paper.text(self, Vector2(357, 16), "", 7, Paper.INK_SOFT)
	_rig.clip_text = true
	_rig.size = Vector2(116, 10)
	Paper.text(self, Vector2(357, 24), "Drag", 7, Paper.INK_SOFT)
	_drag = _meter(self, Rect2(378, 28, 60, 5))
	_drag_txt = Paper.text(self, Vector2(442, 24), "", 7, Paper.INK_SOFT)
	# button prompts: key chips on a paper strip along the bottom
	_prompts = HBoxContainer.new()
	_prompts.position = Vector2(4, 254)
	_prompts.add_theme_constant_override("separation", 6)
	_prompts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompts)
	# depth tag, bottom right
	_depth_card = Paper.panel(self, Rect2(400, 236, 76, 14), Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	depth_label = Paper.text(_depth_card, Vector2(4, 0), "", 8, Paper.INK)
	depth_label.size = Vector2(68, 12)
	depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# messages, pinned up as a note under the cards
	_toast_card = Paper.panel(self, Rect2(90, 42, 300, 18), Paper.box(Paper.PAPER_HI, Paper.INK, 1, 2, true))
	toast_label = Paper.text(_toast_card, Vector2(0, 1), "", 9, Paper.INK, true)
	toast_label.size = Vector2(300, 14)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pin := Paper.panel(_toast_card, Rect2(146, -3, 8, 8), Paper.box(Paper.RED, Paper.INK, 1, 4))
	pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_card.modulate.a = 0.0


func _meter(parent: Control, r: Rect2) -> Meter:
	var m := Meter.new()
	m.position = r.position
	m.size = r.size
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(m)
	return m


func _process(dt: float) -> void:
	_day.text = "Day %d   %s" % [WorldClock.day, WorldClock.time_text()]
	_sky.text = "%s   ·   water %d°F" % [WorldClock.weather_text(), int(round(WorldClock.water_temp_f()))]
	_cash.text = "$%d" % GameState.cash
	_meters.visible = Camp.enabled
	if Camp.enabled:
		_energy.value = Camp.energy / 100.0
		_energy.color = Paper.RED if Camp.energy < Camp.ENERGY_LOW else (Paper.GOLD if Camp.energy < 60.0 else Paper.GREEN)
		_fed.value = Camp.fullness / 100.0
		_fed.color = Color("5f8fb0") if Camp.is_well_fed() else (Paper.RED if Camp.fullness < 25.0 else Color("b07a3a"))
		_energy.queue_redraw()
		_fed.queue_redraw()
	var lure := GameState.lure()
	_lure_name.text = ("%s  x%d" % [lure.display_name, GameState.lure_count(lure.id)]) if lure else "No lure"
	_rig.text = "%s  ·  %s" % [GameState.rod().display_name.replace(" Rod", ""), GameState.line().display_name]
	_drag.value = GameState.drag
	_drag.color = Paper.RED if GameState.drag > 1.0 else Paper.INK_SOFT
	_drag.queue_redraw()
	_drag_txt.text = "%d%%" % int(round(GameState.drag * 100.0))
	var lid: StringName = lure.id if lure else &"-"
	if lid != _lure_id:
		_lure_id = lid
		if _lure_pic:
			_lure_pic.queue_free()
			_lure_pic = null
		if lure:
			_lure_pic = ItemView.make(lure, Vector2(32, 24))
			_lure_pic.position = Vector2(320, 8)
			add_child(_lure_pic)
	_depth_card.visible = depth_label.text != ""
	if _toast_t > 0.0:
		_toast_t -= dt
		_toast_card.modulate.a = clampf(_toast_t, 0.0, 1.0)


func set_prompts(pairs: Array) -> void:
	var key := str(pairs) + str(GameInput.using_pad)
	if key == _prompt_key:
		return
	_prompt_key = key
	for c in _prompts.get_children():
		c.queue_free()
	for p in pairs:
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 2)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var keycap := PanelContainer.new()
		var kb := Paper.box(Paper.INK, Paper.INK, 1, 3)
		kb.content_margin_left = 3
		kb.content_margin_right = 3
		keycap.add_theme_stylebox_override("panel", kb)
		keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var k := Paper.text(keycap, Vector2.ZERO, GameInput.name_of(p[0]), 8, Paper.PAPER, true)
		k.position = Vector2.ZERO
		chip.add_child(keycap)
		var lab := PanelContainer.new()
		var lb := Paper.box(Paper.PAPER, Paper.INK, 1, 2)
		lb.content_margin_left = 3
		lb.content_margin_right = 3
		lab.add_theme_stylebox_override("panel", lb)
		lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		Paper.text(lab, Vector2.ZERO, p[1], 8, Paper.INK)
		chip.add_child(lab)
		_prompts.add_child(chip)


func toast(text: String, secs: float = 3.5) -> void:
	toast_label.text = text
	var w := clampf(UiTheme.title_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 20.0, 80.0, 470.0)
	_toast_card.size.x = w
	_toast_card.position.x = 240.0 - w * 0.5
	toast_label.size.x = w
	(_toast_card.get_child(1) as Control).position.x = w * 0.5 - 4.0
	_toast_t = secs
	_toast_card.modulate.a = 1.0
