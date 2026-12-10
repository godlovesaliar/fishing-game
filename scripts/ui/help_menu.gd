class_name HelpMenu
extends MenuBase
## Controls reference for both devices, plus a few fishing tips.


func title() -> String:
	return "How to fish"


func build() -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var rows := [
		["Walk / steer boat", "move"],
		["Aim cast", "aim"],
		["Cast (hold, release)", "cast"],
		["Reel", "reel"],
		["Twitch / set hook / lower rod", "hookset"],
		["Drag - / +", "drag_down", "drag_up"],
		["Board boat, shop, step ashore", "interact"],
		["Tackle box", "tackle"],
		["Fish log", "fish_log"],
		["Camp, sleep, cook, gather bait", "camp"],
		["Back, reel in, cut line", "cancel"],
		["Menu confirm", "accept"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	row.add_child(grid)
	for h in ["", "PlayStation controller", "Keyboard + mouse"]:
		grid.add_child(UiTheme.label(h, UiTheme.ACCENT))
	for r in rows:
		grid.add_child(UiTheme.label(r[0], UiTheme.TEXT))
		var pad: PackedStringArray = []
		var kbm: PackedStringArray = []
		for a in r.slice(1):
			pad.append(GameInput.PAD_NAMES[a])
			kbm.append(GameInput.KBM_NAMES[a])
		grid.add_child(UiTheme.label(" / ".join(pad), UiTheme.MUTED))
		grid.add_child(UiTheme.label(" / ".join(kbm), UiTheme.MUTED))
	var tips := UiTheme.label(
		"Tips: bass hang in weeds, lily pads and fallen trees; smallmouth on the rocky point; crappie school around wood and the dock. " +
		"Dawn and dusk are best. Slow down when fish are sluggish. Keep the tension bar out of the red, and use drag so big fish take line instead of snapping it.",
		UiTheme.MUTED)
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tips.custom_minimum_size = Vector2(400, 0)
	body.add_child(tips)
	var b := add_button("Got it", close)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
