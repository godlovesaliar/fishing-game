class_name TackleMenu
extends MenuBase
## The tackle box, open: a tray of compartments, one per lure or bait you own, each
## showing the lure and how many (the one on your line is marked); beside it the rod
## rack, the wire leader, bobber depth for live bait, and the drag.

const COLS := 4
const ROWS := 3
const CELL := Vector2(66, 56)

var _info: Label
var _info_name: Label
var _views: Array = []


func title() -> String:
	return "Tackle Box"


func page_size() -> Vector2:
	return Vector2(452, 240)


func build() -> void:
	var c := canvas
	# the box: moulded plastic, a lid strip with the latch, the tray inside
	Paper.panel(c, Rect2(0, 0, 452, 240), Paper.box(Paper.PLASTIC, Color("22343b"), 2, 8, true))
	Paper.panel(c, Rect2(0, 0, 452, 24), Paper.box(Paper.PLASTIC.lightened(0.12), Color("22343b"), 2, 8))
	Paper.panel(c, Rect2(210, 16, 32, 10), Paper.box(Color("c9c9c2"), Color("22343b"), 1, 2))
	Paper.text(c, Vector2(12, 2), "Tackle Box", 14, Paper.PAPER, true)
	Paper.text(c, Vector2(300, 6), "Drag %d%%   (%s / %s)" % [int(round(GameState.drag * 100)), GameInput.name_of("drag_down"), GameInput.name_of("drag_up")], 8, Paper.PAPER)
	var tray := Rect2(8, 30, COLS * (CELL.x + 4) + 4, ROWS * (CELL.y + 4) + 4)
	Paper.panel(c, tray, Paper.box(Paper.PLASTIC_DARK, Color("22343b"), 1, 4))
	var owned: Array = DB.sorted_lures().filter(func(l): return GameState.lure_count(l.id) > 0)
	_views.clear()
	for i in COLS * ROWS:
		var r := Rect2(tray.position + Vector2(4 + (i % COLS) * (CELL.x + 4), 4 + (i / COLS) * (CELL.y + 4)), CELL)
		if i >= owned.size():
			Paper.panel(c, r, Paper.box(Paper.PLASTIC_DARK.darkened(0.15), Color("22343b"), 1, 3))   # empty compartment
			continue
		var l: LureData = owned[i]
		var on := l.id == GameState.equipped_lure
		var normal := Paper.box(Color("dfe7e4"), Paper.GREEN if on else Color("22343b"), 2 if on else 1, 3)
		var focus := Paper.box(Color("f4f8f6"), Paper.GOLD, 3, 3)
		var b := Paper.button(c, r, normal, focus, "")
		b.set_meta("lure", l.id)
		var v := ItemView.make(l, Vector2(CELL.x - 8, 30))
		v.position = Vector2(4, 4)
		b.add_child(v)
		_views.append(v)
		var nm := Paper.text(b, Vector2(4, 34), l.display_name, 7, Paper.INK, true)
		nm.clip_text = true
		nm.size = Vector2(CELL.x - 8, 10)
		Paper.text(b, Vector2(4, 43), "x%d" % GameState.lure_count(l.id), 7, Paper.INK_SOFT)
		if on:
			Paper.panel(b, Rect2(CELL.x - 30, 44, 28, 10), Paper.box(Paper.GREEN, Paper.INK, 1, 2))
			Paper.text(b, Vector2(CELL.x - 27, 43), "on line", 6, Paper.PAPER, true)
		b.pressed.connect(func(): GameState.equip_lure(l.id); refresh())
		b.focus_entered.connect(func(): _show(l, v))
	if owned.is_empty():
		Paper.text(c, tray.position + Vector2(10, 10), "Empty! Visit the bait shop.", 10, Paper.PAPER, true)

	# the rod rack and settings, on a card in the lid
	var side := Rect2(tray.end.x + 6, 30, 452 - tray.end.x - 14, 202)
	Paper.panel(c, side, Paper.box(Paper.PAPER, Paper.INK, 1, 3, true))
	var y := side.position.y + 3
	Paper.text(c, Vector2(side.position.x + 6, y), "Rods", 10, Paper.INK, true)
	y += 15
	for id in GameState.owned_rods:
		var r := DB.rod(id)
		var on: bool = id == GameState.equipped_rod
		var ln := DB.line(GameState.rod_lines.get(id, &"mono_6"))
		var rl := DB.reel(GameState.rod_reels.get(id, &""))
		if rl == null:
			rl = DB.basic_reel(r.rod_type)
		var b := Paper.line_button(c, Rect2(side.position.x + 3, y, side.size.x - 6, 22), "")
		Paper.text(b, Vector2(4, 0), ("> " if on else "") + r.display_name, 8, Paper.INK, on)
		Paper.text(b, Vector2(10, 10), "%s, %s" % [rl.display_name if rl else "reel", ln.display_name], 6, Paper.INK_SOFT)
		b.pressed.connect(func(): GameState.equip_rod(id); refresh())
		b.focus_entered.connect(func(): _show_text(r.display_name, r.description))
		y += 23
	if GameState.has_gear(&"wire_leader"):
		var lb := Paper.line_button(c, Rect2(side.position.x + 3, y, side.size.x - 6, 14),
			"Wire leader: %s (%d left)" % ["On" if GameState.use_leader else "Off", int(GameState.gear[&"wire_leader"])])
		lb.add_theme_font_size_override("font_size", 8)
		lb.pressed.connect(func(): GameState.use_leader = not GameState.use_leader; refresh())
		y += 15
	var lure := GameState.lure()
	if lure and lure.uses_bobber:
		Paper.text(c, Vector2(side.position.x + 6, y), "Bobber depth  %.1f m" % GameState.bobber_depth_m, 8, Paper.INK, true)
		var minus := Paper.line_button(c, Rect2(side.end.x - 40, y, 17, 13), " -")
		var plus := Paper.line_button(c, Rect2(side.end.x - 21, y, 17, 13), " +")
		minus.pressed.connect(func(): _bobber(-0.5))
		plus.pressed.connect(func(): _bobber(0.5))
		y += 15
	var col := VBoxContainer.new()
	col.position = Vector2(side.position.x + 6, y + 4)
	col.custom_minimum_size = Vector2(side.size.x - 12, 0)
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(col)
	_info_name = Paper.text(col, Vector2.ZERO, "", 9, Paper.INK, true, side.size.x - 12)
	_info = Paper.text(col, Vector2.ZERO, "", 7, Paper.INK_SOFT, false, side.size.x - 12)
	Paper.text(c, Vector2(12, 226), "%s pick   ·   %s put on   ·   %s close" % [GameInput.name_of("move"), GameInput.name_of("accept"), GameInput.name_of("cancel")], 7, Paper.PAPER)


func focus_first() -> void:
	# start on the lure that's on the line
	for b in _buttons():
		if b.get_meta("lure", &"") == GameState.equipped_lure:
			b.grab_focus()
			return
	super.focus_first()


func _show(l: LureData, v: ItemView) -> void:
	for x in _views:
		(x as ItemView).spin = x == v
	_show_text(l.display_name, l.description)


func _show_text(name: String, desc: String) -> void:
	_info_name.text = name
	_info.text = desc


func _bobber(delta: float) -> void:
	GameState.bobber_depth_m = clampf(GameState.bobber_depth_m + delta, 0.5, 6.0)
	refresh()
