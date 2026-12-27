class_name TitleScreen
extends Control
## The main menu, over the live pond: the logo up top, and under it a ruled card,
## taped down, with the choices written on it in Booker's hand. The camera pulls back
## and drifts slowly around the angler while it's up.
##
## Pages (all on the same card): the main list, "I'm goin' fishin'" (the save files; an
## empty one starts a new story, a used one can be continued or erased), Free Fish (pick a lake), Options, Extras and Credits. Cross / Enter picks,
## Circle / Esc goes back a page, Left / Right changes an option's value.
##
## main.gd shows it at start-up and acts on `chosen`.

## what: "continue" (arg: save file), "new" (arg: the empty file to start in), "erased"
## (the file the game has open is gone), "free" (arg: map id), "quit"
signal chosen(what: String, arg: String)

## The logo (a draft: the Summer tackle decal; assets/art/logo_lake_blue.png is the
## Lake blue one). Any PNG with a transparent background works; it's fitted into
## LOGO_RECT keeping its shape. Without one, the name is written out instead.
const LOGO_PATH := "res://assets/art/logo.png"
const LOGO_RECT := Rect2(30, 6, 112, 102)
const CARD := Rect2(26, 114, 176, 128)
const RULE0 := 18.0          # first rule, from the card's top
const STEP := Paper.STEP
const CAM_ZOOM := 15.0       # pulled back while the menu's up
const CAM_DRIFT := 0.035     # radians a second around the angler

var picked := 0              # the save file its page is about
var lakes: Array = []        # [map id, display name] the player has unlocked

var page := "main"
var _card: Control
var _history: Array = []
var _focus_memory := {}      # page -> index of the button last picked there
var _leaving := false


var _hush_until := 0


func _ready() -> void:
	get_viewport().gui_focus_changed.connect(func(c: Control):
		if visible and Time.get_ticks_msec() > _hush_until and is_ancestor_of(c):
			Sfx.play("ui_move_01", 0.25))
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_logo()
	_card = Control.new()
	_card.position = CARD.position
	_card.size = CARD.size
	_card.pivot_offset = CARD.size * 0.5
	_card.rotation = -0.018      # taped on a little crooked
	add_child(_card)
	GameInput.device_changed.connect(func(_p): queue_redraw())
	show_page("main")


# ------------------------------------------------------------ logo

func _build_logo() -> void:
	if ResourceLoader.exists(LOGO_PATH):
		var tr := TextureRect.new()
		tr.texture = load(LOGO_PATH)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.position = LOGO_RECT.position
		tr.size = LOGO_RECT.size
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # (drawn smooth, not pixel-snapped)
		tr.pivot_offset = LOGO_RECT.size * 0.5
		tr.rotation = -0.03
		add_child(tr)
		return
	# placeholder until the logo is drawn: the name in Booker's hand
	var l := Label.new()
	l.text = "Mass Bass"
	l.position = LOGO_RECT.position + Vector2(6, 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", UiTheme.title_font())
	l.add_theme_font_size_override("font_size", 34)
	l.add_theme_color_override("font_color", Paper.PAPER_HI)
	l.add_theme_color_override("font_outline_color", Color(0.12, 0.09, 0.06, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)


# ------------------------------------------------------------ pages

func show_page(p: String, remember := true) -> void:
	if remember and page != p and p != "main":
		_history.append(page)
	if p == "main":
		_history.clear()
	page = p
	for c in _card.get_children():
		_card.remove_child(c)
		c.queue_free()
	var rows: Array = []   # [label, callable or null (coming soon), value text, opt key]
	var heading := ""
	match p:
		"main":
			rows = [
				["I'm goin' fishin'", func(): show_page("files")],
				["Free Fish", func(): show_page("free")],
				["Create a Spot", null],
				["Create an Angler", func(): _open_angler(), _file_name(GameState.file)],
				["Options", func(): show_page("options")],
				["Extras", func(): show_page("extras")],
				["Exit", func(): _choose("quit")],
			]
		"files":
			heading = "I'm goin' fishin'"
			for n in range(1, GameState.FILES + 1):
				rows.append([_file_name(n), func(): _pick_file(n), _file_summary(n)])
			rows.append(["Back", func(): back()])
			if not _focus_memory.has(p):
				_focus_memory[p] = maxi(0, GameState.file - 1)   # (the one you played last)
		"file":
			heading = _file_name(picked)
			if not GameState.file_info(picked).has("damaged"):
				rows.append(["Continue", func(): _choose("continue", str(picked)), _file_summary(picked)])
			rows.append(["Erase", func(): show_page("confirm_erase")])
			rows.append(["Back", func(): back()])
			_focus_memory.erase(p)   # (always opens on Continue)
		"confirm_erase":
			heading = "Erase %s?" % _file_name(picked)
			rows = [
				["Keep save", func(): back()],
				["Erase save", func(): _erase()],
			]
			_focus_memory.erase(p)   # (and this one on Keep)
		"free":
			heading = "Free Fish"
			rows.append(["Season", func(): _change("season", 1), WorldClock.SEASON_NAMES[GameState.free_season], "season"])
			for lk in lakes:
				var id: String = lk[0]
				rows.append([lk[1], func(): _choose("free", id)])
			rows.append(["Back", func(): back()])
		"options":
			heading = "Options"
			for o in Settings.OPTIONS:
				var key: String = o[1]
				rows.append([o[0], func(): _change(key, 1, true), Settings.value_text(key), key])
			rows.append(["Back", func(): back()])
		"extras":
			heading = "Extras"
			rows = [
				["Credits", func(): show_page("credits")],
				["Sound credits", func(): show_page("sound_credits")],
				["Cheats", null],
				["Back", func(): back()],
			]
		"credits":
			rows = [["Back", func(): back()]]
		"sound_credits":
			heading = "Sound credits"
			rows = [["Back", func(): back()]]
	var first := 0
	if heading != "":
		first = 1
	if p == "credits":
		first = 6
	elif p == "sound_credits":
		first = 4
	# the card is cut to fit its lines
	_card.size.y = RULE0 + (first + rows.size() - 1) * STEP + 12.0
	_card.pivot_offset = _card.size * 0.5
	_draw_card()
	if heading != "":
		_write(0, heading, 13, Paper.INK, true)
	if p == "free" and GameState.file > 0:   # (whose gear, cash and angler it uses)
		var whose := Paper.on_line(_card, _page(), 0, 0, _file_name(GameState.file), 8, Paper.INK_SOFT)
		whose.position.x = CARD.size.x - 12 - whose.get_minimum_size().x
	if p == "credits":
		_credits()
	elif p == "sound_credits":
		_sound_credits()
	var buttons: Array = []
	for i in rows.size():
		var r: Array = rows[i]
		var b := _row(first + i, r)
		if b.focus_mode != Control.FOCUS_NONE:
			buttons.append(b)
	_link(buttons)
	if not buttons.is_empty():
		var at: int = clampi(_focus_memory.get(p, 0), 0, buttons.size() - 1)
		_grab.call_deferred(buttons[at])
	queue_redraw()


func _grab(b: Button) -> void:
	if is_instance_valid(b) and b.is_inside_tree():
		_hush_until = Time.get_ticks_msec() + 50   # (put there, not moved there)
		b.grab_focus()


func back() -> void:
	if _history.is_empty():
		return
	Sfx.play("ui_back_01", 0.35)
	show_page(_history.pop_back(), false)


## Create an Angler: the editor takes the screen; the menu comes back when it closes.
func _open_angler() -> void:
	var ed := AnglerEditor.new()
	ed.name = "AnglerEditor"
	visible = false
	ed.closed.connect(func():
		visible = true
		show_page(page, false))
	get_parent().add_child(ed)


func _file_name(n: int) -> String:
	return "File %d" % n if n > 0 else ""


func _file_summary(n: int) -> String:
	var info := GameState.file_info(n)
	if info.is_empty():
		return "Empty"
	return "Damaged" if info.has("damaged") else "Day %d  ·  $%d" % [info.day, info.cash]


func _pick_file(n: int) -> void:
	if GameState.file_info(n).is_empty():
		_choose("new", str(n))
	else:
		picked = n
		show_page("file")


func _erase() -> void:
	GameState.erase_file(picked)
	if picked == GameState.file:
		_choose("erased")   # (the pond behind the menu is that file's: main opens another)
	else:
		_history = ["main"]
		show_page("files", false)


func _choose(what: String, arg := "") -> void:
	if _leaving:
		return
	_leaving = true
	chosen.emit(what, arg)


## Fades the menu away (main zooms the camera back in at the same time).
func leave() -> void:
	_leaving = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.5)
	tw.tween_callback(queue_free)


# ------------------------------------------------------------ the card

func _draw_card() -> void:
	var r := Rect2(Vector2.ZERO, _card.size)
	Paper.panel(_card, r, Paper.box(Paper.PAGE, Color("b9ad8f"), 1, 2, true))
	Paper.ruled(_card, r, RULE0, STEP)
	for tp in [Vector2(-8, -5), Vector2(r.size.x - 16, -5)]:
		var tape := ColorRect.new()
		tape.color = Color(0.95, 0.9, 0.7, 0.75)
		tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tape.position = tp
		tape.size = Vector2(24, 9)
		tape.rotation = 0.35 if tp.x < 0 else -0.35
		_card.add_child(tape)


## The card as a journal "page" for Paper's helpers: rule i is RULE0 + i * STEP down.
func _page() -> Rect2:
	return Rect2(0, RULE0 - Paper.LINE0 - STEP, CARD.size.x, CARD.size.y)


func _write(line: int, s: String, size := 9, color := Paper.INK, bold := false, width := 0.0) -> Label:
	return Paper.on_line(_card, _page(), line, 24, s, size, color, bold, width)


func _row(line: int, r: Array) -> Button:
	var enabled: bool = r[1] != null
	var b := Paper.journal_button(_card, _page(), line, 22, CARD.size.x - 30, r[0], enabled)
	if not enabled:
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var soon := Paper.text(b, Vector2(0, 0), "coming soon", 7, Paper.RED)
		soon.position = Vector2(b.size.x - 4 - soon.get_minimum_size().x, 3)
		return b
	b.pressed.connect(func():
		_focus_memory[page] = _index_of(b)
		Sfx.play("ui_select_01", 0.35)
		r[1].call())
	if r.size() > 2 and String(r[2]) != "":
		var v := Paper.text(b, Vector2.ZERO, String(r[2]), 8, Paper.INK_SOFT)
		v.position = Vector2(b.size.x - 4 - v.get_minimum_size().x, 3)
	if r.size() > 3:
		b.set_meta("opt", r[3])
	return b


func _index_of(b: Button) -> int:
	var i := 0
	for c in _card.get_children():
		if c is Button and c.focus_mode != Control.FOCUS_NONE:
			if c == b:
				return i
			i += 1
	return 0


## Up / down between the rows (skipping the coming-soon ones), wrapping at the ends.
func _link(buttons: Array) -> void:
	for i in buttons.size():
		var b: Button = buttons[i]
		var up: Button = buttons[(i - 1 + buttons.size()) % buttons.size()]
		var dn: Button = buttons[(i + 1) % buttons.size()]
		b.focus_neighbor_top = b.get_path_to(up)
		b.focus_neighbor_bottom = b.get_path_to(dn)
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()
		b.focus_previous = b.get_path_to(up)
		b.focus_next = b.get_path_to(dn)


func _credits() -> void:
	_write(0, "Credits", 13, Paper.INK, true)
	_write(1, "2026 MYSTER-B GAMES", 8, Paper.INK)
	_write(2, "Fonts: Nunito, Barlow Condensed,", 8, Paper.INK_SOFT)
	_write(3, "Zilla Slab (SIL OFL)", 8, Paper.INK_SOFT)
	_write(4, "Animations: Mixamo", 8, Paper.INK_SOFT)
	_write(5, "Made with the Godot Engine", 8, Paper.INK_SOFT)


## The recordings whose licence (CC BY) asks for the maker's name.
func _sound_credits() -> void:
	_write(1, "Bullfrog: foosiemac (CC BY 3.0)", 8, Paper.INK_SOFT)
	_write(2, "Whip-poor-will: kantoesploras (CC BY 4.0)", 7, Paper.INK_SOFT)
	_write(3, "Both from freesound.org, edited", 8, Paper.INK_SOFT)


# ------------------------------------------------------------ options

func _change(key: String, dir: int, wrap := false) -> void:
	if key == "season":
		GameState.free_season = posmod(GameState.free_season + dir, 4)
	else:
		Settings.change(key, dir, wrap)
	var f := get_viewport().gui_get_focus_owner()
	_focus_memory[page] = _index_of(f) if f is Button else 0
	show_page(page, false)


func _unhandled_input(event: InputEvent) -> void:
	if _leaving or not is_visible_in_tree():
		return
	if event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back()


## Left / Right on an option row change its value (read here, before the GUI uses
## them to move focus).
func _input(event: InputEvent) -> void:
	if _leaving or not is_visible_in_tree():
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is Button and f.has_meta("opt"):
		var dir := GameInput.nav_dir(event).x
		if event.is_echo():
			dir = 0
		elif GameInput.is_stick_x(event):
			get_viewport().set_input_as_handled()   # (or the GUI would move focus with it)
		if dir != 0:
			get_viewport().set_input_as_handled()
			var key: String = f.get_meta("opt")
			_change(key, dir)


func _draw() -> void:
	if _leaving:
		return
	var pairs := [["accept", "Select"]]
	if page != "main":
		pairs.append(["cancel", "Back"])
	Gauges.prompt_row(self, Vector2(CARD.position.x + 4, 258), pairs)
