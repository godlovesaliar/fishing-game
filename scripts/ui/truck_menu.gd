class_name TruckMenu
extends MenuBase
## Square by the truck (story mode, once Joe's fixed it): drive to another lake you
## know, or take the canoe out of the bed. Loading the canoe is carrying it up to the
## truck and pressing Square (main.gd). The bed has one slot now (the canoe); a trailer
## for a second boat, and other things for the bed (an ATV, a snowmobile), come later.

signal drive(dest: StringName)
signal unload

const DRIVE_MIN := 35.0   # Turner to the 'Gwam, about 20 miles of Route 6

## Can the canoe come out here? (it's in the bed, and today's boat here isn't a rental)
static func can_unload() -> bool:
	return Story.canoe_in_bed and not GameState.has_rental()


func page_size() -> Vector2:
	return Vector2(240, 150)


func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 240, 150), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 240, 26), Paper.box(Color("8f2a1f"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), "TRUCK", 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(12, 32), "In the bed: %s" % ("Canoe" if Story.canoe_in_bed else "Nothing"), 8, Paper.INK, true)
	var y := 48.0
	var any := false
	for id in GameState.unlocked_maps:
		if id == GameState.map_id or not DB.maps.has(id) or not Story.TRUCK_PARK.has(id):
			continue
		any = true
		var dest: StringName = id
		var b := Paper.line_button(c, Rect2(10, y, 220, 16), "Drive to %s" % DB.maps[id].display_name)
		b.pressed.connect(func():
			close()
			drive.emit(dest))
		y += 18.0
	if not any:
		Paper.text(c, Vector2(12, y + 2), "Nowhere you know to go yet.", 8, Paper.INK_SOFT)
		y += 18.0
	if Story.canoe_in_bed:
		var u := Paper.line_button(c, Rect2(10, y, 220, 16), "Take the canoe out", can_unload())
		u.pressed.connect(func():
			close()
			unload.emit())
		y += 18.0
	var leave := Paper.line_button(c, Rect2(10, y, 220, 16), "Leave")
	leave.pressed.connect(close)
