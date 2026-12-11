class_name Paper
extends RefCounted
## The look shared by the redesigned menus: paper, kraft card, ink, a leather journal
## cover, and the bordered buttons (cards, journal lines, tray compartments) that the
## D-pad moves between.

const PAPER := Color("efe4c8")
const PAPER_HI := Color("fbf7ec")
const KRAFT := Color("c9ad7f")
const LEATHER := Color("5a3b2a")
const INK := Color("3a2c22")
const INK_SOFT := Color("6b5646")
const RED := Color("b5473a")
const GREEN := Color("3f6b3a")
const GOLD := Color("e0a93a")
const RULE := Color(0.45, 0.6, 0.75, 0.35)
const PLASTIC := Color("5d7f8c")      # tackle box
const PLASTIC_DARK := Color("3e5a66")


static func box(bg: Color, border: Color, w := 1, radius := 2, shadow := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(0)
	if shadow:
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 2
		s.shadow_offset = Vector2(1, 2)
	return s


static func outline(border: Color, w := 1, radius := 2) -> StyleBoxFlat:
	var s := box(Color(0, 0, 0, 0), border, w, radius)
	s.draw_center = false
	return s


static func panel(parent: Control, rect: Rect2, style: StyleBox) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", style)
	parent.add_child(p)
	return p


static func text(parent: Control, pos: Vector2, s: String, size := 9, color := INK, bold := false, width := 0.0) -> Label:
	var l := Label.new()
	l.text = s
	l.position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", UiTheme.title_font() if bold else UiTheme.body_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", -3)
	if width > 0.0:
		l.custom_minimum_size = Vector2(width, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


## Ruled lines (and an optional red margin) across a page.
static func ruled(parent: Control, rect: Rect2, first_y := 30.0, step := 11.0, margin := true) -> void:
	var y := first_y
	while y < rect.size.y - 4:
		var ln := ColorRect.new()
		ln.color = RULE
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ln.position = rect.position + Vector2(4, y)
		ln.size = Vector2(rect.size.x - 8, 1)
		parent.add_child(ln)
		y += step
	if margin:
		var m := ColorRect.new()
		m.color = Color(0.8, 0.3, 0.3, 0.45)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m.position = rect.position + Vector2(20, 2)
		m.size = Vector2(1, rect.size.y - 4)
		parent.add_child(m)


## A button drawn as a bordered card / line / compartment, gold-bordered when focused.
## Children added to it are pictures and labels (they ignore the mouse).
static func button(parent: Control, rect: Rect2, normal: StyleBox, focus: StyleBox, label := "") -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.text = label
	b.clip_text = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL
	for s in ["normal", "disabled"]:
		b.add_theme_stylebox_override(s, normal)
	for s in ["hover", "pressed", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(s, focus)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_focus_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_disabled_color", INK_SOFT)
	b.add_theme_font_override("font", UiTheme.body_font())
	b.add_theme_font_size_override("font_size", 9)
	b.mouse_entered.connect(func(): if b.focus_mode != Control.FOCUS_NONE and not b.disabled: b.grab_focus())
	parent.add_child(b)
	return b


## A journal line: transparent until focused, then a soft gold highlight.
static func line_button(parent: Control, rect: Rect2, label: String, enabled := true) -> Button:
	var normal := box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 2)
	normal.content_margin_left = 4
	var focus := box(Color(0.88, 0.66, 0.23, 0.28), GOLD, 1, 2)
	focus.content_margin_left = 4
	var b := button(parent, rect, normal, focus, label)
	b.add_theme_font_size_override("font_size", 9)
	b.disabled = not enabled
	return b


## Leather journal open to two ruled pages; returns [left, right] page rects.
static func journal(parent: Control) -> Array:
	panel(parent, Rect2(0, 0, 452, 240), box(LEATHER, Color("2c1c14"), 2, 6, true))
	var left := Rect2(8, 6, 216, 228)
	var right := Rect2(228, 6, 216, 228)
	for pg in [left, right]:
		panel(parent, pg, box(PAPER, Color("c8b893"), 1, 2))
		ruled(parent, pg)
	var spine := ColorRect.new()
	spine.color = Color(0, 0, 0, 0.25)
	spine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spine.position = Vector2(224, 6)
	spine.size = Vector2(4, 228)
	parent.add_child(spine)
	return [left, right]


## A picture taped onto a page.
static func taped_photo(parent: Control, rect: Rect2, res: Resource) -> void:
	var frame := panel(parent, rect, box(PAPER_HI, Color("b9ab8a"), 1, 1, true))
	frame.rotation = -0.03
	if res:
		var v := ItemView.make(res, rect.size - Vector2(10, 8))
		v.position = rect.position + Vector2(5, 4)
		v.spin = true
		parent.add_child(v)
	for tp in [Vector2(-6, -4), Vector2(rect.size.x - 16, -4)]:
		var tape := ColorRect.new()
		tape.color = Color(0.95, 0.9, 0.7, 0.75)
		tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tape.position = rect.position + tp
		tape.size = Vector2(22, 9)
		tape.rotation = 0.35 if tp.x < 0 else -0.35
		parent.add_child(tape)
