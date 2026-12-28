class_name MenuBase
extends PanelContainer
## A centered, gamepad-navigable panel. Subclasses fill `body` in build().

signal closed

var body: VBoxContainer
var canvas: Control   # for drawn-page menus (page_size() not zero)
var title_label: Label

## What the menu sounds like coming up and going away ("" for silent), and whether its
## buttons make their own noise when pressed. A menu sets its own in _init().
var open_sound := "ui_select"
var close_sound := "ui_back"
var own_clicks := false
## The button that opens this menu, which closes it too (as Circle closes them all).
var open_action := ""
var _hush_until := 0      # (ms) the focus landing on the first button isn't you moving


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_viewport().gui_focus_changed.connect(_on_focus_moved)


func _on_focus_moved(c: Control) -> void:
	if visible and Time.get_ticks_msec() > _hush_until and is_ancestor_of(c):
		Sfx.play("ui_move_01", 0.25)


func open() -> void:
	_hush_until = Time.get_ticks_msec() + 150
	if not visible and open_sound != "":
		Sfx.play_any(open_sound, 0.35)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var page := page_size()
	if page != Vector2.ZERO:
		# a drawn page (catalog, journal, tackle box): build() lays out `canvas` itself
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		canvas = Control.new()
		canvas.custom_minimum_size = page
		add_child(canvas)
		build()
		_click_buttons()
		visible = true
		await get_tree().process_frame
		_layout()
		focus_first()
		return
	var box := VBoxContainer.new()
	add_child(box)
	title_label = UiTheme.label(title(), UiTheme.ACCENT, UiTheme.TITLE_SIZE)
	box.add_child(title_label)
	body = VBoxContainer.new()
	box.add_child(body)
	build()
	_click_buttons()
	var footer := UiTheme.label(GameInput.prompt([["accept", "Select"], ["cancel", "Close"]]), UiTheme.MUTED)
	box.add_child(footer)
	visible = true
	await get_tree().process_frame
	_layout()
	focus_first()


func _click_buttons() -> void:
	if own_clicks:
		return
	for b in find_children("*", "Button", true, false):
		if not b.is_queued_for_deletion():
			b.pressed.connect(func(): Sfx.play("ui_select_01", 0.35))


func _layout() -> void:
	reset_size()
	var sz := get_combined_minimum_size()
	size = sz
	position = (Vector2(480, 270) - sz) * 0.5
	_add_backdrop()


## Behind a drawn page: the game, softened and dimmed, so the page sits in front of it
## like something in your hands.
func _add_backdrop() -> void:
	if canvas == null or canvas.has_node("Backdrop"):
		return
	var dim := ColorRect.new()
	dim.name = "Backdrop"
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.position = -position
	dim.size = Vector2(480, 270)
	var sh := ShaderMaterial.new()
	sh.shader = preload("res://assets/shaders/menu_backdrop.gdshader")
	dim.material = sh
	canvas.add_child(dim)
	canvas.move_child(dim, 0)


func refresh() -> void:
	var f := get_viewport().gui_get_focus_owner()
	var idx := -1
	var buttons := _buttons()
	if f:
		idx = buttons.find(f)
	await open()
	buttons = _buttons()
	if idx >= 0 and idx < buttons.size():
		buttons[idx].grab_focus()


func close() -> void:
	if visible and close_sound != "":
		Sfx.play_any(close_sound, 0.35)
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel") or (open_action != "" and event.is_action_pressed(open_action))):
		get_viewport().set_input_as_handled()
		close()


func focus_first() -> void:
	var b := _buttons()
	if not b.is_empty():
		b[0].grab_focus()


func _buttons() -> Array:
	return find_children("*", "Button", true, false).filter(func(b): return not b.disabled and b.visible and b.focus_mode != Control.FOCUS_NONE and not b.is_queued_for_deletion())


func add_button(text: String, cb: Callable, parent: Control = null, enabled := true) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not enabled
	b.pressed.connect(cb)
	(parent if parent else body).add_child(b)
	return b


func title() -> String:
	return ""


## Non-zero for a menu drawn as a full page (in 480 x 270 canvas units).
func page_size() -> Vector2:
	return Vector2.ZERO


func build() -> void:
	pass
