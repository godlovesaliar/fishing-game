class_name LakehouseMenu
extends MenuBase
## Wayne's lakehouse at Onota, yours to use after the drawdown (Story.drawdown_done): sleep
## in a real bed till dawn, noon, dusk or night, and have your boat brought to his dock.

signal slept(hours: float)
signal boat_wanted

const REST := 1.6   # as good as the cabin (HomeBase.LEVELS)

var boat_here := false   # there's a boat of yours on the lake to bring round (set by main)


func page_size() -> Vector2:
	return Vector2(260, 150)


func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 260, 150), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 260, 26), Paper.box(Color("3a5470"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), "LAKEHOUSE", 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(206, 8), WorldClock.time_text(), 7, Paper.PAPER_HI)
	var y := 34.0
	for w in TentMenu.WAKE:
		var until: String = w
		var b := Paper.line_button(c, Rect2(10, y, 240, 16), "Sleep till %s" % String(TentMenu.WAKE_NAMES[w]).to_lower())
		b.pressed.connect(func():
			close()
			slept.emit(Camp.sleep_until(until, REST)))
		y += 18.0
	var dock := Paper.line_button(c, Rect2(10, y, 240, 16), "Boat to the dock", boat_here)
	dock.pressed.connect(func():
		close()
		boat_wanted.emit())
	y += 18.0
	Paper.line_button(c, Rect2(10, y, 240, 16), "Leave").pressed.connect(close)
