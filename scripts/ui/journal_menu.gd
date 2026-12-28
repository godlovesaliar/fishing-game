class_name JournalMenu
extends MenuBase
## The angler's notebook, opened with L3: in story mode Goals, Rumors, Tips
## and Finds, and always the Fish log, as tabs of one 3D book. The right page lists the
## tab's entries (checked off in pencil when done); the left page is the picked entry,
## with its steps ticked one by one (or the picked fish, with its photo and notes).
## L1 / R1 turn to the next tab, Square pins a goal (it becomes the current goal).

const FISH := "Fish log"

var map_data: MapData
var book: BookView
var tab := 0
var _pages_vp: SubViewport
var _root: Control
var _left: Rect2
var _right: Rect2
var _detail: Control
var _picked := ""
var _focus_memory := {}


func _init() -> void:
	open_sound = "ui_journal_open"
	close_sound = "ui_journal_close"


func title() -> String:
	return "Journal"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


## This book's tabs: the story's, then the fish log (Free Fish: the fish log alone).
func tabs() -> Array:
	return (Story.TABS if Story.active() else []) + [FISH]


func open() -> void:
	Story.unread = false
	tab = clampi(tab, 0, tabs().size() - 1)
	if _root:
		_rebuild()
	await super.open()


## Opens straight to the fish log tab (or another, by name).
func open_at(tab_name: String) -> void:
	tab = maxi(0, tabs().find(tab_name))
	await open()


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
	_pages_vp.gui_focus_changed.connect(func(_c):   # (its own viewport, so the base menu never hears it)
		if visible and Time.get_ticks_msec() > _hush_until:
			Sfx.play("ui_move_01", 0.25))
	_build_pages()
	book = BookView.new()
	book.setup(page_size(), _pages_vp.get_texture())
	book.open_t = 0.0
	book.target = 1.0
	canvas.add_child(book)


## Tabs and pins are ours; the D-pad and Cross go to the pages.
func _input(event: InputEvent) -> void:
	if not visible or _pages_vp == null:
		return
	if event.is_action("ui_cancel") or event.is_action("cancel"):
		return
	if event.is_action_pressed("fish_log"):
		close()
	elif event.is_action_pressed("drag_up"):
		turn(tab + 1)
	elif event.is_action_pressed("drag_down"):
		turn(tab - 1)
	elif event.is_action_pressed("interact"):
		pin_picked()
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pages_vp.push_input(event)
	else:
		return
	get_viewport().set_input_as_handled()


func turn(t: int) -> void:
	tab = wrapi(t, 0, tabs().size())
	_picked = ""
	Sfx.play("ui_page_turn_01", 0.45)
	_hush_until = Time.get_ticks_msec() + 150
	_rebuild()


func pin_picked() -> void:
	if tabs()[tab] != "Goals" or not Story.goal_open(_picked):
		return
	Story.pinned = "" if Story.pinned == _picked else _picked
	Sfx.play("ui_journal_write_01", 0.45)
	_hush_until = Time.get_ticks_msec() + 150
	_rebuild()


func _rebuild() -> void:
	if _root == null:
		return
	var keep := _picked
	for ch in _root.get_children():
		ch.queue_free()
	_detail = null
	_build_pages()
	_picked = keep
	await get_tree().process_frame
	focus_first()


func focus_first() -> void:
	var bs := _root.find_children("*", "Button", true, false)
	if bs.is_empty():
		_show({})
		return
	for b in bs:
		if String(b.get_meta("id", "")) == _picked and _picked != "":
			(b as Button).grab_focus()
			return
	(bs[0] as Button).grab_focus()


func _build_pages() -> void:
	var pages := Paper.journal(_root)
	_left = pages[0]
	_right = pages[1]
	# the tabs across the top of the right page, the open one in red and underlined
	var names := tabs()
	var x := _right.position.x + 10.0
	for i in names.size():
		var on := i == tab
		var l := Paper.text(_root, Vector2(x, _right.position.y + 8), names[i], 10 if on else 9, Paper.RED if on else Paper.INK_SOFT, on)
		var w := l.get_minimum_size().x
		if on:
			var u := ColorRect.new()
			u.color = Paper.RED
			u.mouse_filter = Control.MOUSE_FILTER_IGNORE
			u.position = Vector2(x, _right.position.y + 22)
			u.size = Vector2(w, 1)
			_root.add_child(u)
		x += w + (12.0 if names.size() < 5 else 9.0)
	if names[tab] == FISH:
		_build_fish()
		return
	var list: Array = Story.entries(names[tab])
	var i := 0
	for e in list:
		if i >= 10:
			break
		var done: bool = e.state in ["done", "confirmed", "busted", "applied"]
		var y := Paper.rule_y(_right, i)
		Paper.panel(_root, Rect2(_right.position.x + 8, y - 10, 9, 9), Paper.outline(Paper.INK, 1, 1))
		if done:
			Paper.on_line(_root, _right, i, 8, "x", 11, Paper.RED, true)
		var label: String = e.label
		if e.id == Story.pinned and not done:
			label = "* " + label
		var b := Paper.journal_button(_root, _right, i, 22, 188, label, true, 9, Paper.INK_SOFT if done else Paper.INK)
		b.set_meta("id", e.id)
		if done:   # crossed out in pencil
			var strike := ColorRect.new()
			strike.color = Color(Paper.INK, 0.6)
			strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
			strike.position = Vector2(4, Paper.STEP * 0.55)
			strike.size = Vector2(minf(180.0, b.get_child(0).get_minimum_size().x), 1)
			b.add_child(strike)
		b.focus_entered.connect(func(): _show(e))
		i += 1
	if list.is_empty():
		Paper.on_line(_root, _right, 0, 26, "Nothing yet.", 9, Paper.INK_SOFT)
	var hint := "%s / %s tabs   ·   %s close" % [GameInput.name_of("drag_down"), GameInput.name_of("drag_up"), GameInput.name_of("cancel")]
	if names[tab] == "Goals":
		hint += "   ·   %s pin" % GameInput.name_of("interact")
	Paper.on_line(_root, _right, 11, 22, hint, 7, Paper.INK_SOFT)


func _show(e: Dictionary) -> void:
	if _detail:
		_detail.queue_free()
	_detail = Control.new()
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_detail)
	if e.is_empty():
		Paper.page_title(_detail, _left, tabs()[tab])
		return
	_picked = String(e.id)
	Paper.page_title(_detail, _left, String(e.label))
	var row := 0
	var body := Paper.on_line(_detail, _left, row, 26, String(e.body), 9, Paper.INK, false, 182)
	await get_tree().process_frame
	if not is_instance_valid(body):
		return
	row += maxi(1, body.get_line_count())
	row += 1
	for s in e.steps:
		var y := Paper.rule_y(_left, row)
		Paper.panel(_detail, Rect2(_left.position.x + 26, y - 9, 8, 8), Paper.outline(Paper.INK, 1, 1))
		if s[1]:
			Paper.on_line(_detail, _left, row, 26, "x", 10, Paper.RED, true)
		Paper.on_line(_detail, _left, row, 38, String(s[0]), 9, Paper.INK_SOFT if s[1] else Paper.INK)
		row += 1
	if e.id == Story.pinned:
		Paper.on_line(_detail, _left, 11, 26, "Pinned", 8, Paper.RED, true)



# ------------------------------------------------------------ the fish log tab

## The pond's checklist on the right page (a tick and the best weight once caught,
## "???" until seen); the picked species on the left.
func _build_fish() -> void:
	var right := _right
	var i := 0
	for sp in map_data.species:
		var caught := FishLog.caught_count(sp.id)
		var seen := FishLog.is_seen(sp.id)
		var y := Paper.rule_y(right, i)
		Paper.panel(_root, Rect2(right.position.x + 8, y - 10, 9, 9), Paper.outline(Paper.INK, 1, 1))
		if caught > 0:
			Paper.on_line(_root, right, i, 8, "x", 11, Paper.RED, true)
		var name: String = sp.display_name if (caught > 0 or seen) else "???"
		var b := Paper.journal_button(_root, right, i, 22, 188, name, true, 9, Paper.INK if caught > 0 else Paper.INK_SOFT)
		b.set_meta("id", String(sp.id))
		if caught > 0:
			var e: Dictionary = FishLog.entries[sp.id]
			var w := Paper.text(b, Vector2(120, 0), _lb_oz(float(e.best_weight)), 8, Paper.INK_SOFT)
			Paper._seat(w, Paper.STEP - 2, 8, false)
		if Bounty.extra_for(sp) > 0:   # (what the bait shop wants today)
			var tag := Paper.text(b, Vector2(168, 0), "+$%d" % Bounty.extra_for(sp), 8, Paper.RED, true)
			Paper._seat(tag, Paper.STEP - 2, 8, false)
		b.focus_entered.connect(func(): _show_fish(sp))
		i += 1
	Paper.on_line(_root, right, 10, 26, "%d%% of %s logged." % [int(round(FishLog.completion(map_data) * 100)), map_data.display_name], 8, Paper.RED)
	var hint := "%s close" % GameInput.name_of("cancel")
	if tabs().size() > 1:
		hint = "%s / %s tabs   ·   " % [GameInput.name_of("drag_down"), GameInput.name_of("drag_up")] + hint
	Paper.on_line(_root, right, 11, 22, hint, 7, Paper.INK_SOFT)


func _show_fish(sp: FishSpecies) -> void:
	if _detail:
		_detail.queue_free()
	_detail = Control.new()
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_detail)
	_picked = String(sp.id)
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
