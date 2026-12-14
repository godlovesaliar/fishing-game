class_name HelpMenu
extends MenuBase
## The pause menu, written in the journal: on the left what you can do (resume, the
## fish log, energy and hunger, the view and the look, save and quit) and a few
## fishing tips; on the right the controls for whichever device you're using.

signal request(what: String)   # "fish_log", "view", "look", "menu", "quit"

var view_text := ""   # e.g. "3D, painterly": set by main before opening


func title() -> String:
	return "Paused"


func page_size() -> Vector2:
	return Vector2(452, 240)


func build() -> void:
	var pages := Paper.journal(canvas)
	var left: Rect2 = pages[0]
	var right: Rect2 = pages[1]
	Paper.page_title(canvas, left, "Paused")
	var opts := [
		["Back to fishing", func(): close()],
		["Fish log", func(): request.emit("fish_log")],
		["Energy and hunger:  %s" % ("on" if Camp.enabled else "off"), func(): Camp.set_enabled(not Camp.enabled); refresh()],
		["View:  %s" % view_text, func(): request.emit("view")],
		["Change the look", func(): request.emit("look")],
		["Main menu", func(): request.emit("menu")],
		["Save and quit", func(): request.emit("quit")],
	]
	if GameState.free_fish:
		opts.remove_at(2)   # Free Fish has no energy or hunger
	for i in opts.size():
		var b := Paper.journal_button(canvas, left, i, 22, 188, opts[i][0])
		b.pressed.connect(opts[i][1])
	Paper.on_line(canvas, left, 7, 26, "Tips", 9, Paper.INK, true)
	Paper.on_line(canvas, left, 8, 26,
		"Bass hang in weeds, pads and fallen trees; crappie school around wood. Dawn and dusk are best. Keep the tension out of the red and let the drag work.",
		8, Paper.INK_SOFT, false, 184)

	Paper.page_title(canvas, right, "Controls")
	var pad := GameInput.using_pad
	var rows := [
		["Walk / jog (hold)", ["move", "jog"]],
		["Camera: zoom, turn", ["cam_left"]],
		["Cast (hold, let go)", ["cast"]],
		["Reel", ["reel"]],
		["Twitch, set the hook", ["hookset"]],
		["Drag  - / +", ["drag_down", "drag_up"]],
		["Boat, shop, ashore", ["interact"]],
		["Tackle box", ["tackle"]],
		["Fish log", ["fish_log"]],
		["Camp and bait", ["camp"]],
		["Back, cut line", ["cancel"]],
		["Pause", ["help"]],
	]
	for i in rows.size():
		var r: Array = rows[i]
		Paper.on_line(canvas, right, i, 26, r[0], 8, Paper.INK)
		var names: PackedStringArray = []
		for a in r[1]:
			names.append((GameInput.PAD_NAMES if pad else GameInput.KBM_NAMES).get(a, a))
		Paper.on_line(canvas, right, i, 122, " / ".join(names), 8, Paper.INK, true)

