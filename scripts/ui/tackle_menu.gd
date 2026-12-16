class_name TackleMenu
extends MenuBase
## The tackle box, as a real box on your lap (TackleBoxView): it opens when the menu
## does, lures sit in the compartments of the cantilever trays, live bait in the well at
## the bottom. Moving down into the lower trays or the well lifts the trays further out
## to get at them. The chosen compartment gets a pencil ring and its lure lifts out.
## A note taped beside the box says what it is and holds the rods, wire leader, bobber
## depth and drag. Gamepad first: the D-pad / stick picks, Cross puts a lure on.

## (the same order as TackleBoxView's trays)
enum { FAR_UPPER, FAR_LOWER, NEAR_LOWER, NEAR_UPPER }
## Rows of compartments, top of the screen to the bottom: [tray (-1 = well), row].
const ROWS := [[FAR_UPPER, 0], [FAR_UPPER, 1], [FAR_LOWER, 0], [FAR_LOWER, 1], [-1, 0],
	[NEAR_LOWER, 1], [NEAR_LOWER, 0], [NEAR_UPPER, 1], [NEAR_UPPER, 0]]
## The order lures fill the trays in: nearest and easiest to reach first.
const FILL := [[NEAR_UPPER, 0], [NEAR_UPPER, 1], [FAR_UPPER, 0], [FAR_UPPER, 1],
	[NEAR_LOWER, 0], [NEAR_LOWER, 1], [FAR_LOWER, 0], [FAR_LOWER, 1]]

var view: TackleBoxView
var _spots := {}            # Vector3i -> LureData
var _note: Control
var _note_lines: Array = [] # [kind, id] for the note's pickable lines: rods, leader, bobber
var _cur := {}              # {"spot": Vector3i} or {"line": index}
var _marks: Control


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
	c.add_child(view)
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
		_cur = {"spot": _spots.keys()[0]} if not _spots.is_empty() else {"line": 0}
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
	if event.is_echo() and not (event.is_action("ui_up") or event.is_action("ui_down") or event.is_action("ui_left") or event.is_action("ui_right")):
		return
	var dir := Vector2i.ZERO
	if event.is_action_pressed("ui_up", true):
		dir = Vector2i.UP
	elif event.is_action_pressed("ui_down", true):
		dir = Vector2i.DOWN
	elif event.is_action_pressed("ui_left", true):
		dir = Vector2i.LEFT
	elif event.is_action_pressed("ui_right", true):
		dir = Vector2i.RIGHT
	if dir != Vector2i.ZERO:
		_move(dir)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_accept"):
		_press()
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
	if _cur.has("line"):
		var i: int = _cur.line
		if dir.y != 0:
			_cur = {"line": clampi(i + dir.y, 0, _note_lines.size() - 1)}
		elif dir.x != 0 and _note_lines[i][0] == "bobber":
			GameState.bobber_depth_m = clampf(GameState.bobber_depth_m + 0.5 * dir.x, 0.5, 6.0)
		elif dir.x < 0 and not _spots.is_empty():
			# back into the box, to the nearest compartment on the right-hand side
			var best: Vector3i = _spots.keys()[0]
			for s in _spots:
				if s.z > best.z or (s.z == best.z and absi(_row_of(s) - 4) < absi(_row_of(best) - 4)):
					best = s
			_cur = {"spot": best}
		_update()
		return
	var spot: Vector3i = _cur.spot
	var r := _row_of(spot)
	if dir.x != 0:
		var row := _row_spots(r)
		var k := row.find(spot) + dir.x
		if k >= 0 and k < row.size():
			_cur = {"spot": row[k]}
		elif dir.x > 0 and not _note_lines.is_empty():
			_cur = {"line": 0}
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


func _press() -> void:
	if _cur.has("spot"):
		var l: LureData = _spots.get(_cur.spot)
		if l:
			GameState.equip_lure(l.id)
	else:
		var line: Array = _note_lines[_cur.line]
		match line[0]:
			"rod":
				GameState.equip_rod(line[1])
			"leader":
				GameState.use_leader = not GameState.use_leader
			"retie":
				GameState.retie()
			"respool":
				GameState.respool()
	_update()


## Re-reads the selection: opens the box as far as it needs to go, moves the ring,
## rewrites the note.
func _update() -> void:
	_note_lines.clear()
	for id in GameState.owned_rods:
		_note_lines.append(["rod", id])
	if GameState.has_gear(&"wire_leader"):
		_note_lines.append(["leader", &""])
	var lure := GameState.lure()
	if lure and lure.uses_bobber:
		_note_lines.append(["bobber", &""])
	_note_lines.append(["retie", &""])
	if GameState.can_respool():
		_note_lines.append(["respool", &""])
	if _cur.has("line"):
		_cur.line = clampi(_cur.line, 0, _note_lines.size() - 1)
	if _cur.has("spot"):
		view.selected = _cur.spot
		if _cur.spot.x < 0 or _cur.spot.x in [FAR_LOWER, NEAR_LOWER]:
			view.target = 2.0
	else:
		view.selected = Vector3i(-9, -9, -9)
	_build_note()


func _build_note() -> void:
	for ch in _note.get_children():
		ch.queue_free()
	var w := 136.0
	var paper := Paper.panel(_note, Rect2(0, 0, w, 10), Paper.box(Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	var col := VBoxContainer.new()
	col.position = Vector2(8, 7)
	col.custom_minimum_size = Vector2(w - 16, 0)
	col.add_theme_constant_override("separation", 1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_child(col)
	var ink := Gauges.DARK
	var soft := Color("4f463a")
	if _spots.is_empty():
		Paper.text(col, Vector2.ZERO, "Empty! Visit the bait shop.", 9, ink, true, w - 16)
	var l: LureData = _spots.get(_cur.get("spot", Vector3i(-9, -9, -9)))
	if l:
		Paper.text(col, Vector2.ZERO, l.display_name, 11, ink, true, w - 16)
		var cnt := "x%d" % GameState.lure_count(l.id)
		if l.id == GameState.equipped_lure:
			cnt += "    on line"
		Paper.text(col, Vector2.ZERO, cnt, 8, soft, true)
		Paper.text(col, Vector2.ZERO, l.description, 7, soft, false, w - 16)
	elif _cur.has("line") and _note_lines[_cur.line][0] == "rod":
		var r := DB.rod(_note_lines[_cur.line][1])
		Paper.text(col, Vector2.ZERO, r.display_name, 11, ink, true, w - 16)
		Paper.text(col, Vector2.ZERO, r.description, 7, soft, false, w - 16)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 5)
	col.add_child(gap)
	Paper.text(col, Vector2.ZERO, "Rods", 9, ink, true)
	for i in _note_lines.size():
		var line: Array = _note_lines[i]
		var picked: bool = _cur.has("line") and _cur.line == i
		var lab: Label
		match line[0]:
			"rod":
				var r := DB.rod(line[1])
				var on: bool = line[1] == GameState.equipped_rod
				var ln := DB.line(GameState.rod_lines.get(line[1], &"mono_6"))
				var rl := DB.reel(GameState.rod_reels.get(line[1], &""))
				if rl == null:
					rl = DB.basic_reel(r.rod_type)
				lab = Paper.text(col, Vector2.ZERO, ("> " if on else "") + r.display_name, 8, ink, on, w - 16)
				var on_reel := "  %d m" % int(GameState.rod_spooled.get(line[1], GameState.line_capacity(line[1])))
				Paper.text(col, Vector2.ZERO, "%s, %s%s" % [rl.display_name if rl else "reel", ln.display_name, on_reel], 6, soft, false, w - 16)
			"leader":
				lab = Paper.text(col, Vector2.ZERO, "Wire leader: %s (%d left)" % ["On" if GameState.use_leader else "Off", int(GameState.gear[&"wire_leader"])], 8, ink, false, w - 16)
			"bobber":
				lab = Paper.text(col, Vector2.ZERO, "Bobber depth  %.1f m" % GameState.bobber_depth_m, 8, ink, true, w - 16)
			"retie":
				lab = Paper.text(col, Vector2.ZERO, "Retie", 8, ink, true, w - 16)
			"respool":
				lab = Paper.text(col, Vector2.ZERO, "Respool", 8, ink, true, w - 16)
		if lab and picked:
			lab.set_meta("picked", true)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 3)
	col.add_child(gap2)
	Paper.text(col, Vector2.ZERO, "Drag %d%%" % int(round(GameState.drag * 100)), 8, ink, true)
	await get_tree().process_frame
	if not is_instance_valid(col):
		return
	paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
	_note.position = Vector2(480 - w - 10, clampf(132 - paper.size.y * 0.5, 8, 250 - paper.size.y))
	_note.rotation = 0.015
	for lab in col.get_children():
		if lab is Label and lab.has_meta("picked"):
			var u := ColorRect.new()
			u.color = Gauges.DARK
			u.mouse_filter = Control.MOUSE_FILTER_IGNORE
			u.position = col.position + lab.position + Vector2(0, lab.size.y - 2)
			var tw: float = lab.get_theme_font("font").get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, lab.get_theme_font_size("font_size")).x
			u.size = Vector2(minf(tw, w - 16), 1.2)
			_note.add_child(u)
	var tape := ColorRect.new()
	tape.color = Color(0.86, 0.82, 0.69, 0.75)
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tape.position = Vector2(w * 0.5 - 16, -5)
	tape.size = Vector2(32, 10)
	tape.rotation = -0.05
	_note.add_child(tape)


func _draw_marks() -> void:
	# the prompts along the bottom
	var pairs := [["move", "pick"], ["accept", "put on"], ["drag_down", "Drag -"], ["drag_up", "Drag +"], ["cancel", "close"]]
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	if view:
		view.target = 0.0
	super.close()
