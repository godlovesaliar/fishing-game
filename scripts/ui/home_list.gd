class_name HomeList
extends MenuBase
## The short lists you get from the furniture at home: when to wake, what's in the chest,
## which rods hang on the pegs, what to build. A sheet of paper at the side, so the room
## stays in view. `fill` gives the page each time it's drawn:
##   {"title", "notes": [text], "rows": [{"head": text} or {"label", "right", "ok", "act": Callable}]}
## An "act" that returns true closes the list.

const W := 196.0
const ROW := 13.0

var fill: Callable
var _keep := 0


func _init() -> void:
	open_sound = "ui_select"


func show_page(f: Callable) -> void:
	fill = f


func page_size() -> Vector2:
	return Vector2(W, 226)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2(480 - W - 14, 16)


func build() -> void:
	var page: Dictionary = fill.call()
	var notes: Array = page.get("notes", [])
	var rows: Array = page.rows
	var top := 26.0
	var h := minf(top + notes.size() * 10.0 + rows.size() * ROW + 12.0, page_size().y)
	Paper.panel(canvas, Rect2(0, 0, W, h), Paper.box(Paper.PAGE, Color(0, 0, 0, 0), 0, 1, true))
	Paper.text(canvas, Vector2(12, 6), page.title, 12, Paper.INK, true)
	for n in notes:
		Paper.text(canvas, Vector2(12, top - 3.0), n, 8, Paper.INK_SOFT)
		top += 10.0
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(8, top)
	scroll.size = Vector2(W - 14, h - top - 6.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	canvas.add_child(scroll)
	var list := Control.new()
	list.custom_minimum_size = Vector2(W - 22, rows.size() * ROW)
	scroll.add_child(list)
	for i in rows.size():
		var r: Dictionary = rows[i]
		if r.has("head"):
			Paper.text(list, Vector2(4, i * ROW + 1), r.head, 8, Paper.INK_SOFT, true)
			continue
		var ok: bool = r.get("ok", true)
		var b := Paper.line_button(list, Rect2(0, i * ROW, W - 22, ROW), r.label, ok)
		var right := Paper.text(b, Vector2(0, 1), String(r.get("right", "")), 8, Paper.INK_SOFT)
		right.size = Vector2(W - 28, ROW)
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.pressed.connect(func():
			if r.act.call() == true:
				close()
			else:
				refresh())
