class_name TackleMenu
extends MenuBase
## The tackle box, as a real box on your lap (TackleBoxView): it opens when the menu
## does, lures sit in the compartments of the cantilever trays, live bait in the well at
## the bottom. Moving down into the lower trays or the well lifts the trays further out
## to get at them. The chosen compartment gets a pencil ring and its lure lifts out.
## Beside the box is the rod in your hand as it's rigged (RodSetupView), with a card of its
## parts: rod, reel, line, wire leader, bobber depth and knot. Triangle goes between the box
## and the rod. On the rod, up / down picks a part and left / right flips through what you
## could have there; line only goes on with Cross, since the old line is lost.

## (the same order as TackleBoxView's trays)
enum { FAR_UPPER, FAR_LOWER, NEAR_LOWER, NEAR_UPPER }
## Rows of compartments, top of the screen to the bottom: [tray (-1 = well), row].
const ROWS := [[FAR_UPPER, 0], [FAR_UPPER, 1], [FAR_LOWER, 0], [FAR_LOWER, 1], [-1, 0],
	[NEAR_LOWER, 1], [NEAR_LOWER, 0], [NEAR_UPPER, 1], [NEAR_UPPER, 0]]
## The order lures fill the trays in: nearest and easiest to reach first.
const FILL := [[NEAR_UPPER, 0], [NEAR_UPPER, 1], [FAR_UPPER, 0], [FAR_UPPER, 1],
	[NEAR_LOWER, 0], [NEAR_LOWER, 1], [FAR_LOWER, 0], [FAR_LOWER, 1]]

const BOX_SHIFT := -26.0
const SETUP_AT := Vector2(212, 4)
const SETUP_SIZE := Vector2(150, 250)
const CARD_W := 122.0
const CARD_X := 480.0 - CARD_W - 8.0
const ROW_NAMES := {"rod": "Rod", "reel": "Reel", "line": "Line", "leader": "Wire leader", "depth": "Bobber depth", "knot": "Knot"}
const DEPTH_MIN := 0.5
const DEPTH_MAX := 6.0
const DEPTH_MAX_DEEP := 15.0      # on a lake deeper than 25 ft (Onota)

var view: TackleBoxView
var _spots := {}            # Vector3i -> LureData
var _note: Control
var setup: RodSetupView
var _rows: Array = []       # the rod's parts on the card: "rod", "reel", "line" ...
var _cur := {}              # {"spot": Vector3i} or {"row": index}
var _last_spot := Vector3i(-9, -9, -9)     # where you were in the box
var _line_id: StringName = &""             # the line you're looking at on the line row
var _marks: Control


func _init() -> void:
	open_sound = "ui_tackle_open"
	close_sound = "ui_tackle_close"


func title() -> String:
	return "Tackle Box"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


func build() -> void:
	var c := canvas
	view = TackleBoxView.new()
	view.setup(page_size())
	view.position.x = BOX_SHIFT
	c.add_child(view)
	setup = RodSetupView.new()
	setup.position = SETUP_AT
	setup.setup(SETUP_SIZE)
	c.add_child(setup)
	_spots = spots_for(DB.sorted_lures().filter(func(l): return GameState.lure_count(l.id) > 0))
	for spot in _spots:
		view.place(spot, _spots[spot])
	ShopPacks.bake(self)
	_marks = Control.new()
	_marks.size = page_size()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	c.add_child(_marks)
	_note = Control.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(_note)
	_cur = {}
	for s in _spots:
		if _spots[s].id == GameState.equipped_lure:
			_cur = {"spot": s}
	if _cur.is_empty():
		_cur = {"spot": _spots.keys()[0]} if not _spots.is_empty() else ({"row": 0} if GameState.has_rod() else {})
	_line_id = &""
	view.target = 1.0
	_update()


## Where each of these lures sits in the box: Vector3i -> LureData.
static func spots_for(lures: Array) -> Dictionary:
	var out := {}
	var slots: Array = []
	for f in FILL:
		for col in 4:
			slots.append(Vector3i(f[0], f[1], col))
	var well := 0
	for l in lures:
		if l.is_live_bait:
			if well < 4:
				out[Vector3i(-1, 0, well)] = l
				well += 1
		elif not slots.is_empty():
			out[slots.pop_front()] = l
	return out


func _process(_dt: float) -> void:
	if visible and _marks:
		_marks.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	var dir := GameInput.nav_dir(event)
	if event.is_echo() and dir == Vector2i.ZERO:
		return
	if dir != Vector2i.ZERO:
		var was := _cur
		_move(dir)
		if _cur != was:
			Sfx.play("ui_move_01", 0.25)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_accept"):
		_press()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("tackle"):
		_switch_side()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("drag_down") or event.is_action_pressed("drag_up"):
		GameState.set_drag(GameState.drag + (0.1 if event.is_action_pressed("drag_up") else -0.1))
		_update()
		get_viewport().set_input_as_handled()
		return
	super._unhandled_input(event)


# ------------------------------------------------------------ moving the pencil

func _row_of(spot: Vector3i) -> int:
	for i in ROWS.size():
		if ROWS[i][0] == spot.x and (spot.x < 0 or ROWS[i][1] == spot.y):
			return i
	return -1


func _row_spots(r: int) -> Array:
	var out: Array = []
	for s in _spots:
		if _row_of(s) == r:
			out.append(s)
	out.sort_custom(func(a, b): return a.z < b.z)
	return out


func _move(dir: Vector2i) -> void:
	if _cur.has("row"):
		if dir.y != 0:
			_cur = {"row": clampi(_cur.row + dir.y, 0, _rows.size() - 1)}
			_line_id = &""
		else:
			_flip(dir.x)
		_update()
		return
	var spot: Vector3i = _cur.spot
	var r := _row_of(spot)
	if dir.x != 0:
		var row := _row_spots(r)
		var k := row.find(spot) + dir.x
		if k >= 0 and k < row.size():
			_cur = {"spot": row[k]}
		elif dir.x > 0:
			_switch_side()
	else:
		var rr := r + dir.y
		while rr >= 0 and rr < ROWS.size():
			var row := _row_spots(rr)
			if not row.is_empty():
				var best: Vector3i = row[0]
				for s in row:
					if absi(s.z - spot.z) < absi(best.z - spot.z):
						best = s
				_cur = {"spot": best}
				break
			rr += dir.y
	_update()


## From the box to the rod, or back to the compartment you left.
func _switch_side() -> void:
	if _cur.has("spot"):
		_last_spot = _cur.spot
		_cur = {"row": 0}
	elif not _spots.is_empty():
		_cur = {"spot": _last_spot if _spots.has(_last_spot) else _spots.keys()[0]}
	else:
		return
	_line_id = &""
	Sfx.play("ui_move_01", 0.25)
	_update()


## What a row can be flipped through (ids), and which one it's on.
func _choices(row: String) -> Array:
	match row:
		"rod": return GameState.rod_choices()
		"reel": return GameState.reel_choices()
		"line": return GameState.line_choices()
	return []


func _shown(row: String) -> StringName:
	match row:
		"rod": return GameState.equipped_rod
		"reel": return GameState.reel().id
		"line": return _line_id if _line_id != &"" else GameState.line().id
	return &""


func _flip(way: int) -> void:
	var row: String = _rows[_cur.row]
	match row:
		"rod", "reel", "line":
			var ids := _choices(row)
			if ids.size() < 2:
				return
			var id: StringName = ids[posmod(ids.find(_shown(row)) + way, ids.size())]
			if row == "rod":
				GameState.equip_rod(id)
				setup.refresh(way)
				Sfx.play("ui_equip_rod_01", 0.5)
			elif row == "reel":
				GameState.put_reel(id)
				Sfx.play("ui_equip_rod_01", 0.5)
			else:
				_line_id = id
				Sfx.play("ui_move_01", 0.25)
		"leader":
			GameState.use_leader = not GameState.use_leader
			Sfx.play("ui_select_01", 0.35)
		"depth":
			var was := GameState.bobber_depth_m
			GameState.bobber_depth_m = clampf(was + 0.5 * way, DEPTH_MIN, _depth_max())
			if GameState.bobber_depth_m != was:
				Sfx.play("ui_move_01", 0.25)


func _depth_max() -> float:
	var m: MapData = DB.maps.get(GameState.map_id)
	return DEPTH_MAX_DEEP if m and m.deep else DEPTH_MAX


func _press() -> void:
	if _cur.has("spot"):
		var l: LureData = _spots.get(_cur.spot)
		if l:
			GameState.equip_lure(l.id)
			Sfx.play("ui_equip_lure_01", 0.5)
	else:
		match _rows[_cur.row]:
			"rod", "reel", "leader":
				_flip(1)
			"line":
				var id := _shown("line")
				if _wants_line(id) and GameState.wind_on(id):
					_line_id = &""
					setup.refresh()
					setup.wind()
					Sfx.play("ui_equip_lure_01", 0.5)
			"knot":
				if GameState.knot() < 0.995:
					GameState.retie()
					Sfx.play("ui_equip_lure_01", 0.5)
	_update()


## Can this line go on, and would it change anything? (Not the same line on a full reel.)
func _wants_line(id: StringName) -> bool:
	if not GameState.can_wind(id):
		return false
	return id != GameState.line().id or GameState.spooled_m() < GameState.line_capacity() - 0.5 or GameState.knot() < 0.995


## Re-reads the selection: opens the box as far as it needs to go, moves the ring, and
## shows the rod as it's rigged now.
func _update() -> void:
	_rows.clear()
	if GameState.has_rod():
		_rows.append_array(["rod", "reel", "line"])
		if GameState.leader_id() != &"":
			_rows.append("leader")
		var lure := GameState.lure()
		if lure and lure.uses_bobber:
			_rows.append("depth")
		_rows.append("knot")
	if _cur.has("row") and _rows.is_empty():
		_cur = {}
	if _cur.has("row"):
		_cur.row = clampi(_cur.row, 0, _rows.size() - 1)
	if _cur.has("spot"):
		view.selected = _cur.spot
		if _cur.spot.x < 0 or _cur.spot.x in [FAR_LOWER, NEAR_LOWER]:
			view.target = 2.0
	else:
		view.selected = Vector3i(-9, -9, -9)
	setup.refresh()
	var roll := _shown("line") if _picked() == "line" else &""
	setup.show_roll(DB.line(roll) if roll != &"" and float(GameState.line_rolls.get(roll, 0.0)) >= 1.0 else null)
	_build_cards()


## The rod part the pencil is on ("" in the box).
func _picked() -> String:
	return _rows[_cur.row] if _cur.has("row") else ""


func _card(at: Vector2) -> Array:
	var paper := Paper.panel(_note, Rect2(at, Vector2(CARD_W, 10)), Paper.box(Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	var col := VBoxContainer.new()
	col.position = Vector2(8, 6)
	col.custom_minimum_size = Vector2(CARD_W - 16, 0)
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.add_child(col)
	return [paper, col]


func _build_cards() -> void:
	for ch in _note.get_children():
		ch.queue_free()
	var ink := Gauges.DARK
	var soft := Color("4f463a")
	var w := CARD_W - 16.0
	# what you're looking at
	var about := _card(Vector2(CARD_X, 10))
	var col: VBoxContainer = about[1]
	var l: LureData = _spots.get(_cur.get("spot", Vector3i(-9, -9, -9)))
	var part := _picked()
	if l:
		Paper.text(col, Vector2.ZERO, l.display_name, 11, ink, true, w)
		Paper.text(col, Vector2.ZERO, "x%d%s" % [GameState.lure_count(l.id), "    on line" if l.id == GameState.equipped_lure else ""], 8, soft, true)
		for id in GameState.rods_with(l.id):
			Paper.text(col, Vector2.ZERO, "on %s" % DB.rod(id).display_name, 6, soft, true, w)
		Paper.text(col, Vector2.ZERO, l.description, 7, soft, false, w)
	elif part == "rod":
		Paper.text(col, Vector2.ZERO, GameState.rod().display_name, 11, ink, true, w)
		Paper.text(col, Vector2.ZERO, GameState.rod().description, 7, soft, false, w)
	elif part == "reel":
		Paper.text(col, Vector2.ZERO, GameState.reel().display_name, 11, ink, true, w)
		Paper.text(col, Vector2.ZERO, GameState.reel().description, 7, soft, false, w)
	elif part == "line":
		var id := _shown("line")
		Paper.text(col, Vector2.ZERO, DB.line(id).display_name, 11, ink, true, w)
		if id == GameState.line().id:
			Paper.text(col, Vector2.ZERO, "On reel  %d / %d m" % [int(GameState.spooled_m()), int(GameState.line_capacity())], 8, soft, true)
		var left := float(GameState.line_rolls.get(id, 0.0))
		Paper.text(col, Vector2.ZERO, "On roll  %d m" % int(left), 8, soft, true)
		if left < GameState.fill_m(id) - 0.5:
			Paper.text(col, Vector2.ZERO, "Needs  %d m" % ceili(GameState.fill_m(id)), 8, Paper.RED, true)
	elif _spots.is_empty() and _rows.is_empty():
		Paper.text(col, Vector2.ZERO, "Empty! Visit the bait shop.", 9, ink, true, w)
	else:
		about[0].visible = false
	# the rod, part by part
	var parts := _card(Vector2(CARD_X, 120))
	col = parts[1]
	parts[0].visible = not _rows.is_empty()
	var picked_label: Label
	for i in _rows.size():
		var row: String = _rows[i]
		var s := ""
		match row:
			"rod": s = GameState.rod().display_name
			"reel": s = GameState.reel().display_name
			"line": s = DB.line(_shown("line")).display_name
			"leader": s = "%s  (%d left)" % ["On" if GameState.use_leader else "Off", GameState.gear_count(GameState.leader_id())]
			"depth": s = "%.1f m" % GameState.bobber_depth_m
			"knot": s = "%d%%" % int(round(GameState.knot() * 100.0))
		Paper.text(col, Vector2.ZERO, ROW_NAMES[row], 6, soft)
		var lab := Paper.text(col, Vector2.ZERO, s, 8, ink, true)
		if lab.get_theme_font("font").get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x > w:
			lab.add_theme_font_size_override("font_size", 7)
		if _cur.get("row", -1) == i:
			picked_label = lab
	if GameState.has_rod():
		Paper.text(col, Vector2.ZERO, "Drag  %d%%" % int(round(GameState.drag * 100)), 8, ink, true)
	await get_tree().process_frame
	if not is_instance_valid(col) or not is_instance_valid(about[1]):
		return
	for c in [about, parts]:
		c[0].size = Vector2(CARD_W, c[1].get_combined_minimum_size().y + 12)
	parts[0].position.y = 248.0 - parts[0].size.y
	about[0].rotation = 0.012
	_tape(about[0])
	if picked_label:
		_mark_row(parts[0], col, picked_label)


## Underlines the picked row and, where it can be flipped, points left and right from it.
func _mark_row(paper: Control, col: Control, lab: Label) -> void:
	var tw: float = lab.get_theme_font("font").get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, lab.get_theme_font_size("font_size")).x
	var at := col.position + lab.position
	var u := ColorRect.new()
	u.color = Gauges.DARK
	u.mouse_filter = Control.MOUSE_FILTER_IGNORE
	u.position = at + Vector2(0, lab.size.y - 1)
	u.size = Vector2(minf(tw, CARD_W - 16), 1.2)
	paper.add_child(u)
	var row := _picked()
	var back := _choices(row).size() > 1 or row == "leader"
	var on := back
	if row == "depth":
		back = GameState.bobber_depth_m > DEPTH_MIN
		on = GameState.bobber_depth_m < _depth_max()
	var mid := at.y + lab.size.y * 0.5
	for a in [[back, 4.5, -1.0], [on, CARD_W - 4.5, 1.0]]:
		if a[0]:
			var tri := Polygon2D.new()
			tri.color = Gauges.DARK
			tri.polygon = PackedVector2Array([Vector2(a[2] * 2.2, 0), Vector2(-a[2] * 1.6, -3), Vector2(-a[2] * 1.6, 3)])
			tri.position = Vector2(a[1], mid)
			paper.add_child(tri)


func _tape(paper: Control) -> void:
	var tape := ColorRect.new()
	tape.color = Color(0.86, 0.82, 0.69, 0.75)
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tape.position = Vector2(CARD_W * 0.5 - 16, -5)
	tape.size = Vector2(32, 10)
	tape.rotation = -0.05
	paper.add_child(tape)


func _draw_marks() -> void:
	# the prompts along the bottom
	var pairs := [["move", "pick"]]
	match _picked():
		"":
			pairs.append(["accept", "put on"])
		"line":
			if _wants_line(_shown("line")):
				pairs.append(["accept", "spool on"])
		"knot":
			if GameState.knot() < 0.995:
				pairs.append(["accept", "retie"])
	if GameState.has_rod() and not _spots.is_empty():
		pairs.append(["tackle", "rod" if _cur.has("spot") else "box"])
	pairs.append_array([["drag_down", "Drag -"], ["drag_up", "Drag +"], ["cancel", "close"]])
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	if view:
		view.target = 0.0
	super.close()
