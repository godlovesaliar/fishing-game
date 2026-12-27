class_name TruckMenu
extends MenuBase
## Square by the truck (story mode, once Joe's fixed it): get in and drive (off the map
## along a road to another lake you know), or take the canoe out of the bed. Loading the canoe is carrying it up to the
## truck and pressing Square (main.gd). The bed has one slot now (the canoe); a trailer
## for a second boat, and other things for the bed (an ATV, a snowmobile), come later.

signal drive(dest: StringName)   # (the old menu drive; now you drive off the map on a road)
signal unload
signal get_in

const DRIVE_MIN := 35.0   # Turner to the 'Gwam, about 20 miles of Route 6
const FAR_MIN := 180.0    # Turner to Onota, about 170 miles, most of it the Mass Pike

## Can the canoe come out here? (it's in the bed, and today's boat here isn't a rental)
static func can_unload() -> bool:
	return Story.canoe_in_bed and not GameState.has_rental() and (GameState.at_home() or not Story.jon_here())   # (one boat out at a time, away from home)


func page_size() -> Vector2:
	return Vector2(240, 150)


func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 240, 150), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 240, 26), Paper.box(Color("26478c"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), "TRUCK", 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(12, 32), "In the bed: %s" % ("Canoe" if Story.canoe_in_bed else "Nothing"), 8, Paper.INK, true)
	var y := 48.0
	var g := Paper.line_button(c, Rect2(10, y, 220, 16), "Get in")
	g.pressed.connect(func():
		close()
		get_in.emit())
	y += 18.0
	if Story.canoe_in_bed:
		var u := Paper.line_button(c, Rect2(10, y, 220, 16), "Take the canoe out", can_unload())
		u.pressed.connect(func():
			close()
			unload.emit())
		y += 18.0
	var leave := Paper.line_button(c, Rect2(10, y, 220, 16), "Leave")
	leave.pressed.connect(close)
