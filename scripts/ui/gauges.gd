class_name Gauges
extends RefCounted
## Things the angler carries, drawn as the HUD: a wristwatch (time, day, and energy
## and hunger as two arcs round the bezel), a reel whose ring shows line tension, and
## the PlayStation button glyphs. Colors are taken from the pond so they sit in it.

const INK := Color("ece4d0")         # writing straight on the picture
const INK_DIM := Color("d6ccb4")
const SHADOW := Color(0.12, 0.1, 0.08, 0.75)
const DARK := Color("2b261f")
const KRAFT := Color("b9ad8f")
const MOSS := Color("7f9a6c")
const RUST := Color("b06a4e")
const SLATE := Color("7c93a0")
const STRAP := Color("5a4434")
const STEEL := Color("8d8a7e")
const FACE := Color("cfc4a8")
const TRACK := Color(0.17, 0.15, 0.12, 0.45)


## Arc from `a0` to `a1` (radians, clockwise from 12 o'clock).
static func arc(ci: CanvasItem, c: Vector2, r: float, a0: float, a1: float, col: Color, w: float) -> void:
	if absf(a1 - a0) < 0.01:
		return
	ci.draw_arc(c, r, a0 - PI / 2.0, a1 - PI / 2.0, maxi(6, int(absf(a1 - a0) * 12.0)), col, w, true)


static func _hand(ci: CanvasItem, c: Vector2, ang: float, length: float, col: Color, w: float) -> void:
	ci.draw_line(c, c + Vector2(sin(ang), -cos(ang)) * length, col, w, true)


## The wristwatch, centred on `c`. `minutes` is the time of day; `energy` and `fed`
## are 0..1 (negative hides the arcs, as when camping is switched off).
static func watch(ci: CanvasItem, c: Vector2, minutes: float, day: int, energy: float, fed: float, energy_col := MOSS, fed_col := RUST) -> void:
	var r := 13.0
	# strap
	ci.draw_rect(Rect2(c + Vector2(-7, -r - 10), Vector2(14, 11)), STRAP)
	ci.draw_rect(Rect2(c + Vector2(-7, r - 1), Vector2(14, 11)), STRAP)
	for y in [-r - 6.0, r + 5.0]:
		ci.draw_line(c + Vector2(-7, y), c + Vector2(7, y), Color(0, 0, 0, 0.18), 0.6)
	# energy up the left of the bezel, fed up the right, both filling from the bottom
	if energy >= 0.0:
		var span := deg_to_rad(160.0)
		var a_bot := deg_to_rad(190.0)
		arc(ci, c, r + 3.5, a_bot, a_bot + span, TRACK, 2.0)
		arc(ci, c, r + 3.5, a_bot, a_bot + span * clampf(energy, 0.0, 1.0), energy_col, 2.0)
		a_bot = deg_to_rad(170.0)
		arc(ci, c, r + 3.5, a_bot - span, a_bot, TRACK, 2.0)
		arc(ci, c, r + 3.5, a_bot - span * clampf(fed, 0.0, 1.0), a_bot, fed_col, 2.0)
	ci.draw_circle(c, r, STEEL, true, -1.0, true)
	ci.draw_circle(c, r - 2.0, FACE, true, -1.0, true)
	for k in 12:
		var a := TAU * k / 12.0
		var d := Vector2(sin(a), -cos(a))
		var inner := r - (5.0 if k % 3 == 0 else 3.6)
		ci.draw_line(c + d * inner, c + d * (r - 2.6), DARK, 1.0 if k % 3 == 0 else 0.5, true)
	# date window at 3 o'clock
	var font := UiTheme.print_font()   # (printed on the date wheel, not written)
	var win := Rect2(c + Vector2(4.5, -2.8), Vector2(5.5, 5.6))
	ci.draw_rect(win, Color("efe6cf"))
	ci.draw_rect(win, Color(DARK, 0.6), false, 0.4)
	var ds := str(day % 100)
	var fs := 5 if ds.length() == 1 else 4
	ci.draw_string(font, Vector2(win.position.x, win.end.y - 1.0), ds, HORIZONTAL_ALIGNMENT_CENTER, win.size.x, fs, DARK)
	var h := fmod(minutes / 60.0, 12.0)
	_hand(ci, c, TAU * h / 12.0, 6.5, DARK, 1.4)
	_hand(ci, c, TAU * fmod(minutes, 60.0) / 60.0, 9.5, DARK, 0.8)
	ci.draw_circle(c, 1.1, Color("9a5a42"), true, -1.0, true)


## A reel seen side-on: the ring round it is line tension (`frac`, red past
## `red_from`), a tick marks where the drag slips (`mark`), the inner ring is how much
## fight the fish has left (`inner`, negative hides it).
static func reel(ci: CanvasItem, c: Vector2, frac: float, mark: float, red_from: float, inner := -1.0) -> void:
	var r := 22.0
	var span := TAU * 0.92
	var a0 := -span / 2.0
	ci.draw_line(c, c + Vector2(19, -13), Color("5f5a50"), 3.0, true)
	ci.draw_circle(c + Vector2(19, -13), 3.2, Color("4f463a"), true, -1.0, true)
	arc(ci, c, r, a0, a0 + span, Color(0.93, 0.89, 0.8, 0.22), 2.4)
	arc(ci, c, r, a0 + span * red_from, a0 + span, Color("a65e45"), 2.4)
	var f := clampf(frac, 0.0, 1.0)
	var col := INK if f < red_from else Color("e07a5a")
	if f < 0.08:
		col = SLATE   # slack line
	arc(ci, c, r, a0, a0 + span * f, col, 2.4)
	var am := a0 + span * clampf(mark, 0.0, 1.0)
	var dm := Vector2(sin(am), -cos(am))
	ci.draw_line(c + dm * (r - 3.5), c + dm * (r + 3.5), DARK, 1.6, true)
	ci.draw_circle(c, r - 3.5, Color("7d786b"), true, -1.0, true)
	ci.draw_circle(c, r - 7.0, Color("a8a08a"), true, -1.0, true)
	if inner >= 0.0:
		arc(ci, c, r - 9.5, 0.0, TAU, Color(0.17, 0.15, 0.12, 0.3), 1.6)
		arc(ci, c, r - 9.5, 0.0, TAU * clampf(inner, 0.0, 1.0), Color("6f8a5f"), 1.6)
	# the star drag knob, turned with the setting
	var star := PackedVector2Array()
	var turn := mark * PI
	for k in 10:
		var a := turn + TAU * k / 10.0
		var rr := 6.0 if k % 2 == 0 else 2.8
		star.append(c + Vector2(sin(a), -cos(a)) * rr)
	ci.draw_colored_polygon(star, DARK)
	ci.draw_circle(c, 1.4, Color("9a5a42"), true, -1.0, true)


## Just the tension ring of `reel` (for the 3D reel in the fishing view): a thin ring
## of radius `r`, filling with tension, red past `red_from`, a tick at the drag.
static func tension_ring(ci: CanvasItem, c: Vector2, r: float, frac: float, mark: float, red_from: float) -> void:
	var span := TAU * 0.92
	var a0 := PI - span / 2.0   # the gap at the top, where the rod is
	arc(ci, c, r, a0, a0 + span, Color(0.93, 0.89, 0.8, 0.2), 1.6)
	arc(ci, c, r, a0 + span * red_from, a0 + span, Color("a65e45", 0.85), 1.6)
	var f := clampf(frac, 0.0, 1.0)
	var col := INK if f < red_from else Color("e07a5a")
	if f < 0.08:
		col = SLATE   # slack line
	arc(ci, c, r, a0, a0 + span * f, col, 1.8)
	var am := a0 + span * clampf(mark, 0.0, 1.0)
	var dm := Vector2(sin(am), -cos(am))
	ci.draw_line(c + dm * (r - 3.0), c + dm * (r + 3.0), INK, 1.2, true)


## Text on the picture (printed, the HUD's sans), with a soft shadow so it reads on anything.
static func ink(ci: CanvasItem, pos: Vector2, s: String, size := 8, col := INK, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var font := UiTheme.hud_font(bold)
	for o in [Vector2(0.6, 0.8), Vector2(-0.4, 0.8), Vector2(0.6, -0.2)]:
		ci.draw_string(font, pos + o, s, align, width, size, Color(SHADOW, SHADOW.a * col.a))
	ci.draw_string(font, pos, s, align, width, size, col)


## Width of a button glyph for `label` (a PlayStation button name or a key).
static func glyph_width(label: String, size := 7) -> float:
	if label in ["Cross", "Circle", "Square", "Triangle"]:
		return 9.0
	return UiTheme.print_font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 6.0


## A button glyph with its left edge at `pos.x`, centred on `pos.y`; returns its width.
## `held`: a button you hold, filled in light with a dark sign (a press is the outline).
static func glyph(ci: CanvasItem, pos: Vector2, label: String, alpha := 1.0, size := 7, held := false) -> float:
	var edge := Color(INK, alpha)
	var col := Color(DARK, alpha) if held else edge
	var fill := edge if held else Color(0.17, 0.15, 0.12, 0.6 * alpha)
	if label in ["Cross", "Circle", "Square", "Triangle"]:
		var c := pos + Vector2(4.5, 0)
		ci.draw_circle(c, 4.5, fill, true, -1.0, true)
		ci.draw_arc(c, 4.5, 0, TAU, 20, edge, 0.6, true)
		match label:
			"Cross":
				ci.draw_line(c + Vector2(-1.8, -1.8), c + Vector2(1.8, 1.8), col, 0.8, true)
				ci.draw_line(c + Vector2(1.8, -1.8), c + Vector2(-1.8, 1.8), col, 0.8, true)
			"Circle":
				ci.draw_arc(c, 1.9, 0, TAU, 16, col, 0.8, true)
			"Square":
				ci.draw_rect(Rect2(c - Vector2(1.7, 1.7), Vector2(3.4, 3.4)), col, false, 0.8)
			"Triangle":
				ci.draw_polyline(PackedVector2Array([c + Vector2(0, -2.2), c + Vector2(2.1, 1.5), c + Vector2(-2.1, 1.5), c + Vector2(0, -2.2)]), col, 0.8, true)
		return 9.0
	var w := glyph_width(label, size)
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.anti_aliasing = true
	ci.draw_style_box(box, Rect2(pos + Vector2(0, -4.5), Vector2(w, 9)))
	ci.draw_string(UiTheme.print_font(), pos + Vector2(3, 2.4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w


## A row of prompts: glyph then label ([action, label], anything after that is the HUD's).
## Returns the row's width.
static func prompt_row_width(pairs: Array, size := 8) -> float:
	var w := 0.0
	for p in pairs:
		w += glyph_width(GameInput.name_of(p[0])) + 3.0 + UiTheme.hud_font().get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 10.0
	return maxf(0.0, w - 10.0)


static func prompt_row(ci: CanvasItem, pos: Vector2, pairs: Array, alpha := 1.0, size := 8) -> void:
	var x := pos.x
	for p in pairs:
		x += glyph(ci, Vector2(x, pos.y), GameInput.name_of(p[0]), alpha, 7, p[0] in GameInput.HELD) + 3.0
		ink(ci, Vector2(x, pos.y + 2.8), p[1], size, Color(INK, alpha))
		x += UiTheme.hud_font().get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 10.0


## How far along a hold is (0..1), closing round a round button's glyph drawn at `pos`.
static func hold_ring(ci: CanvasItem, pos: Vector2, frac: float) -> void:
	var c := pos + Vector2(4.5, 0)
	ci.draw_arc(c, 6.4, 0, TAU, 28, SHADOW, 2.0, true)
	arc(ci, c, 6.4, 0.0, TAU * clampf(frac, 0.0, 1.0), INK, 1.4)
