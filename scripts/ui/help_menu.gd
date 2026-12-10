class_name HelpMenu
extends MenuBase
## Controls reference for both devices, plus a few fishing tips.


func title() -> String:
	return "How to fish"


func build() -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var rows := [
		["Walk / steer boat", "L-Stick", "WASD"],
		["Aim cast", "L-Stick", "Mouse"],
		["Cast (hold, release)", "A", "Hold LMB / Space"],
		["Reel", "RT", "LMB / Space"],
		["Twitch / set hook / lower rod", "A or flick R-Stick", "RMB / Shift"],
		["Drag - / +", "LB / RB", "Q / E"],
		["Board boat, shop, step ashore", "X", "F"],
		["Tackle box", "Y", "Tab"],
		["Fish log", "View", "L"],
		["Back, reel in, cut line", "B", "Esc"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	row.add_child(grid)
	for h in ["", "Gamepad", "Keyboard + mouse"]:
		grid.add_child(UiTheme.label(h, UiTheme.ACCENT))
	for r in rows:
		grid.add_child(UiTheme.label(r[0], UiTheme.TEXT))
		grid.add_child(UiTheme.label(r[1], UiTheme.MUTED))
		grid.add_child(UiTheme.label(r[2], UiTheme.MUTED))
	var tips := UiTheme.label(
		"Tips: bass hang in weeds, lily pads and fallen trees; smallmouth on the rocky point; crappie school around wood and the dock. " +
		"Dawn and dusk are best. Slow down when fish are sluggish. Keep the tension bar out of the red, and use drag so big fish take line instead of snapping it.",
		UiTheme.MUTED)
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tips.custom_minimum_size = Vector2(400, 0)
	body.add_child(tips)
	var b := add_button("Got it", close)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
