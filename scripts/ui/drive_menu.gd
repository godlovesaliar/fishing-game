class_name DriveMenu
extends MenuBase
## Rolling off the map onto a road you've driven before (a route map: Turner to the 'Gwam):
## drive it again, or skip it and go straight there on the drawn card. Skipping still rolls
## the drive's events, but only a flat tire can happen on the card (it costs the time).

signal drive
signal skip

var road_name := "Route 6"
var to_name := ""


func page_size() -> Vector2:
	return Vector2(240, 110)


func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 240, 110), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 240, 26), Paper.box(Color("26478c"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), road_name.to_upper(), 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(12, 32), "To %s" % to_name, 8, Paper.INK, true)
	var d := Paper.line_button(c, Rect2(10, 48, 220, 16), "Drive it")
	d.pressed.connect(func():
		close()
		drive.emit())
	var s := Paper.line_button(c, Rect2(10, 66, 220, 16), "Skip the drive")
	s.pressed.connect(func():
		close()
		skip.emit())
	var back := Paper.line_button(c, Rect2(10, 84, 220, 16), "Turn around")
	back.pressed.connect(close)
