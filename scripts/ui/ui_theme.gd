class_name UiTheme
extends RefCounted
## Cozy placeholder UI theme built in code: warm panels, small pixel-scale text.

const BG := Color("2b2622")
const PANEL := Color("3b332c")
const EDGE := Color("c9a66b")
const TEXT := Color("f3e9d2")
const MUTED := Color("d3c6ab")   # light enough to read the thin handwriting
const ACCENT := Color("e9c46a")
const GOOD := Color("8fd18f")
const BAD := Color("e57a6a")

## Booker's own handwriting: Regular for text, Black for titles. Glyphs the fonts lack
## (the ellipsis, anything unusual) come from Godot's built-in font.
const FONT_BODY := "res://assets/fonts/BookerHand-Regular.otf"
const FONT_TITLE := "res://assets/fonts/BookerHand-Black.otf"
const BODY_SIZE := 9
const TITLE_SIZE := 12
static var _fonts := {}


static func body_font() -> Font:
	return _font(FONT_BODY)


static func title_font() -> Font:
	return _font(FONT_TITLE)


## Printed type (Booker, 2026-12-13): his handwriting only where someone wrote it
## (journals, the tackle box note, the bait tag); printed faces everywhere else.
##  - hud_font: Nunito, a soft rounded sans for the HUD, messages and prompt labels
##  - stamp_font: Barlow Condensed, for numbers and letters stamped or printed on
##    things (the watch's date wheel, controller buttons, the depth finder)
##  - slab_font: Zilla Slab, for print (the bait shop catalog, packaging, map names)
## All three are SIL Open Font License (assets/fonts/licenses).
const FONT_HUD := "res://assets/fonts/Nunito-Variable.ttf"
const FONT_STAMP := "res://assets/fonts/BarlowCondensed-SemiBold.ttf"
const FONT_SLAB := "res://assets/fonts/ZillaSlab-Medium.ttf"
const FONT_SLAB_BOLD := "res://assets/fonts/ZillaSlab-SemiBold.ttf"


static func hud_font(bold := false) -> Font:
	var key := "hud_b" if bold else "hud"
	if not _fonts.has(key):
		var fv := FontVariation.new()
		fv.base_font = _plain(FONT_HUD)
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800 if bold else 600}
		_fonts[key] = fv
	return _fonts[key]


static func stamp_font() -> Font:
	return _plain(FONT_STAMP)


static func slab_font(bold := false) -> Font:
	return _plain(FONT_SLAB_BOLD if bold else FONT_SLAB)


## (the watch and buttons: kept for callers from before the printed faces were in)
static func print_font() -> Font:
	return stamp_font()


static func _plain(path: String) -> Font:
	if not _fonts.has(path):
		var f: Font = ThemeDB.fallback_font
		if ResourceLoader.exists(path):
			var ff := (load(path) as FontFile).duplicate() as FontFile
			ff.fallbacks = [ThemeDB.fallback_font]
			f = ff
		_fonts[path] = f
	return _fonts[path]


static func _font(path: String) -> Font:
	if not _fonts.has(path):
		var f: Font = ThemeDB.fallback_font
		if ResourceLoader.exists(path):
			var ff := (load(path) as FontFile).duplicate() as FontFile
			ff.fallbacks = [ThemeDB.fallback_font]
			# thicker strokes and a touch more room between letters, for reading at small sizes
			var fv := FontVariation.new()
			fv.base_font = ff
			fv.variation_embolden = 0.45 if path == FONT_BODY else 0.15
			fv.spacing_glyph = 1
			f = fv
		_fonts[path] = f
	return _fonts[path]


static func make() -> Theme:
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = BODY_SIZE
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(PANEL, 0.96)
	panel.border_color = EDGE
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(2)
	panel.set_content_margin_all(6)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	var btn := StyleBoxFlat.new()
	btn.bg_color = Color("4a4038")
	btn.set_corner_radius_all(2)
	btn.content_margin_left = 4
	btn.content_margin_right = 4
	btn.content_margin_top = 1
	btn.content_margin_bottom = 1
	var hover := btn.duplicate()
	hover.bg_color = Color("5c5045")
	var focus := btn.duplicate()
	focus.bg_color = Color("6b5a44")
	focus.border_color = ACCENT
	focus.set_border_width_all(1)
	var disabled := btn.duplicate()
	disabled.bg_color = Color("332c27")
	for s in ["normal"]:
		t.set_stylebox(s, "Button", btn)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", focus)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_focus_color", "Button", ACCENT)
	t.set_color("font_hover_color", "Button", ACCENT)
	t.set_color("font_disabled_color", "Button", Color(MUTED, 0.6))
	t.set_color("font_color", "Label", TEXT)
	t.set_constant("line_spacing", "Label", -2)   # the handwriting has tall line gaps
	t.set_constant("separation", "VBoxContainer", 2)
	t.set_constant("separation", "HBoxContainer", 4)
	return t


static func label(text: String, color: Color = TEXT, size: int = BODY_SIZE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	if size > BODY_SIZE:
		l.add_theme_font_override("font", title_font())
	return l


## HUD text over the world: the bolder cut with a dark outline, so it reads on any ground.
static func shadow_label(text: String, size: int = BODY_SIZE) -> Label:
	var l := label(text, TEXT, size)
	l.add_theme_font_override("font", title_font())
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.06, 0.95))
	l.add_theme_constant_override("outline_size", 3)
	return l
