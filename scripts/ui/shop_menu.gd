class_name ShopMenu
extends MenuBase
## The bait shop: buy lures, live bait, rods and line; sell the creel.

var info: Label


func title() -> String:
	return "Loon Pond Bait & Tackle"


func build() -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(220, 170)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	row.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(170, 0)
	row.add_child(right)
	right.add_child(UiTheme.label("Cash: $%d" % GameState.cash, UiTheme.ACCENT))
	var n := GameState.creel.size()
	var sell := add_button("Sell creel (%d fish)  $%d" % [n, GameState.creel_value()], _sell, right, n > 0)
	sell.alignment = HORIZONTAL_ALIGNMENT_CENTER
	info = UiTheme.label("", UiTheme.MUTED)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(170, 110)
	right.add_child(info)

	list.add_child(UiTheme.label("Lures", UiTheme.ACCENT))
	for l in DB.sorted_lures():
		if l.is_live_bait:
			continue
		_item(list, l.display_name, l.price, "Have %d. %s" % [GameState.lure_count(l.id), l.description],
			func(): _buy_lure(l), true, " x%d" % l.pack_count if l.pack_count > 1 else "")
	list.add_child(UiTheme.label("Live bait", UiTheme.ACCENT))
	for l in DB.sorted_lures():
		if not l.is_live_bait:
			continue
		_item(list, l.display_name, l.price, "Have %d. %s" % [GameState.lure_count(l.id), l.description],
			func(): _buy_lure(l), true, " x%d" % l.pack_count)
	list.add_child(UiTheme.label("Rods", UiTheme.ACCENT))
	for r in DB.rods.values():
		var owned: bool = r.id in GameState.owned_rods
		_item(list, r.display_name, r.price, r.description + "\nThrows %.2f-%.2f oz." % [r.lure_weight_min_oz, r.lure_weight_max_oz],
			func(): _buy_rod(r), not owned, " (owned)" if owned else "")
	list.add_child(UiTheme.label("Line (spools your current rod)", UiTheme.ACCENT))
	for ln in DB.lines.values():
		var on: bool = GameState.line().id == ln.id
		_item(list, ln.display_name, ln.price, "%d lb test. Visibility %d%%, stretch %d%%.\nStronger line is easier for wary fish to see." % [
			int(ln.strength_lb), int(ln.visibility * 100), int(ln.stretch * 100)], func(): _buy_line(ln), not on, " (on rod)" if on else "")


func _item(list: VBoxContainer, name: String, price: int, desc: String, cb: Callable, enabled: bool, suffix: String) -> void:
	var b := add_button("%s%s   $%d" % [name, suffix, price], cb, list, enabled and GameState.cash >= price)
	b.focus_entered.connect(func(): info.text = desc)
	b.mouse_entered.connect(func(): info.text = desc)


func _buy_lure(l: LureData) -> void:
	if GameState.spend(l.price):
		GameState.add_tackle(l.id, l.pack_count)
	refresh()


func _buy_rod(r: RodData) -> void:
	GameState.buy_rod(r.id)
	refresh()


func _buy_line(ln: LineData) -> void:
	GameState.spool_line(ln.id)
	refresh()


func _sell() -> void:
	GameState.sell_creel()
	refresh()
