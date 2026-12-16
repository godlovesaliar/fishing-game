extends SceneTree
## Mockups of the redesigned menus, for picking a direction before converting them:
## the bait shop as a catalog of item cards, and the fish log as a journal spread.
##   godot -s tests/ui_mockups.gd      (saves to tests/screenshots/ui_mock_*.png)

const PAPER := Color("efe4c8")
const KRAFT := Color("c9ad7f")
const INK := Color("3a2c22")
const INK_SOFT := Color("6b5646")
const RED := Color("b5473a")
const GOLD := Color("e0a93a")
const RULE := Color(0.45, 0.6, 0.75, 0.35)

var shots_dir := "res://tests/screenshots"


## A hand-drawn style picture of a lure, a bait, or a fish.
class Pic extends Control:
	var kind := ""
	var tint := Color.WHITE

	func _draw() -> void:
		var c := size * 0.5
		var ink := Color("3a2c22")
		match kind:
			"spinner":
				draw_line(c + Vector2(-22, 0), c + Vector2(20, 0), ink, 1.0)
				draw_set_transform(c + Vector2(-8, -1), -0.4, Vector2(1, 0.45))
				draw_circle(Vector2.ZERO, 9, Color("d9d4c7"))
				draw_arc(Vector2.ZERO, 9, 0, TAU, 20, ink, 1.0)
				draw_set_transform(Vector2.ZERO)
				draw_rect(Rect2(c + Vector2(2, -3), Vector2(10, 6)), tint)
				for i in 5:
					draw_line(c + Vector2(12, -2 + i), c + Vector2(20, -4 + i * 2), Color("d84b3a"), 1.0)
			"worm":
				var pts := PackedVector2Array()
				for i in 24:
					var t := i / 23.0
					pts.append(c + Vector2(lerpf(-24, 24, t), sin(t * 7.0) * 6.0))
				draw_polyline(pts, tint, 5.0, true)
				draw_polyline(pts, tint.darkened(0.3), 1.0, true)
			"crank":
				var body := PackedVector2Array([c + Vector2(-18, 0), c + Vector2(-10, -9), c + Vector2(10, -8), c + Vector2(18, -2), c + Vector2(16, 5), c + Vector2(-8, 8)])
				draw_colored_polygon(body, tint)
				draw_polyline(body + PackedVector2Array([body[0]]), ink, 1.0)
				draw_colored_polygon(PackedVector2Array([c + Vector2(16, 3), c + Vector2(26, 8), c + Vector2(24, 11), c + Vector2(14, 6)]), Color(0.85, 0.9, 0.95, 0.8))
				draw_circle(c + Vector2(11, -3), 2.0, Color.WHITE)
				draw_circle(c + Vector2(11, -3), 1.0, ink)
				for x in [-6, 8]:
					draw_line(c + Vector2(x, 8), c + Vector2(x, 13), ink, 1.0)
			"popper":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-16, -5), c + Vector2(12, -8), c + Vector2(12, 8), c + Vector2(-16, 5)]), tint)
				draw_circle(c + Vector2(12, 0), 8.0, tint.darkened(0.15))
				draw_circle(c + Vector2(13, 0), 5.0, tint.darkened(0.45))
				draw_circle(c + Vector2(6, -3), 2.0, Color.WHITE)
				for i in 4:
					draw_line(c + Vector2(-16, -2 + i), c + Vector2(-24, -5 + i * 3), Color("f2f2f2"), 1.0)
			"jig":
				draw_circle(c + Vector2(-8, 0), 6.0, tint)
				for i in 7:
					var a := -0.5 + i * 0.16
					draw_line(c + Vector2(-3, 0), c + Vector2(-3, 0) + Vector2.from_angle(a) * 24.0, Color("f0ebe0"), 1.5)
				draw_circle(c + Vector2(-6, -2), 1.5, ink)
			"crawler":
				for k in 3:
					var pts := PackedVector2Array()
					for i in 16:
						var t := i / 15.0
						pts.append(c + Vector2(lerpf(-20, 20, t), sin(t * 5.0 + k * 2.0) * 7.0 + (k - 1) * 6.0))
					draw_polyline(pts, Color("b06a6a"), 3.0, true)
			"fish":
				var body := PackedVector2Array()
				for i in 20:
					var a := TAU * i / 20.0
					body.append(c + Vector2(cos(a) * size.x * 0.32, sin(a) * size.y * 0.22))
				draw_colored_polygon(body, tint)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-size.x * 0.3, 0), c + Vector2(-size.x * 0.46, -size.y * 0.18), c + Vector2(-size.x * 0.46, size.y * 0.18)]), tint.darkened(0.1))
				draw_polyline(body + PackedVector2Array([body[0]]), ink, 1.0)
				for i in 5:
					var x := c.x - size.x * 0.15 + i * size.x * 0.08
					draw_line(Vector2(x, c.y - size.y * 0.18), Vector2(x - 4, c.y + size.y * 0.05), tint.darkened(0.35), 2.0)
				draw_circle(c + Vector2(size.x * 0.2, -size.y * 0.05), 2.5, Color.WHITE)
				draw_circle(c + Vector2(size.x * 0.2, -size.y * 0.05), 1.3, ink)
				draw_line(c + Vector2(size.x * 0.3, size.y * 0.04), c + Vector2(size.x * 0.22, size.y * 0.06), ink, 1.0)


func _initialize() -> void:
	_run.call_deferred()


func _box(bg: Color, border: Color, w := 1, radius := 2, shadow := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	s.set_corner_radius_all(radius)
	if shadow:
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 2
		s.shadow_offset = Vector2(1, 2)
	return s


func _panel(parent: Control, rect: Rect2, style: StyleBox) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", style)
	parent.add_child(p)
	return p


func _text(parent: Control, pos: Vector2, text: String, size := 9, color := INK, bold := false, width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_override("font", UiTheme.title_font() if bold else UiTheme.body_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", -3)
	if width > 0.0:
		l.custom_minimum_size = Vector2(width, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _pic(parent: Control, rect: Rect2, kind: String, tint: Color) -> void:
	var p := Pic.new()
	p.kind = kind
	p.tint = tint
	p.position = rect.position
	p.size = rect.size
	parent.add_child(p)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	var bg := ColorRect.new()
	bg.color = Color("4b5a4a")
	bg.size = Vector2(480, 270)
	root.add_child(bg)
	var shop := _shop()
	root.add_child(shop)
	await _shot("ui_mock_shop")
	shop.queue_free()
	var log := _journal()
	root.add_child(log)
	await _shot("ui_mock_journal")
	quit()


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(shots_dir.path_join(name + ".png")))


# ------------------------------------------------------------ bait shop catalog

func _shop() -> Control:
	var page := Control.new()
	page.size = Vector2(480, 270)
	# the catalog: kraft-paper cover with a stitched edge, index tabs on top
	var tabs := ["Lures", "Live bait", "Rods & reels", "Line", "Camp & food", "Electronics"]
	var tab_cols := [Color("d8b25a"), Color("9cb87a"), Color("7fa3b8"), Color("c98a6a"), Color("b59ac2"), Color("a9a9a0")]
	var x := 34.0
	for i in tabs.size():
		var w: float = 22.0 + (tabs[i] as String).length() * 4.6
		var on := i == 0
		_panel(page, Rect2(x, 18 if on else 21, w, 18), _box(tab_cols[i] if on else tab_cols[i].darkened(0.25), INK, 1, 3))
		_text(page, Vector2(x + 7, 19 if on else 22), tabs[i], 9, INK, on)
		x += w + 3
	_text(page, Vector2(12, 21), "L1", 8, PAPER, true)
	_text(page, Vector2(x + 4, 21), "R1", 8, PAPER, true)
	_panel(page, Rect2(12, 34, 456, 222), _box(KRAFT, INK, 2, 4, true))
	var inner := _box(Color(0, 0, 0, 0), INK_SOFT, 1, 3)
	inner.draw_center = false
	_panel(page, Rect2(16, 38, 448, 214), inner)
	_text(page, Vector2(26, 40), "Turner Pond Bait Shack", 14, INK, true)
	_text(page, Vector2(26, 58), "Lures   ·   page 1 of 3", 8, INK_SOFT)
	# cash on a paper slip
	_panel(page, Rect2(372, 42, 84, 22), _box(PAPER, INK, 1, 2, true))
	_text(page, Vector2(380, 45), "Cash  $719", 10, Color("3f6b3a"), true)

	var items := [
		["Inline Spinner", 5, "spinner", Color("c9b27a"), "Have 2", "shallow"],
		["Texas-Rig Worm x5", 5, "worm", Color("5d3f6b"), "Have 5", "weedless"],
		["Squarebill Crank", 8, "crank", Color("d6a43c"), "Have 0", "cover"],
		["Chug Popper", 7, "popper", Color("e8e1cc"), "Have 0", "topwater"],
		["Marabou Jig x3", 4, "jig", Color("e9e2d2"), "Have 0", "crappie"],
		["Nightcrawlers x12", 3, "crawler", Color.WHITE, "Have 11", "live"],
	]
	for i in items.size():
		var it: Array = items[i]
		var col := i % 3
		var row := i / 3
		var r := Rect2(26 + col * 112, 70 + row * 84, 104, 78)
		var sel := i == 2
		_panel(page, r, _box(PAPER, GOLD if sel else INK, 3 if sel else 1, 3, true))
		# picture window
		_panel(page, Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12, 40)), _box(Color("cfe0dc"), INK_SOFT, 1, 2))
		_pic(page, Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12, 40)), it[2], it[3])
		_text(page, r.position + Vector2(6, 47), it[0], 9, INK, true)
		_text(page, r.position + Vector2(6, 60), "%s  ·  %s" % [it[4], it[5]], 7, INK_SOFT, false, 92)
		# price tag
		var tag := Rect2(r.position + Vector2(r.size.x - 30, 2), Vector2(28, 14))
		_panel(page, tag, _box(RED, INK, 1, 2))
		_text(page, tag.position + Vector2(4, 0), "$%d" % it[1], 9, PAPER, true)
	# the selected item, written up on a slip beside the cards
	var slip := Rect2(366, 72, 90, 168)
	_panel(page, slip, _box(PAPER, INK, 1, 2, true))
	for k in 12:
		var ln := ColorRect.new()
		ln.color = RULE
		ln.position = slip.position + Vector2(4, 30 + k * 11)
		ln.size = Vector2(slip.size.x - 8, 1)
		page.add_child(ln)
	_text(page, slip.position + Vector2(6, 4), "Squarebill Crank", 10, INK, true, 80)
	_text(page, slip.position + Vector2(6, 30), "Bounces off rocks and wood without snagging. Bass in cover can't leave it alone.\n\n3/8 oz · treble hooks\nRuns 2-4 ft", 8, INK, false, 80)
	_panel(page, Rect2(slip.position + Vector2(6, 146), Vector2(78, 16)), _box(Color("3f6b3a"), INK, 1, 3))
	_text(page, slip.position + Vector2(14, 148), "(X) Buy  $8", 8, PAPER, true)
	_text(page, Vector2(26, 238), "D-pad: pick   ·   L1 / R1: turn the page   ·   (O) close", 7, INK_SOFT)
	return page


# ------------------------------------------------------------ fish log journal

func _journal() -> Control:
	var page := Control.new()
	page.size = Vector2(480, 270)
	# leather cover behind a two-page spread
	_panel(page, Rect2(14, 14, 452, 244), _box(Color("5a3b2a"), Color("2c1c14"), 2, 6, true))
	var left := Rect2(22, 20, 216, 232)
	var right := Rect2(242, 20, 216, 232)
	for pg in [left, right]:
		_panel(page, pg, _box(PAPER, Color("c8b893"), 1, 2))
		for k in 19:
			var ln := ColorRect.new()
			ln.color = RULE
			ln.position = pg.position + Vector2(4, 30 + k * 11)
			ln.size = Vector2(pg.size.x - 8, 1)
			page.add_child(ln)
		var margin := ColorRect.new()
		margin.color = Color(0.8, 0.3, 0.3, 0.45)
		margin.position = pg.position + Vector2(20, 2)
		margin.size = Vector2(1, pg.size.y - 4)
		page.add_child(margin)
	var spine := ColorRect.new()
	spine.color = Color(0, 0, 0, 0.25)
	spine.position = Vector2(238, 20)
	spine.size = Vector2(4, 232)
	page.add_child(spine)

	# left page: the species, with a taped-in sketch
	_text(page, left.position + Vector2(26, 4), "Largemouth Bass", 14, INK, true)
	var photo := Rect2(left.position + Vector2(30, 30), Vector2(150, 76))
	var frame := _panel(page, photo, _box(Color("fbf7ec"), Color("b9ab8a"), 1, 1, true))
	frame.rotation = -0.03
	_pic(page, Rect2(photo.position + Vector2(8, 6), Vector2(134, 64)), "fish", Color("7d8f4e"))
	for tp in [Vector2(-6, -4), Vector2(136, -4)]:
		var tape := ColorRect.new()
		tape.color = Color(0.95, 0.9, 0.7, 0.75)
		tape.position = photo.position + tp
		tape.size = Vector2(22, 9)
		tape.rotation = 0.35 if tp.x < 0 else -0.35
		page.add_child(tape)
	var lines := [
		"Best:  4 lb 6 oz,  day 3",
		"Caught:  7      Released:  4",
		"Where:  weed edges, the culvert",
		"Bit on:  worm, squarebill, popper",
		"Likes it warm. Dawn and dusk.",
	]
	for i in lines.size():
		_text(page, left.position + Vector2(26, 118 + i * 22), lines[i], 9, INK)
	_text(page, left.position + Vector2(120, 210), "1 / 6", 8, INK_SOFT)

	# right page: the checklist of the pond
	_text(page, right.position + Vector2(26, 4), "Turner Pond", 14, INK, true)
	var fish := [["Largemouth Bass", true, "4 lb 6 oz"], ["Chain Pickerel", true, "2 lb 1 oz"], ["Black Crappie", true, "14 oz"],
		["Yellow Perch", false, ""], ["Brown Bullhead", true, "1 lb 3 oz"], ["Sunfish", true, "6 oz"], ["Bampy", false, "???"]]
	for i in fish.size():
		var f: Array = fish[i]
		var y: float = right.position.y + 32 + i * 22
		var cb := _panel(page, Rect2(right.position.x + 26, y + 2, 9, 9), _box(Color(0, 0, 0, 0), INK, 1, 1))
		cb.get_theme_stylebox("panel").draw_center = false
		if f[1]:
			_text(page, Vector2(right.position.x + 26, y - 4), "x", 11, RED, true)
		var sel := i == 0
		if sel:
			_panel(page, Rect2(right.position.x + 22, y - 2, 188, 18), _box(Color(0.88, 0.66, 0.23, 0.25), GOLD, 1, 2))
		_text(page, Vector2(right.position.x + 40, y), f[0], 10 if sel else 9, INK if f[1] else INK_SOFT, sel)
		_text(page, Vector2(right.position.x + 150, y + 1), f[2], 8, INK_SOFT)
	_text(page, right.position + Vector2(26, 196), "5 of 7 species.  Bampy is still out there.", 8, RED)
	_text(page, right.position + Vector2(26, 212), "D-pad: pick   ·   (O) close", 7, INK_SOFT)
	return page
