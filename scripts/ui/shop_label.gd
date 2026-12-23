class_name ShopLabel
extends Control
## The printing on one pack in the bait shop: the brand's colours and logo, then
## what's inside. Drawn once into a texture by ShopPacks, at the pack's own proportions.

## The size each kind of label is drawn at (pixels).
const SIZES := {
	"clam": Vector2i(224, 540), "blister": Vector2i(260, 500), "pouch": Vector2i(430, 370), "jigbag": Vector2i(390, 198),
	"linebox": Vector2i(300, 356), "spool": Vector2i(320, 320), "cup": Vector2i(330, 155), "waterbag": Vector2i(204, 130),
	"box": Vector2i(340, 180),
}

var res: Resource
var kind := "clam"
var brand := {}


static func make(r: Resource, k: String) -> ShopLabel:
	var l := ShopLabel.new()
	l.res = r
	l.kind = k
	l.brand = ShopBrands.of(r)
	l.size = Vector2(SIZES[k])
	return l


func _c(key: String) -> Color:
	return Color(String(brand.get(key, "c9b68c")))


func _font() -> Font:
	return UiTheme.stamp_font()


## Text centred on x (or from x), shrunk to fit `w`; y is the baseline.
func _say(f: Font, s: String, x: float, y: float, px: int, w: float, col: Color, centre := true) -> void:
	while px > 8 and f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
		px -= 1
	var tw := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(f, Vector2(x - tw * 0.5 if centre else x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


## Two lines if one would come out small.
func _name(s: String, x: float, y: float, px: int, w: float, col: Color) -> void:
	var f := _font()
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w * 1.25 and s.contains(" "):
		var cut := s.rfind(" ")
		_say(f, s.left(cut), x, y - px * 0.5, px, w, col)
		_say(f, s.substr(cut + 1), x, y + px * 0.5, px, w, col)
	else:
		_say(f, s, x, y, px, w, col)


static func weight_text(oz: float) -> String:
	for q in [[0.0625, "1/16"], [0.125, "1/8"], [0.19, "3/16"], [0.25, "1/4"], [0.31, "5/16"], [0.33, "1/3"], [0.375, "3/8"], [0.5, "1/2"], [0.75, "3/4"], [1.0, "1"]]:
		if absf(oz - float(q[0])) < 0.008:
			return q[1] + " oz"
	return "%.2f oz" % oz


func _fish(c: Vector2, l: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for p in [[0.5, 0.0], [0.36, -0.12], [0.12, -0.19], [-0.02, -0.28], [-0.12, -0.17], [-0.32, -0.06], [-0.5, -0.2], [-0.44, 0.0], [-0.5, 0.2], [-0.32, 0.06], [-0.08, 0.17], [0.16, 0.17], [0.36, 0.1]]:
		pts.append(c + Vector2(p[0], p[1]) * l)
	draw_colored_polygon(pts, col)


# ------------------------------------------------------------ the brands' lettering

static var _cuts := {}


## A printed face made heavier and leaned over, for logos.
static func _cut(base: Font, bold: float, slant := 0.0, tight := 0) -> Font:
	var key := "%s %s %s %s" % [base.get_instance_id(), bold, slant, tight]
	if not _cuts.has(key):
		var f := FontVariation.new()
		f.base_font = base
		f.variation_embolden = bold
		f.variation_transform = Transform2D(Vector2(1, slant), Vector2(0, 1), Vector2.ZERO)
		f.spacing_glyph = tight
		_cuts[key] = f
	return _cuts[key]


## A word filling a box `sz` centred on `c` (capitals are the box's height), with
## outlines [[colour, width], ...] from the outside in.
func _word(ci: CanvasItem, f: Font, s: String, c: Vector2, sz: Vector2, col: Color, lines := [], turn := 0.0) -> void:
	var px := 64
	var w := maxf(f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x, 1.0)
	var cap := px * 0.70
	ci.draw_set_transform(c, turn, Vector2(sz.x / w, sz.y / cap))
	var at := Vector2(-w * 0.5, cap * 0.5)
	for l in lines:
		ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, l[1], l[0])
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	ci.draw_set_transform(Vector2.ZERO)


func _oval(c: Vector2, r: Vector2, col: Color, turn := 0.0) -> void:
	draw_set_transform(c, turn, Vector2(1.0, r.y / r.x))
	draw_circle(Vector2.ZERO, r.x, col, true, -1.0, true)
	draw_set_transform(Vector2.ZERO)


## The brand's logo in a box `sz` round `c`.
func _logo(c: Vector2, sz: Vector2) -> void:
	var nm: String = brand.get("name", "")
	var a := _c("logo")
	var b := _c("second")
	var dark := Color("1f1c1a")
	var stamp := UiTheme.stamp_font()
	var slab := UiTheme.slab_font(true)
	var round := UiTheme.hud_font(true)
	match String(brand.get("style", "hand")):
		"tall":          # tall, tight letters, the first one bigger
			var f := _cut(slab, 1.3, 0.0, -2)
			var w := sz.x * 0.24
			_word(self, f, nm.left(1), c + Vector2(-sz.x * 0.5 + w * 0.5, sz.y * 0.02), Vector2(w, sz.y * 0.94), a)
			_word(self, f, nm.substr(1), c + Vector2(w * 0.5, sz.y * 0.10), Vector2(sz.x - w - 2, sz.y * 0.74), a)
		"split":         # block capitals, red above a line and blue below it
			var f := _cut(stamp, 1.5, 0.0, 1)
			var box := Vector2(minf(sz.x, sz.y * 0.60 * nm.length()), sz.y * 0.86)      # (blocky, not stretched)
			_word(self, f, nm, c, box, a)
			var lower := Control.new()
			lower.clip_contents = true
			lower.position = Vector2(0, c.y + box.y * 0.06)
			lower.size = Vector2(size.x, box.y * 0.5 + 4)
			lower.draw.connect(func():
				lower.draw_rect(Rect2(Vector2.ZERO, lower.size), _c("main"))
				_word(lower, f, nm, c - lower.position, box, b)
				lower.draw_rect(Rect2(c.x - box.x * 0.52, 0, box.x * 1.04, maxf(2.0, sz.y * 0.05)), _c("main")))
			add_child(lower)
		"arched":        # letters that grow toward the ends, under a little crown
			var f := _cut(slab, 0.9)
			var n := nm.length()
			var wide := 0.0
			var ws := []
			for i in n:
				var k := lerpf(0.72, 1.12, pow(absf(i - (n - 1) * 0.5) / ((n - 1) * 0.5), 1.4))
				var cw := (f.get_string_size(nm[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x if nm[i] != " " else 20.0)
				ws.append([cw, k])
				wide += cw
			for pass_i in 2:
				var x := c.x - sz.x * 0.5
				for i in n:
					var cw: float = ws[i][0] * sz.x / wide
					var h: float = sz.y * 0.72 * ws[i][1]
					if nm[i] != " ":
						_word(self, f, nm[i], Vector2(x + cw * 0.5, c.y - sz.y * 0.36 + h * 0.5), Vector2(cw, h), a, [[dark, 14]] if pass_i == 0 else [])
					x += cw
			var y := c.y + sz.y * 0.47
			var r := sz.y * 0.17
			draw_colored_polygon(PackedVector2Array([Vector2(c.x - r * 1.5, y), Vector2(c.x - r * 1.8, y - r * 1.3), Vector2(c.x - r * 0.8, y - r * 0.6), Vector2(c.x, y - r * 1.6), Vector2(c.x + r * 0.8, y - r * 0.6), Vector2(c.x + r * 1.8, y - r * 1.3), Vector2(c.x + r * 1.5, y)]), a)
		"burst":         # fat leaning yellow letters bursting out of an oval
			_oval(c, sz * Vector2(0.50, 0.52), b)
			_oval(c, sz * Vector2(0.48, 0.47), _c("paper").darkened(0.12))
			_word(self, _cut(round, 1.6, 0.22, -2), nm, c - Vector2(0, sz.y * 0.06), Vector2(sz.x * 0.66, sz.y * 0.66), a, [[dark, 22]])
		"goop":          # a red oval riding on the dripping name of the stuff
			var f := _cut(round, 1.8, 0.16, -1)
			var gc := c + Vector2(sz.x * 0.04, sz.y * 0.14)
			_word(self, f, brand.get("line", nm), gc, Vector2(sz.x * 0.70, sz.y * 0.62), a, [[dark, 26], [_c("main"), 18]])
			for d in [[-0.20, 0.17], [0.02, 0.24], [0.15, 0.13]]:
				draw_line(gc + Vector2(d[0] * sz.x, sz.y * 0.28), gc + Vector2(d[0] * sz.x, sz.y * (0.28 + d[1])), _c("main"), sz.y * 0.09, true)
				draw_circle(gc + Vector2(d[0] * sz.x, sz.y * (0.28 + d[1])), sz.y * 0.06, _c("main"), true, -1.0, true)
			var oc := c + Vector2(-sz.x * 0.27, -sz.y * 0.33)
			_oval(oc, sz * Vector2(0.21, 0.21), a, -0.12)
			_oval(oc, sz * Vector2(0.20, 0.18), b, -0.12)
			_word(self, _cut(slab, 0.3, 0.18), nm, oc, Vector2(sz.x * 0.31, sz.y * 0.15), a, [], -0.12)
		"pond":          # yellow lettering over a jumping fish
			_fish(c + Vector2(sz.x * 0.36, -sz.y * 0.02), sz.y * 1.0, Color(a, 0.9))
			_word(self, _cut(slab, 0.8), nm, c + Vector2(-sz.x * 0.12, -sz.y * 0.10), Vector2(sz.x * 0.70, sz.y * 0.50), a, [[dark, 12]])
			_say(stamp, "CUSTOM BAITS", c.x - sz.x * 0.12, c.y + sz.y * 0.44, int(sz.y * 0.28), sz.x * 0.6, _c("ink"))
		"rising":        # a round red name climbing to the right, underlined
			_word(self, _cut(round, 1.5, 0.20, -1), nm, c - Vector2(0, sz.y * 0.03), Vector2(sz.x * 0.82, sz.y * 0.62), a, [[Color("f0e6c8"), 12]], -0.13)
			draw_line(c + Vector2(-sz.x * 0.36, sz.y * 0.50), c + Vector2(sz.x * 0.40, sz.y * 0.28), a, sz.y * 0.07, true)
		"claw":          # white capitals and a falcon's three talons
			for k in 3:
				var o := c + Vector2(-sz.x * 0.43 + k * sz.x * 0.062, -sz.y * 0.30 + k * sz.y * 0.03)
				var r := sz.y * 0.62
				draw_colored_polygon(PackedVector2Array([o, o + Vector2(0.20, 0.02) * r, o + Vector2(0.30, 0.45) * r, o + Vector2(0.16, 0.95) * r, o + Vector2(-0.08, 1.22) * r, o + Vector2(0.06, 0.80) * r, o + Vector2(0.10, 0.45) * r]), a)
			_word(self, _cut(slab, 0.9, 0.10), nm, c + Vector2(sz.x * 0.11, 0), Vector2(sz.x * 0.70, sz.y * 0.62), a)
		"ring":          # a leaning name across a gold ring, a bass over it
			var r := minf(sz.x * 0.40, sz.y * 0.5)
			draw_circle(c, r, b, true, -1.0, true)
			draw_circle(c, r * 0.84, _c("main").darkened(0.25), true, -1.0, true)
			draw_arc(c, r * 0.92, 0, TAU, 48, _c("main").darkened(0.2), 1.5, true)
			_fish(c - Vector2(0, r * 0.46), r * 1.15, a)
			_word(self, _cut(slab, 1.2, 0.20), nm, c + Vector2(0, r * 0.24), Vector2(r * 2.1, r * 0.62), a, [[dark, 20]], -0.09)
			_say(stamp, "ORIGINAL", c.x, c.y + r * 0.78, int(r * 0.22), r, b)
		"power":         # two stacked words, the second in green
			var f := _cut(stamp, 1.2, 0.14)
			_word(self, f, nm.left(5), c + Vector2(-sz.x * 0.06, -sz.y * 0.24), Vector2(sz.x * 0.80, sz.y * 0.42), a)
			_word(self, f, nm.substr(5), c + Vector2(sz.x * 0.14, sz.y * 0.26), Vector2(sz.x * 0.52, sz.y * 0.42), b.lightened(0.15))
			for k in 3:
				draw_line(c + Vector2(-sz.x * 0.46 + k * 5, sz.y * (0.12 + k * 0.13)), c + Vector2(-sz.x * 0.16, sz.y * (0.12 + k * 0.13)), b, sz.y * 0.06, true)
		_:
			_say(UiTheme.title_font(), nm, c.x, c.y + sz.y * 0.3, int(sz.y), sz.x, a)


func _hole(x: float, y: float, w := 26.0) -> void:
	draw_circle(Vector2(x, y), w * 0.5, Color("2b251d"), true, -1.0, true)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var f := _font()
	var small := UiTheme.stamp_font()
	var nm: String = res.get("display_name")
	var count: int = res.get("pack_count") if res.get("pack_count") != null else 1
	if kind != "box":
		draw_rect(Rect2(Vector2.ZERO, size), _c("paper"))
	match kind:
		"clam", "blister":
			var head := 116.0 if kind == "clam" else 162.0
			draw_rect(Rect2(0, 0, w, head), _c("main"))
			draw_rect(Rect2(0, head, w, 7), _c("second"))
			_hole(w * 0.5, 24)
			_logo(Vector2(w * 0.5, 67 if kind == "clam" else 100), Vector2(w - 24, 54 if kind == "clam" else 96))
			for k in 8:          # (faint stripes behind the lure)
				draw_line(Vector2(-60 + k * 52, h - 84), Vector2(20 + k * 52, head + 10), Color(_c("second"), 0.13), 14, true)
			var band := _c("second")
			var on := Color("f1ede0") if band.get_luminance() < 0.45 else _c("ink")
			draw_rect(Rect2(0, h - 90, w, 90), band)
			_name(nm, w * 0.5, h - 47, 33, w - 18, on)
			_say(small, weight_text(res.weight_oz) if res is LureData else "", w * 0.5, h - 9, 25, w * 0.5, on)
		"pouch":
			draw_rect(Rect2(0, 0, w, 62), _c("main"))
			_hole(w * 0.5, 30, 28)
			_logo(Vector2(w * 0.5, 113), Vector2(w - 60, 74))
			var win := Rect2(w * 0.08 - 5, h * 0.42 - 4, w * 0.84 + 10, h * 0.49 + 8)
			draw_rect(win, _c("main"))
			draw_rect(win.grow(-5), Color("b9bab2"))             # the foil tray behind the baits
			for k in 9:
				draw_line(Vector2(win.position.x + 10 + k * 44, win.end.y - 6), Vector2(win.position.x + 40 + k * 44, win.position.y + 6), Color(1, 1, 1, 0.22), 9, true)
			_say(f, nm, 16, h - 6, 27, w * 0.6, _c("ink"), false)
			_say(small, "%d PACK" % count, w - 62, h - 6, 26, 110, _c("ink"))
		"jigbag":
			draw_rect(Rect2(0, 0, w, h), _c("main"))
			draw_rect(Rect2(0, 112, w, h - 112), _c("paper"))
			draw_rect(Rect2(0, 108, w, 8), _c("second"))
			_hole(w * 0.5, 17, 22)
			_logo(Vector2(w * 0.5, 70), Vector2(w - 30, 70))
			_say(f, nm, w * 0.5, 149, 33, w - 24, _c("ink"))
			_say(small, "QTY %d" % count, w * 0.5, 184, 28, 120, _c("main"))
		"linebox":
			draw_rect(Rect2(0, 0, w, 56), _c("main").darkened(0.2))
			_hole(w * 0.5, 28, 34)
			_logo(Vector2(w * 0.5, 170), Vector2(w - 20, 212))
			draw_rect(Rect2(0, 286, w, 70), _c("second"))
			_line_print(w * 0.5, 285, w, _c("main").darkened(0.45))
		"spool":
			var c := Vector2(w, h) * 0.5
			draw_rect(Rect2(0, 0, w, h * 0.52), _c("main"))
			draw_rect(Rect2(0, h * 0.52, w, 8), _c("second"))
			_logo(Vector2(c.x, 78), Vector2(210, 84))
			_line_print(c.x, 203, 250, _c("ink"))
		"cup":
			draw_rect(Rect2(6, 6, w - 12, h - 12), _c("second"), false, 3)
			_logo(Vector2(w * 0.5, 38), Vector2(w - 50, 44))
			_say(UiTheme.title_font(), nm, w * 0.5, 98, 40, w - 36, _c("ink"))
			_say(UiTheme.title_font(), "%d" % count, w * 0.5, 138, 32, w, _c("ink"))
		"box":
			draw_rect(Rect2(6, 6, w - 12, h - 12), _c("ink"), false, 5)
			draw_rect(Rect2(15, 15, w - 30, h - 30), _c("ink"), false, 2)
			_logo(Vector2(w * 0.5, 42), Vector2(w - 60, 40))
			_say(UiTheme.title_font(), nm, w * 0.5, 104, 62, w - 50, _c("ink"))
			_say(UiTheme.title_font(), "%d" % count, w * 0.5, 152, 38, w, _c("ink"))
		"waterbag":
			_logo(Vector2(w * 0.5, 26), Vector2(w - 24, 30))
			_say(UiTheme.title_font(), nm, w * 0.5, 74, 34, w - 20, _c("ink"))
			_say(UiTheme.title_font(), "%d" % count, w * 0.5, 114, 30, w, _c("ink"))


## "10 LB" big, then the type and how much is on it.
func _line_print(x: float, y: float, w: float, col: Color) -> void:
	var small := UiTheme.stamp_font()
	_say(small, "%d LB" % int(res.strength_lb), x, y + 40, 44, w - 20, col)
	_say(small, "%s  %d M" % [String(res.line_type).to_upper(), int(GameState.ROLL_M)], x, y + 63, 21, w - 20, col)
