class_name ShopMenu
extends MenuBase
## The bait shack: lures, live bait, rods and reels, line and leaders, camp gear and
## trip food, electronics; and selling your creel. Tabs switch with L1 / R1 (Q / E),
## the list with the D-pad, Cross buys, Circle closes.

const TABS := ["Lures", "Live bait", "Rods & reels", "Line & leaders", "Camp & food", "Electronics"]

var shop_name := "Bait Shack"
var tab := 0
var info: Label


func title() -> String:
	return shop_name


func build() -> void:
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	tabs.add_child(UiTheme.label("[%s]" % GameInput.name_of("drag_down"), UiTheme.MUTED))
	for i in TABS.size():
		var b := Button.new()
		b.text = TABS[i]
		b.focus_mode = Control.FOCUS_NONE
		b.flat = i != tab
		b.add_theme_color_override("font_color", UiTheme.ACCENT if i == tab else UiTheme.MUTED)
		b.pressed.connect(func(): _set_tab(i))
		tabs.add_child(b)
	tabs.add_child(UiTheme.label("[%s]" % GameInput.name_of("drag_up"), UiTheme.MUTED))

	var row := HBoxContainer.new()
	body.add_child(row)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(230, 168)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	row.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(180, 0)
	row.add_child(right)
	right.add_child(UiTheme.label("Cash: $%d" % GameState.cash, UiTheme.ACCENT))
	var n := GameState.creel.size()
	var sell := add_button("Sell creel (%d fish)  $%d" % [n, GameState.creel_value()], _sell, right, n > 0)
	sell.alignment = HORIZONTAL_ALIGNMENT_CENTER
	info = UiTheme.label("", UiTheme.MUTED)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(180, 120)
	right.add_child(info)

	match TABS[tab]:
		"Lures":
			for l in DB.sorted_lures():
				if not l.is_live_bait:
					_item(list, l.display_name + (" x%d" % l.pack_count if l.pack_count > 1 else ""), l.price,
						"Have %d.  %s\n%s, %s, %s hook, %.2f oz." % [GameState.lure_count(l.id), l.description, l.size, l.depth_zone, l.hook, l.weight_oz],
						func(): _buy_lure(l), true)
		"Live bait":
			for l in DB.sorted_lures():
				if l.is_live_bait:
					_item(list, "%s x%d" % [l.display_name, l.pack_count], l.price,
						"Have %d.  %s\nYou can also dig, seine or trap your own (Camp menu)." % [GameState.lure_count(l.id), l.description],
						func(): _buy_lure(l), true)
		"Rods & reels":
			list.add_child(UiTheme.label("Rods (come with a basic reel)", UiTheme.ACCENT))
			for r in DB.by_price(DB.rods):
				var owned: bool = r.id in GameState.owned_rods
				_item(list, r.display_name, r.price, "%s\n%s. Throws %.2f-%.2f oz lures. Power %d%%, sensitivity %d%%." % [
					r.description, r.rod_type.capitalize(), r.lure_weight_min_oz, r.lure_weight_max_oz, int(r.power * 100), int(r.sensitivity * 100)],
					func(): _buy_rod(r), not owned, "owned")
			list.add_child(UiTheme.label("Reels (go on your %s)" % GameState.rod().display_name.to_lower(), UiTheme.ACCENT))
			for rl in DB.by_price(DB.reels):
				if rl.basic:
					continue
				var fits: bool = rl.reel_type == GameState.rod().rod_type
				var on: bool = GameState.reel().id == rl.id
				var owned_r: bool = rl.id in GameState.owned_reels
				_item(list, rl.display_name, 0 if owned_r else rl.price, "%s\n%s reel. Retrieve x%.2f, drag smoothness %d%%.%s" % [
					rl.description, rl.reel_type.capitalize(), rl.retrieve_mult, int(rl.drag_quality * 100), "" if fits else "\nNeeds a %s rod." % rl.reel_type],
					func(): _buy_reel(rl), fits and not on, "on rod" if on else ("owned, fit it" if owned_r else ""))
		"Line & leaders":
			list.add_child(UiTheme.label("Line (spools your current rod)", UiTheme.ACCENT))
			for ln in DB.by_price(DB.lines):
				var on: bool = GameState.line().id == ln.id
				_item(list, ln.display_name, ln.price, "%d lb test %s. Visibility %d%%, stretch %d%%.\nStronger line is easier for wary fish to see; stretch soaks up surges, braid passes them straight through." % [
					int(ln.strength_lb), ln.line_type, int(ln.visibility * 100), int(ln.stretch * 100)], func(): _buy_line(ln), not on, "on rod")
			list.add_child(UiTheme.label("Terminal tackle", UiTheme.ACCENT))
			for g in DB.by_price(DB.gear):
				if g.category == "terminal":
					_item(list, "%s x%d" % [g.display_name, g.pack_count], g.price, "Have %d.  %s" % [int(GameState.gear.get(g.id, 0)), g.description], func(): _buy_gear(g), true)
		"Camp & food":
			list.add_child(UiTheme.label("Camp gear", UiTheme.ACCENT))
			for g in DB.by_price(DB.gear):
				if g.category == "camp":
					var have := GameState.has_gear(g.id)
					_item(list, g.display_name, g.price, g.description, func(): _buy_gear(g), not have, "owned")
			list.add_child(UiTheme.label("Trip food (%d of %d in your pack)" % [Camp.food_count(), Camp.food_capacity()], UiTheme.ACCENT))
			for f in DB.by_price(DB.food):
				_item(list, f.display_name, f.price, "%s\nFills you %d%%, +%d energy. Have %d." % [f.description, int(f.fullness), int(f.energy), int(Camp.food.get(f.id, 0))],
					func(): _buy_food(f), Camp.food_count() < Camp.food_capacity(), "pack full" if Camp.food_count() >= Camp.food_capacity() else "")
		"Electronics":
			for g in DB.by_price(DB.gear):
				if g.category == "electronics":
					_item(list, g.display_name, g.price, g.description, func(): _buy_gear(g), not GameState.has_gear(g.id), "owned")
			list.add_child(UiTheme.label("Coming later: a fish finder, and boats\n(kayak, canoe, bass boat).", UiTheme.MUTED))


func _item(list: VBoxContainer, name: String, price: int, desc: String, cb: Callable, enabled: bool, why_not := "") -> void:
	var tag := ("   (%s)" % why_not) if not enabled and why_not != "" else ("   $%d" % price if price > 0 else "   free")
	var b := add_button(name + tag, cb, list, enabled and GameState.cash >= price)
	b.focus_entered.connect(func(): info.text = desc)
	b.mouse_entered.connect(func(): info.text = desc)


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
