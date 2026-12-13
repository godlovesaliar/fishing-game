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
const RULE := Color(0.31, 0.27, 0.22, 0.24)   # pencil-grey rules
const PAGE := Color("dcd2b6")      # journal paper, toned to sit with the pond
const PLASTIC := Color("5d7f8c")      # tackle box
const PLASTIC_DARK := Color("3e5a66")
## Journal rules: the first ruled line sits LINE0 below the top of a page, then one
## every STEP. Text on a journal page is placed so its baseline rests on a rule.
const LINE0 := 30.0
const STEP := 16.0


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


## Re-sets every Label and Button under `root` in printed type (the bait shop's
## catalog): `bold` text (made with the handwriting's Black face) gets the bold face.
static func print_type(root: Node, regular: Font, bold: Font) -> void:
	var hb := UiTheme.title_font()
	for n in root.find_children("*", "", true, false):
		if n is Label or n is Button:
			var cur: Font = (n as Control).get_theme_font("font")
			(n as Control).add_theme_font_override("font", bold if cur == hb else regular)


## Ruled lines (and an optional red margin) across a page.
static func ruled(parent: Control, rect: Rect2, first_y := LINE0, step := STEP, margin := true) -> void:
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
		m.color = Color(0.6, 0.35, 0.26, 0.45)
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


## A journal line: plain until picked, then underlined in pencil.
static func line_button(parent: Control, rect: Rect2, label: String, enabled := true) -> Button:
	var normal := box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 2)
	normal.content_margin_left = 4
	var focus := box(Color(0.31, 0.27, 0.22, 0.08), INK, 0, 0)
	focus.border_width_bottom = 1
	focus.expand_margin_bottom = -1.0
	focus.content_margin_left = 4
	var b := button(parent, rect, normal, focus, label)
	b.add_theme_font_size_override("font_size", 9)
	b.disabled = not enabled
	return b


## Where the `i`th line of writing on a journal page rests (canvas y). The page's
## title sits on the first rule; writing starts on the next.
static func rule_y(page: Rect2, i: int) -> float:
	return page.position.y + LINE0 + (i + 1) * STEP


## Text written on rule `i` of a page: its baseline rests on the line, and wrapped
## lines fall on the following rules.
static func on_line(parent: Control, page: Rect2, i: int, x: float, s: String, size := 9, color := INK, bold := false, width := 0.0) -> Label:
	var l := text(parent, Vector2(page.position.x + x, 0), s, size, color, bold, width)
	_seat(l, rule_y(page, i), size, bold)
	return l


static func _seat(l: Label, baseline: float, size: int, bold: bool) -> void:
	var f: Font = UiTheme.title_font() if bold else UiTheme.body_font()
	# (the handwriting sits a little above the font's own baseline: nudge it down so
	# the letters rest on the rule)
	l.position.y = baseline - f.get_ascent(size) + 0.7
	l.add_theme_constant_override("line_spacing", int(STEP - f.get_height(size)))


## A whole journal line you can pick: the highlight fills the space above rule `i`,
## and the words sit on the rule like the rest of the writing.
static func journal_button(parent: Control, page: Rect2, i: int, x: float, w: float, label: String, enabled := true, size := 9, color := INK) -> Button:
	var y := rule_y(page, i)
	var b := line_button(parent, Rect2(page.position.x + x, y - STEP + 2, w, STEP), "", enabled)
	b.set_meta("label", label)
	var l := text(b, Vector2(4, 0), label, size, color if enabled else INK_SOFT)
	_seat(l, STEP - 2, size, false)
	l.clip_text = true
	l.size.x = w - 6
	return b


## Leather journal open to two ruled pages; returns [left, right] page rects.
static func journal(parent: Control) -> Array:
	panel(parent, Rect2(0, 0, 452, 240), box(LEATHER, Color("2c1c14"), 2, 6, true))
	var left := Rect2(8, 6, 216, 228)
	var right := Rect2(228, 6, 216, 228)
	# (titles sit above the first rule; LINE0 leaves room for them)
	for pg in [left, right]:
		panel(parent, pg, box(PAGE, Color("b9ad8f"), 1, 2))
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
	var frame := panel(parent, rect, box(Color("e8e0cb"), Color("b9ab8a"), 1, 1, true))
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


## A page's heading, written above its first rule.
static func page_title(parent: Control, page: Rect2, s: String) -> Label:
	var l := text(parent, Vector2(page.position.x + 26, 0), s, 14, INK, true)
	l.position.y = page.position.y + LINE0 - 1.0 - UiTheme.title_font().get_ascent(14)
	return l
