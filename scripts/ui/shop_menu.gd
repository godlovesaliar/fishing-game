class_name ShopMenu
extends MenuBase
## The bait shack as a catalog: index tabs for lures, live bait, rods and reels, line
## and leaders, camp gear and trip food, electronics (L1 / R1, or Q / E); pages of item
## cards, each with a picture of the item, its price tag and what you own (D-pad, past
## the last row turns the page); a slip describing the picked item; Cross buys, Circle
## closes. Sell your creel from the button under the slip.

const TABS := ["Lures", "Live bait", "Rods & reels", "Line & leaders", "Camp & food", "Electronics"]

var shop_name := "Bait Shack"
var tab := 0


func title() -> String:
	return shop_name


func page_size() -> Vector2:
	return Vector2(456, 240)


## One entry per thing on the shelf: what it is, what it costs, and how to buy it.
func _entries() -> Array:
	var out := []
	match TABS[tab]:
		"Lures", "Live bait":
			var live: bool = TABS[tab] == "Live bait"
			for l in DB.sorted_lures():
				if l.is_live_bait != live:
					continue
				var nm: String = l.display_name + (" x%d" % l.pack_count if l.pack_count > 1 else "")
				var desc: String = "%s\n\n%s, %s, %s hook, %.2f oz." % [l.description, l.size, l.depth_zone, l.hook, l.weight_oz]
				if live:
					desc = l.description + "\n\nYou can also dig, seine or trap your own (Camp menu)."
				out.append({"res": l, "name": nm, "price": l.price, "have": "Have %d" % GameState.lure_count(l.id),
					"tag": l.depth_zone, "desc": desc, "ok": true, "why": "", "buy": func(): _buy_lure(l)})
		"Rods & reels":
			for r in DB.by_price(DB.rods):
				var owned: bool = r.id in GameState.owned_rods
				out.append({"res": r, "name": r.display_name, "price": r.price, "have": "Rod", "tag": r.rod_type,
					"desc": "%s\n\n%s. Throws %.2f-%.2f oz lures. Power %d%%, sensitivity %d%%. Comes with a basic reel." % [
						r.description, r.rod_type.capitalize(), r.lure_weight_min_oz, r.lure_weight_max_oz, int(r.power * 100), int(r.sensitivity * 100)],
					"ok": not owned, "why": "owned", "buy": func(): _buy_rod(r)})
			for rl in DB.by_price(DB.reels):
				if rl.basic:
					continue
				var fits: bool = rl.reel_type == GameState.rod().rod_type
				var on: bool = GameState.reel().id == rl.id
				var owned_r: bool = rl.id in GameState.owned_reels
				out.append({"res": rl, "name": rl.display_name, "price": 0 if owned_r else rl.price, "have": "Reel", "tag": rl.reel_type,
					"desc": "%s\n\n%s reel. Retrieve x%.2f, drag smoothness %d%%.\nGoes on your %s.%s" % [
						rl.description, rl.reel_type.capitalize(), rl.retrieve_mult, int(rl.drag_quality * 100), GameState.rod().display_name.to_lower(),
						"" if fits else "\nNeeds a %s rod." % rl.reel_type],
					"ok": fits and not on, "why": "on rod" if on else ("wrong rod" if not fits else ""), "buy": func(): _buy_reel(rl)})
		"Line & leaders":
			for ln in DB.by_price(DB.lines):
				var on: bool = GameState.line().id == ln.id
				out.append({"res": ln, "name": ln.display_name, "price": ln.price, "have": "%d lb" % int(ln.strength_lb), "tag": ln.line_type,
					"desc": "%d lb test %s. Visibility %d%%, stretch %d%%.\n\nStronger line is easier for wary fish to see; stretch soaks up surges, braid passes them straight through. Spools your current rod." % [
						int(ln.strength_lb), ln.line_type, int(ln.visibility * 100), int(ln.stretch * 100)],
					"ok": true, "why": "", "buy": func(): _buy_line(ln)})   # (the line on the rod: buys another roll to respool from)
			for g in DB.by_price(DB.gear):
				if g.category == "terminal":
					out.append({"res": g, "name": "%s x%d" % [g.display_name, g.pack_count], "price": g.price,
						"have": "Have %d" % int(GameState.gear.get(g.id, 0)), "tag": "terminal", "desc": g.description,
						"ok": true, "why": "", "buy": func(): _buy_gear(g)})
		"Camp & food":
			for g in DB.by_price(DB.gear):
				if g.category == "camp":
					out.append({"res": g, "name": g.display_name, "price": g.price, "have": "Camp", "tag": "gear", "desc": g.description,
						"ok": not GameState.has_gear(g.id), "why": "owned", "buy": func(): _buy_gear(g)})
			var full := Camp.food_count() >= Camp.food_capacity()
			for f in DB.by_price(DB.food):
				out.append({"res": f, "name": f.display_name, "price": f.price, "have": "Have %d" % int(Camp.food.get(f.id, 0)), "tag": "food",
					"desc": "%s\n\nFills you %d%%, +%d energy.\nPack: %d of %d meals." % [f.description, int(f.fullness), int(f.energy), Camp.food_count(), Camp.food_capacity()],
					"ok": not full, "why": "pack full", "buy": func(): _buy_food(f)})
		"Electronics":
			for g in DB.by_price(DB.gear):
				if g.category == "electronics":
					out.append({"res": g, "name": g.display_name, "price": g.price, "have": "", "tag": "electronics",
						"desc": g.description + "\n\nComing later: a fish finder, and boats.",
						"ok": not GameState.has_gear(g.id), "why": "owned", "buy": func(): _buy_gear(g)})
	return out


const PER_PAGE := 6
const TAB_COLORS := [Color("d8b25a"), Color("9cb87a"), Color("7fa3b8"), Color("c98a6a"), Color("b59ac2"), Color("a9a9a0")]

var page := 0
var _entries_now: Array = []
var _slip_name: Label
var _slip_desc: Label
var _slip_buy: Label
var _views: Array = []


func build() -> void:
	var c := canvas
	# index tabs along the top of the catalog
	var x := 22.0
	for i in TABS.size():
		var name: String = TABS[i]
		var w: float = 20.0 + name.length() * 4.6
		var on := i == tab
		var col: Color = TAB_COLORS[i] if on else (TAB_COLORS[i] as Color).darkened(0.25)
		var tb := Paper.button(c, Rect2(x, 0 if on else 3, w, 18), Paper.box(col, Paper.INK, 1, 3), Paper.box(col.lightened(0.15), Paper.INK, 1, 3), "")
		tb.focus_mode = Control.FOCUS_NONE
		tb.pressed.connect(func(): _set_tab(i))
		Paper.text(tb, Vector2(7, 1), name, 9, Paper.INK, on)
		x += w + 3
	Paper.text(c, Vector2(2, 3), GameInput.name_of("drag_down"), 8, Paper.PAPER, true)
	Paper.text(c, Vector2(x + 3, 3), GameInput.name_of("drag_up"), 8, Paper.PAPER, true)
	# the catalog page: kraft card with a ruled inner edge
	Paper.panel(c, Rect2(0, 16, 456, 224), Paper.box(Paper.KRAFT, Paper.INK, 2, 4, true))
	Paper.panel(c, Rect2(4, 20, 448, 216), Paper.outline(Paper.INK_SOFT, 1, 3))
	Paper.text(c, Vector2(14, 21), shop_name, 14, Paper.INK, true)
	_entries_now = _entries()
	var pages := maxi(1, ceili(_entries_now.size() / float(PER_PAGE)))
	page = clampi(page, 0, pages - 1)
	Paper.text(c, Vector2(14, 39), "%s   ·   page %d of %d" % [TABS[tab], page + 1, pages], 8, Paper.INK_SOFT)
	Paper.panel(c, Rect2(360, 24, 84, 22), Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	Paper.text(c, Vector2(368, 27), "Cash  $%d" % GameState.cash, 10, Paper.GREEN, true)
	# the selected item, written up on a ruled slip
	var slip := Rect2(354, 52, 90, 148)
	Paper.panel(c, slip, Paper.box(Paper.PAPER, Paper.INK, 1, 2, true))
	Paper.ruled(c, slip, 30, 11, false)
	var col := VBoxContainer.new()
	col.position = slip.position + Vector2(5, 3)
	col.custom_minimum_size = Vector2(80, 0)
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(col)
	_slip_name = Paper.text(col, Vector2.ZERO, "", 10, Paper.INK, true, 80)
	_slip_desc = Paper.text(col, Vector2.ZERO, "", 7, Paper.INK, false, 80)
	_slip_buy = Paper.text(c, slip.position + Vector2(5, 134), "", 8, Paper.GREEN, true, 80)
	var n := GameState.creel.size()
	var sell := Paper.button(c, Rect2(354, 204, 90, 18), Paper.box(Paper.PAPER, Paper.INK, 1, 3), Paper.box(Paper.PAPER_HI, Paper.GOLD, 2, 3),
		"  Sell creel (%d)  $%d" % [n, GameState.creel_value()])
	sell.add_theme_font_size_override("font_size", 8)
	sell.pressed.connect(_sell)
	sell.disabled = n == 0
	# the cards on this page
	_views.clear()
	var first := page * PER_PAGE
	var cards: Array = []
	for k in range(first, mini(first + PER_PAGE, _entries_now.size())):
		cards.append(_card(c, k - first, _entries_now[k]))
	for i in cards.size():
		var b: Button = cards[i]
		b.gui_input.connect(func(e): _card_input(e, i, cards.size()))
	if _entries_now.is_empty():
		Paper.text(c, Vector2(14, 60), "Nothing on this shelf.", 9, Paper.INK_SOFT)
	Paper.text(c, Vector2(14, 226), "%s pick   ·   %s / %s shelf   ·   %s buy   ·   %s close" % [
		GameInput.name_of("move"), GameInput.name_of("drag_down"), GameInput.name_of("drag_up"),
		GameInput.name_of("accept"), GameInput.name_of("cancel")], 7, Paper.INK_SOFT)
	Paper.print_type(c, UiTheme.slab_font(), UiTheme.slab_font(true))   # a printed catalog, not a journal


func _card(c: Control, slot: int, e: Dictionary) -> Button:
	var col := slot % 3
	var row := slot / 3
	var r := Rect2(14 + col * 112, 52 + row * 84, 104, 78)
	var can_pay: bool = GameState.cash >= int(e.price)
	var b := Paper.button(c, r, Paper.box(Paper.PAPER, Paper.INK, 1, 3, true), Paper.box(Paper.PAPER_HI, Paper.GOLD, 3, 3, true), "")
	b.set_meta("entry", e)
	Paper.panel(b, Rect2(6, 6, 92, 40), Paper.box(Color("cfe0dc"), Paper.INK_SOFT, 1, 2))
	var v := ItemView.make(e.res, Vector2(90, 38))
	v.position = Vector2(7, 7)
	b.add_child(v)
	_views.append(v)
	var nm := Paper.text(b, Vector2(6, 47), e.name, 9 if String(e.name).length() <= 16 else 8, Paper.INK, true)
	nm.clip_text = true
	nm.size = Vector2(94, 12)
	Paper.text(b, Vector2(6, 60), ("%s  ·  %s" % [e.have, e.tag]) if e.have != "" else String(e.tag), 7, Paper.INK_SOFT)
	if e.ok:
		var tag_col := Paper.RED if can_pay else Paper.INK_SOFT
		Paper.panel(b, Rect2(r.size.x - 34, 2, 32, 14), Paper.box(tag_col, Paper.INK, 1, 2))
		Paper.text(b, Vector2(r.size.x - 31, 2), ("$%d" % e.price) if int(e.price) > 0 else "free", 9, Paper.PAPER, true)
	if not e.ok and e.why != "":
		var stamp := Paper.text(b, Vector2(20, 18), String(e.why).to_upper(), 11, Paper.RED, true)
		stamp.rotation = -0.2
		stamp.modulate.a = 0.85
	b.focus_entered.connect(func(): _show(e, v))
	b.pressed.connect(func(): _buy(e))
	return b


func _show(e: Dictionary, v: ItemView) -> void:
	for x in _views:
		(x as ItemView).spin = x == v
	_slip_name.text = e.name
	_slip_desc.text = e.desc
	var can_pay: bool = GameState.cash >= int(e.price)
	if not e.ok:
		_slip_buy.text = String(e.why).capitalize() if e.why != "" else ""
		_slip_buy.add_theme_color_override("font_color", Paper.RED)
	elif not can_pay:
		_slip_buy.text = "Not enough cash"
		_slip_buy.add_theme_color_override("font_color", Paper.RED)
	else:
		_slip_buy.text = "%s  Buy  %s" % [GameInput.name_of("accept"), ("$%d" % e.price) if int(e.price) > 0 else "(owned)"]
		_slip_buy.add_theme_color_override("font_color", Paper.GREEN)


func _buy(e: Dictionary) -> void:
	if e.ok and GameState.cash >= int(e.price):
		(e.buy as Callable).call()


## The D-pad past the bottom row turns to the next page, past the top row back.
func _card_input(event: InputEvent, i: int, count: int) -> void:
	var pages := maxi(1, ceili(_entries_now.size() / float(PER_PAGE)))
	if event.is_action_pressed("ui_down") and (i + 3 >= count) and page < pages - 1:
		get_viewport().set_input_as_handled()
		_turn(1, i % 3)
	elif event.is_action_pressed("ui_up") and i < 3 and page > 0:
		get_viewport().set_input_as_handled()
		_turn(-1, i % 3 + 3)


func _turn(d: int, slot: int) -> void:
	page += d
	Sfx.play("rod_bail_close_01", 0.4)
	await open()
	var cards := canvas.find_children("*", "Button", true, false).filter(func(b): return b.has_meta("entry"))
	if not cards.is_empty():
		(cards[mini(slot, cards.size() - 1)] as Button).grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("drag_up"):
		get_viewport().set_input_as_handled()
		_set_tab((tab + 1) % TABS.size())
	elif visible and event.is_action_pressed("drag_down"):
		get_viewport().set_input_as_handled()
		_set_tab((tab + TABS.size() - 1) % TABS.size())
	else:
		super._unhandled_input(event)


func _set_tab(i: int) -> void:
	tab = i
	page = 0
	await open()


func _buy_lure(l: LureData) -> void:
	if GameState.spend(l.price):
		GameState.add_tackle(l.id, l.pack_count)
		Sfx.play("rod_bail_close_01", 0.6)
	refresh()


func _buy_rod(r: RodData) -> void:
	GameState.buy_rod(r.id)
	refresh()


func _buy_reel(r: ReelData) -> void:
	GameState.buy_reel(r.id)
	refresh()


func _buy_line(ln: LineData) -> void:
	GameState.spool_line(ln.id)
	refresh()


func _buy_gear(g: GearData) -> void:
	GameState.buy_gear(g.id)
	refresh()


func _buy_food(f: FoodData) -> void:
	if Camp.food_count() < Camp.food_capacity() and GameState.spend(f.price):
		Camp.add_food(f.id)
	refresh()


func _sell() -> void:
	GameState.sell_creel()
	refresh()
