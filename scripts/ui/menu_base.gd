class_name MenuBase
extends PanelContainer
## A centered, gamepad-navigable panel. Subclasses fill `body` in build().

signal closed

var body: VBoxContainer
var canvas: Control   # for drawn-page menus (page_size() not zero)
var title_label: Label


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func open() -> void:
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
	var footer := UiTheme.label(GameInput.prompt([["accept", "Select"], ["cancel", "Close"]]), UiTheme.MUTED)
	box.add_child(footer)
	visible = true
	await get_tree().process_frame
	_layout()
	focus_first()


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
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel")):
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
