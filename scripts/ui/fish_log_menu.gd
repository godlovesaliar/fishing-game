class_name FishLogMenu
extends MenuBase
## The fish log as a journal: the right page is the pond's checklist, the left page the
## picked species, with a taped-in picture once you've caught one (a dark shape if only
## seen) and your notes: best catch, how many, the lure, the day you first caught one.
## The journal is a 3D book (BookView) that opens on your lap; its pages are drawn live
## in a SubViewport, which gets the D-pad and buttons passed on to it.

var map_data: MapData
var book: BookView
var _left: Rect2
var _detail: Control
var _pages_vp: SubViewport
var _root: Control   # the spread, where the pages are written


func title() -> String:
	return "Fish Log"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


func build() -> void:
	_pages_vp = SubViewport.new()
	_pages_vp.size = Vector2i(BookView.SPREAD * 3.0)
	_pages_vp.size_2d_override = Vector2i(BookView.SPREAD)
	_pages_vp.size_2d_override_stretch = true
	_pages_vp.transparent_bg = false
	_pages_vp.gui_disable_input = false
	_pages_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	canvas.add_child(_pages_vp)
	_root = Control.new()
	_root.size = BookView.SPREAD
	_root.theme = UiTheme.make()
	_pages_vp.add_child(_root)
	_build_pages(_root)
	book = BookView.new()
	book.setup(page_size(), _pages_vp.get_texture())
	book.open_t = 0.0
	book.target = 1.0
	canvas.add_child(book)


## D-pad, stick and Cross go to the pages (their own viewport); Circle closes as usual.
func _input(event: InputEvent) -> void:
	if not visible or _pages_vp == null:
		return
	if event.is_action("ui_cancel") or event.is_action("cancel"):
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pages_vp.push_input(event)
		get_viewport().set_input_as_handled()


func _build_pages(root: Control) -> void:
	var pages := Paper.journal(root)
	_left = pages[0]
	var right: Rect2 = pages[1]
	Paper.page_title(root, right, map_data.display_name)
	var i := 0
	var two_cols := map_data.species.size() > 10   # a long list goes in two columns, or it runs into the notes below
	var per_col := ceili(map_data.species.size() / 2.0) if two_cols else 99
	for sp in map_data.species:
		var row := i % per_col
		var x := 104.0 * (i / per_col)
		var caught := FishLog.caught_count(sp.id)
		var seen := FishLog.is_seen(sp.id)
		var y := Paper.rule_y(right, row)
		Paper.panel(root, Rect2(right.position.x + 8 + x, y - 10, 9, 9), Paper.outline(Paper.INK, 1, 1))
		if caught > 0:
			Paper.on_line(root, right, row, 8 + x, "x", 11, Paper.RED, true)
		var name: String = sp.display_name if (caught > 0 or seen) else "???"
		var b := Paper.journal_button(root, right, row, 22 + x, 88 if two_cols else 188, name, true, 9, Paper.INK if caught > 0 else Paper.INK_SOFT)
		if caught > 0 and not two_cols:   # (the left page has the weight too)
			var e: Dictionary = FishLog.entries[sp.id]
			var w := Paper.text(b, Vector2(120, 0), _lb_oz(float(e.best_weight)), 8, Paper.INK_SOFT)
			Paper._seat(w, Paper.STEP - 2, 8, false)
		b.focus_entered.connect(func(): _show(sp))
		i += 1
	Paper.on_line(root, right, 10, 26, "%d%% of the pond logged." % int(round(FishLog.completion(map_data) * 100)), 8, Paper.RED)
	Paper.on_line(root, right, 11, 26, "%s pick   ·   %s close" % [GameInput.name_of("move"), GameInput.name_of("cancel")], 7, Paper.INK_SOFT)


func _show(sp: FishSpecies) -> void:
	if _detail:
		_detail.queue_free()
	_detail = Control.new()
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_detail)
	var caught := FishLog.caught_count(sp.id)
	var seen := FishLog.is_seen(sp.id)
	Paper.page_title(_detail, _left, sp.display_name if (caught > 0 or seen) else "???")
	var top := Paper.rule_y(_left, -1) + 4.0
	var photo := Rect2(_left.position.x + 30, top, 150, Paper.rule_y(_left, 5) - 4.0 - top)
	if caught > 0 or seen:
		Paper.taped_photo(_detail, photo, sp)
		if caught == 0:   # seen underwater but not caught: just a dark shape
			var pic := _detail.find_children("*", "ItemView", true, false)
			if not pic.is_empty():
				(pic[0] as CanvasItem).modulate = Color(0, 0, 0, 0.85)
	else:
		Paper.panel(_detail, photo, Paper.outline(Paper.INK_SOFT, 1, 1))
		Paper.text(_detail, photo.position + Vector2(68, 20), "?", 20, Paper.INK_SOFT, true)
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
		var notes := Paper.on_line(_detail, _left, 6 + lines.size(), 26, sp.log_notes, 8, Paper.INK_SOFT, false, 184)
		notes.max_lines_visible = 12 - 6 - lines.size()
	elif seen:
		lines = ["Seen underwater, not caught yet.", "Try different baits and times."]
	else:
		lines = ["Not seen yet."]
	for k in lines.size():
		Paper.on_line(_detail, _left, 6 + k, 26, lines[k], 9, Paper.INK)


static func _lb_oz(w: float) -> String:
	var lb := int(floor(w))
	var oz := int(round((w - lb) * 16.0))
	if oz == 16:
		lb += 1
		oz = 0
	return "%d lb %d oz" % [lb, oz]
