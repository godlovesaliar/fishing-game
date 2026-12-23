class_name AnglerTalk
extends MenuBase
## Talking with another angler (OtherAnglers): their name, what they say (by kind:
## friendly, passive or hostile), and what you can say back. The 'Gwam's local has the
## water-clearing tip. Every line is Booker's (Story.ANGLERS).

var npc: Dictionary = {}
var _said := ""


func page_size() -> Vector2:
	return Vector2(260, 150)


func open_for(n: Dictionary) -> void:
	npc = n
	var how := "mad" if float(n.mad) > 0.0 else "hello"
	_said = OtherAnglers._line(String(n.kind), how)
	OtherAnglers.speak(n, how)


func build() -> void:
	var c := canvas
	var kind := String(npc.get("kind", "passive"))
	Paper.panel(c, Rect2(0, 0, 260, 150), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.text(c, Vector2(12, 8), String(npc.get("name", "")), 11, Paper.INK, true)
	Paper.text(c, Vector2(12, 26), _said, 8, Paper.INK, false, 236)
	var y := 66.0
	var opts: Array = [["How's the fishing?", func(): _say(kind, "chat")]]
	if npc.get("local", false) and Story.local_tip() != "":
		var tip := Story.local_tip()
		opts.append(["Ask about clearing up the water", func():
			_said = OtherAnglers._line("friendly", "tip" if tip == "gwam_water" else "tip_shells")
			OtherAnglers.speak(npc, "talk")
			Story.learn_tip(tip)
			refresh()])
	elif kind == "friendly" and int(npc.get("caught", 0)) > 0:
		opts.append(["Ask what they're using", func(): _say(kind, "secret")])
	for o in opts:
		var b := Paper.line_button(c, Rect2(10, y, 240, 16), o[0])
		b.pressed.connect(o[1])
		y += 18.0
	var leave := Paper.line_button(c, Rect2(10, y, 240, 16), "Leave")
	leave.pressed.connect(func():
		_said = OtherAnglers._line(kind, "bye")
		OtherAnglers.speak(npc, "bye")
		close())


func _say(kind: String, key: String) -> void:
	_said = OtherAnglers._line(kind, key)
	OtherAnglers.speak(npc, "talk")
	refresh()
