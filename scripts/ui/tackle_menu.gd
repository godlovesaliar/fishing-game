class_name TackleMenu
extends MenuBase
## Pick a lure or bait and a rod, and set bobber depth for live bait.


func title() -> String:
	return "Tackle Box"


func build() -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(190, 0)
	row.add_child(left)
	left.add_child(UiTheme.label("Lures and bait", UiTheme.ACCENT))
	for l in DB.sorted_lures():
		var n := GameState.lure_count(l.id)
		if n <= 0:
			continue
		var mark := "> " if l.id == GameState.equipped_lure else "   "
		add_button("%s%s  x%d" % [mark, l.display_name, n], func(): GameState.equip_lure(l.id); refresh(), left)
	if GameState.tackle.is_empty():
		left.add_child(UiTheme.label("Empty! Visit the bait shop.", UiTheme.BAD))

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(170, 0)
	row.add_child(right)
	right.add_child(UiTheme.label("Rods", UiTheme.ACCENT))
	for id in GameState.owned_rods:
		var r := DB.rod(id)
		var mark := "> " if id == GameState.equipped_rod else "   "
		var ln := DB.line(GameState.rod_lines.get(id, &"mono_6"))
		var rl := DB.reel(GameState.rod_reels.get(id, &""))
		if rl == null:
			rl = DB.basic_reel(r.rod_type)
		add_button("%s%s" % [mark, r.display_name], func(): GameState.equip_rod(id); refresh(), right)
		right.add_child(UiTheme.label("      %s, %s" % [rl.display_name if rl else "reel", ln.display_name], UiTheme.MUTED))
	if GameState.has_gear(&"wire_leader"):
		add_button("Wire leader: %s (%d left)" % ["On" if GameState.use_leader else "Off", int(GameState.gear[&"wire_leader"])],
			func(): GameState.use_leader = not GameState.use_leader; refresh(), right)
	var lure := GameState.lure()
	if lure and lure.uses_bobber:
		right.add_child(UiTheme.label("Bobber depth: %.1f m" % GameState.bobber_depth_m, UiTheme.ACCENT))
		var h := HBoxContainer.new()
		right.add_child(h)
		add_button("  -  ", func(): _bobber(-0.5), h)
		add_button("  +  ", func(): _bobber(0.5), h)
	right.add_child(UiTheme.label("Drag %d%%  (%s / %s)" % [int(round(GameState.drag * 100)), GameInput.name_of("drag_down"), GameInput.name_of("drag_up")], UiTheme.MUTED))
	if lure:
		var d := UiTheme.label(lure.description, UiTheme.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(170, 0)
		right.add_child(d)


func _bobber(delta: float) -> void:
	GameState.bobber_depth_m = clampf(GameState.bobber_depth_m + delta, 0.5, 6.0)
	refresh()
