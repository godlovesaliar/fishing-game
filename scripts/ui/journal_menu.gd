class_name JournalMenu
extends MenuBase
## The angler's notebook (story mode): Goals, Rumors, Tips and Finds as tabs of one
## book, on the same 3D journal as the fish log. The right page lists the tab's
## entries (checked off in pencil when done); the left page is the picked entry, with
## its steps ticked one by one. L1 / R1 turn to the next tab, Square pins a goal (it
## becomes the current goal), Triangle opens the fish log.

signal fish_log_requested

var book: BookView
var tab := 0
var _pages_vp: SubViewport
var _root: Control
var _left: Rect2
var _right: Rect2
var _detail: Control
var _picked := ""
var _focus_memory := {}


func title() -> String:
	return "Journal"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


func open() -> void:
	Story.unread = false
	await super.open()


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
	_build_pages()
	book = BookView.new()
	book.setup(page_size(), _pages_vp.get_texture())
	book.open_t = 0.0
	book.target = 1.0
	canvas.add_child(book)


## Tabs, pins and the fish log are ours; the D-pad and Cross go to the pages.
func _input(event: InputEvent) -> void:
	if not visible or _pages_vp == null:
		return
	if event.is_action("ui_cancel") or event.is_action("cancel"):
		return
	if event.is_action_pressed("drag_up"):
		turn(tab + 1)
	elif event.is_action_pressed("drag_down"):
		turn(tab - 1)
	elif event.is_action_pressed("interact"):
		pin_picked()
	elif event.is_action_pressed("tackle"):
		fish_log_requested.emit()
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pages_vp.push_input(event)
	else:
		return
	get_viewport().set_input_as_handled()


func turn(t: int) -> void:
	tab = wrapi(t, 0, Story.TABS.size())
	_picked = ""
	Sfx.play("rod_bail_open_01", 0.3)
	_rebuild()


func pin_picked() -> void:
	if Story.TABS[tab] != "Goals" or not Story.goal_open(_picked):
		return
	Story.pinned = "" if Story.pinned == _picked else _picked
	Sfx.play("rod_bail_close_01", 0.35)
	_rebuild()


func _rebuild() -> void:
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
		if String(b.get_meta("id", "")) == _picked:
			(b as Button).grab_focus()
			return
	(bs[0] as Button).grab_focus()


func _build_pages() -> void:
	var pages := Paper.journal(_root)
	_left = pages[0]
	_right = pages[1]
	# the tabs across the top of the right page, the open one in red and underlined
	var x := _right.position.x + 10.0
	for i in Story.TABS.size():
		var on := i == tab
		var l := Paper.text(_root, Vector2(x, _right.position.y + 8), Story.TABS[i], 10 if on else 9, Paper.RED if on else Paper.INK_SOFT, on)
		var w := l.get_minimum_size().x
		if on:
			var u := ColorRect.new()
			u.color = Paper.RED
			u.mouse_filter = Control.MOUSE_FILTER_IGNORE
			u.position = Vector2(x, _right.position.y + 22)
			u.size = Vector2(w, 1)
			_root.add_child(u)
		x += w + 12.0
	var list: Array = Story.entries(Story.TABS[tab])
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
	var hint := "%s / %s tabs   ·   %s fish log" % [GameInput.name_of("drag_down"), GameInput.name_of("drag_up"), GameInput.name_of("tackle")]
	if Story.TABS[tab] == "Goals":
		hint += "   ·   %s pin" % GameInput.name_of("interact")
	Paper.on_line(_root, _right, 11, 22, hint, 7, Paper.INK_SOFT)


func _show(e: Dictionary) -> void:
	if _detail:
		_detail.queue_free()
	_detail = Control.new()
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_detail)
	if e.is_empty():
		Paper.page_title(_detail, _left, Story.TABS[tab])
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
