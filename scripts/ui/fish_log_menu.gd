class_name FishLogMenu
extends MenuBase
## The fish log as a journal: the right page is the pond's checklist, the left page the
## picked species, with a taped-in picture once you've caught one (a dark shape if only
## seen) and your notes: best catch, how many, the lure, the day you first caught one.

var map_data: MapData
var _left: Rect2
var _detail: Control


func title() -> String:
	return "Fish Log"


func page_size() -> Vector2:
	return Vector2(452, 240)


func build() -> void:
	var pages := Paper.journal(canvas)
	_left = pages[0]
	var right: Rect2 = pages[1]
	Paper.text(canvas, right.position + Vector2(26, 4), map_data.display_name, 14, Paper.INK, true)
	var y := right.position.y + 30.0
	for sp in map_data.species:
		var caught := FishLog.caught_count(sp.id)
		var seen := FishLog.is_seen(sp.id)
		var box := Paper.panel(canvas, Rect2(right.position.x + 8, y + 4, 9, 9), Paper.outline(Paper.INK, 1, 1))
		if caught > 0:
			Paper.text(canvas, box.position + Vector2(0, -6), "x", 11, Paper.RED, true)
		var name: String = sp.display_name if (caught > 0 or seen) else "???"
		var b := Paper.line_button(canvas, Rect2(right.position.x + 22, y, 188, 18), name)
		b.add_theme_color_override("font_color", Paper.INK if caught > 0 else Paper.INK_SOFT)
		b.add_theme_color_override("font_focus_color", Paper.INK)
		if caught > 0:
			var e: Dictionary = FishLog.entries[sp.id]
			Paper.text(b, Vector2(120, 3), _lb_oz(float(e.best_weight)), 8, Paper.INK_SOFT)
		b.focus_entered.connect(func(): _show(sp))
		y += 22.0
	Paper.text(canvas, right.position + Vector2(26, 190), "%d%% of the pond logged." % int(round(FishLog.completion(map_data) * 100)), 8, Paper.RED)
	Paper.text(canvas, right.position + Vector2(26, 206), "%s pick   ·   %s close" % [GameInput.name_of("move"), GameInput.name_of("cancel")], 7, Paper.INK_SOFT)


func _show(sp: FishSpecies) -> void:
	if _detail:
		_detail.queue_free()
	_detail = Control.new()
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_detail)
	var caught := FishLog.caught_count(sp.id)
	var seen := FishLog.is_seen(sp.id)
	var at := _left.position
	Paper.text(_detail, at + Vector2(26, 4), sp.display_name if (caught > 0 or seen) else "???", 14, Paper.INK, true)
	var photo := Rect2(at + Vector2(30, 30), Vector2(150, 76))
	if caught > 0 or seen:
		Paper.taped_photo(_detail, photo, sp)
		if caught == 0:   # seen underwater but not caught: just a dark shape
			var pic := _detail.find_children("*", "ItemView", true, false)
			if not pic.is_empty():
				(pic[0] as CanvasItem).modulate = Color(0, 0, 0, 0.85)
	else:
		Paper.panel(_detail, photo, Paper.outline(Paper.INK_SOFT, 1, 1))
		Paper.text(_detail, photo.position + Vector2(66, 24), "?", 20, Paper.INK_SOFT, true)
	var lines: Array = []
	if caught > 0:
		var e: Dictionary = FishLog.entries[sp.id]
		var badge := FishLog.badge(sp)
		lines = [
			"Best:  %s,  %.1f in" % [_lb_oz(float(e.best_weight)), float(e.best_length)],
			"Caught:  %d%s" % [caught, ("      " + badge) if badge != "" else ""],
			"Bit on:  %s" % e.best_lure,
			"First caught on day %d" % int(e.first_day),
		]
		var notes := Paper.text(_detail, at + Vector2(26, 116 + lines.size() * 16), sp.log_notes, 8, Paper.INK_SOFT, false, 180)
		notes.max_lines_visible = 3
	elif seen:
		lines = ["Seen underwater, not caught yet.", "Try different baits and times."]
	else:
		lines = ["Not seen yet."]
	for i in lines.size():
		Paper.text(_detail, at + Vector2(26, 114 + i * 16), lines[i], 9, Paper.INK)


static func _lb_oz(w: float) -> String:
	var lb := int(floor(w))
	var oz := int(round((w - lb) * 16.0))
	if oz == 16:
		lb += 1
		oz = 0
	return "%d lb %d oz" % [lb, oz]
