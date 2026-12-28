class_name HelpMenu
extends MenuBase
## The pause menu, in the same look as the main menu (TitleScreen): a small ruled card
## taped down on the left over the paused pond, with the choices written on it. Nothing
## else shows until you pick something: Controls turns the card to the button list,
## Options to the settings (the main menu's, plus the look); Circle / Esc turns it back.
## On an option, Cross or Left / Right changes its value.

signal request(what: String)   # "journal", "fish_log", "look", "angler", "menu", "quit"

const CARD := Vector2(26, 100)  # where the card sits (as the title screen's)
const W := 176.0
const RULE0 := 18.0
const STEP := Paper.STEP

var view_text := ""   # the current look, e.g. "painterly": set by main before opening
var page := "main"
var _focus_memory := {}


func _init() -> void:
	own_clicks = true
	open_action = "help"


func title() -> String:
	return "Paused"


## How many lines each of the two columns of the button list takes.
func _col_rows() -> int:
	return ceili((_rows().size() - 1) / 2.0)


func page_size() -> Vector2:
	if page == "controls":   # (too many buttons for one column: two, and Back under them)
		return Vector2(W * 2.0, RULE0 + (_col_rows() + 1) * STEP + 12.0)
	return Vector2(W, RULE0 + (_rows().size() + (0 if page == "main" else 1) - 1) * STEP + 12.0)


func open() -> void:
	page = "main"
	await super.open()


func _layout() -> void:
	reset_size()
	size = get_combined_minimum_size()
	position = Vector2(CARD.x, clampf(CARD.y, 10.0, 262.0 - size.y))   # (the long controls card moves up to fit)
	_add_backdrop()


func _rows() -> Array:
	if page == "controls":
		var out: Array = []
		var rows := [
			["Walk / sprint", ["move", "jog"]],
			["Camera", ["cam_left"]],
			["Cast, reel (rod out)", ["cast"]],
			["Drive (rod stowed)", ["throttle"]],
			["Set the hook", ["hookset"]],
			["Hold the rod (fish on)", ["rod_hold"]],
			["Drag - / + (fishing)", ["drag_down", "drag_up"]],
			["Use, rod out, stow rod", ["interact"]],
			["In / out of a boat", ["interact_hold"]],
			["Move heavy things", ["haul"]],
			["Switch between things", ["pick"]],
			["Tackle box", ["tackle"]],
			["Pack", ["pack"]],
			["Swap rod", ["swap_rod"]],
			["Journal", ["fish_log"]],
			["Map", ["map"]],
			["Camp", ["camp"]],
			["Headlamp", ["lamp"]],
			["Truck horn", ["horn"]],
		]
		for r in rows:
			var names: PackedStringArray = []
			for a in r[1]:
				names.append(GameInput.words_for(a))
			out.append([r[0], null, " / ".join(names)])
		out.append(["Back", func(): _turn("main")])
		return out
	if page == "options":
		var out: Array = []
		for o in Settings.OPTIONS:
			var key: String = o[1]
			out.append([o[0], func(): _change(key, 1, true), Settings.value_text(key), key])
		out.append(["Look", func(): request.emit("look"), view_text, "look"])
		out.append(["Back", func(): _turn("main")])
		return out
	var opts := [
		["Back to fishing", func(): close()],
		["Options", func(): _turn("options")],
		["Controls", func(): _turn("controls")],
		["Energy and hunger", func(): Camp.set_enabled(not Camp.enabled); _turn("main"), "on" if Camp.enabled else "off"],
		["Change angler", func(): request.emit("angler")],
		["Main menu", func(): request.emit("menu")],
		["Save and quit", func(): request.emit("quit")],
	]
	if GameState.free_fish:
		opts.remove_at(3)   # Free Fish has no energy or hunger
	return opts


func build() -> void:
	var c := canvas
	var r := Rect2(Vector2.ZERO, page_size())
	Paper.panel(c, r, Paper.box(Paper.PAGE, Color("b9ad8f"), 1, 2, true))
	Paper.ruled(c, r, RULE0, STEP)
	for tp in [Vector2(-8, -5), Vector2(r.size.x - 16, -5)]:
		var tape := ColorRect.new()
		tape.color = Color(0.95, 0.9, 0.7, 0.75)
		tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tape.position = tp
		tape.size = Vector2(24, 9)
		tape.rotation = 0.35 if tp.x < 0 else -0.35
		c.add_child(tape)
	var pg := Rect2(0, RULE0 - Paper.LINE0 - STEP, W, r.size.y)
	# the current goal, pencilled under the card (story mode)
	if page == "main" and Story.active() and Story.current_goal() != "":
		var g := Paper.text(c, Vector2(6, r.size.y + 6), "Goal: " + Story.goal_label(Story.current_goal()), 9, UiTheme.TEXT, true)
		g.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		g.add_theme_constant_override("shadow_offset_y", 1)
	var first := 0
	if page != "main":
		Paper.on_line(c, pg, 0, 24, page.capitalize(), 13, Paper.INK, true)
		first = 1
	var buttons: Array = []
	var rows := _rows()
	for i in rows.size():
		var row: Array = rows[i]
		if row[1] == null:   # a line of the controls list: the action, then its button
			var n := _col_rows()
			var left := W * floorf(float(i) / n)
			Paper.on_line(c, pg, first + i % n, left + 24, row[0], 8, Paper.INK)
			var k := Paper.on_line(c, pg, first + i % n, 0, row[2], 8, Paper.INK, true)
			k.add_theme_font_override("font", UiTheme.stamp_font())
			k.position.x = left + W - 10 - k.get_minimum_size().x
			continue
		var b := Paper.journal_button(c, pg, first + (_col_rows() if page == "controls" else i), 22, W - 30, row[0])
		if row.size() > 2 and String(row[2]) != "":
			var v := Paper.text(b, Vector2.ZERO, String(row[2]), 8, Paper.INK_SOFT)
			v.position = Vector2(b.size.x - 4 - v.get_minimum_size().x, 3)
		if row.size() > 3:
			b.set_meta("opt", row[3])
		var cb: Callable = row[1]
		b.pressed.connect(func():
			_focus_memory[page] = buttons.find(b)
			Sfx.play("ui_select_01", 0.35)
			cb.call())
		buttons.append(b)
	for i in buttons.size():   # up / down wrap round the card
		var b: Button = buttons[i]
		b.focus_neighbor_top = b.get_path_to(buttons[(i - 1 + buttons.size()) % buttons.size()])
		b.focus_neighbor_bottom = b.get_path_to(buttons[(i + 1) % buttons.size()])
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()


func focus_first() -> void:
	var b := _buttons()
	if not b.is_empty():
		b[clampi(_focus_memory.get(page, 0), 0, b.size() - 1)].grab_focus()


func _change(key: String, dir: int, wrap := false) -> void:
	if key == "look":
		request.emit("look")   # (main changes it and refreshes the card)
		return
	Settings.change(key, dir, wrap)
	refresh()


func _turn(p: String) -> void:
	page = p
	await super.open()


func refresh() -> void:
	await super.open()


## Left / Right on an option change its value (read here, before the GUI uses them to
## move focus).
func _input(event: InputEvent) -> void:
	if not visible or page != "options":
		return
	var f := get_viewport().gui_get_focus_owner()
	if not (f is Button and is_ancestor_of(f) and f.has_meta("opt")):
		return
	var dir := GameInput.nav_dir(event).x
	if event.is_echo():
		dir = 0
	elif GameInput.is_stick_x(event):
		get_viewport().set_input_as_handled()
	if dir != 0:
		get_viewport().set_input_as_handled()
		_focus_memory[page] = _buttons().find(f)
		_change(f.get_meta("opt"), dir)


func _unhandled_input(event: InputEvent) -> void:
	if visible and page != "main" and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_turn("main")
		return
	super._unhandled_input(event)
