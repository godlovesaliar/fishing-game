class_name YardMenu
extends MenuBase
## The boatyard office's counter at another lake (the 'Gwam): rent the jon boat or a canoe
## for the day (Story.RENT_PRICE). You can switch boats the same day; each rental is paid
## for. main.gd floats the boat at the ramp. The words are Booker's (Story.YARD).

signal rent_requested(kind: StringName, price: int)

var _said := ""


func page_size() -> Vector2:
	return Vector2(260, 160)


func build() -> void:
	var c := canvas
	var Y: Dictionary = Story.YARD
	Paper.panel(c, Rect2(0, 0, 260, 160), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 260, 26), Paper.box(Color("3a5470"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), "BOATYARD", 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(150, 8), "Rentals by the day", 7, Paper.PAPER_HI)
	Paper.text(c, Vector2(12, 34), _said if _said != "" else String(Y.hello), 8, Paper.INK, false, 236)
	var y := 70.0
	for kind in [&"jon", &"canoe"]:
		var price: int = Story.RENT_PRICE[kind]
		var k: StringName = kind
		var have: bool = GameState.has_rental() and GameState.rental == k
		var label := ("Rent the jon boat ($%d)" % price) if k == &"jon" else ("Rent a canoe ($%d)" % price)
		if have:
			label = ("The jon boat" if k == &"jon" else "The canoe") + " is yours today"
		var b := Paper.line_button(c, Rect2(10, y, 240, 16), label, not have)
		b.pressed.connect(func():
			if GameState.cash < price:
				_said = String(Y.broke)
				refresh()
				return
			_said = String(Y.rent_jon if k == &"jon" else Y.rent_canoe)
			close()
			rent_requested.emit(k, price))
		y += 18.0
	var leave := Paper.line_button(c, Rect2(10, y, 240, 16), "Leave")
	leave.pressed.connect(func():
		_said = ""
		close())
	Paper.text(c, Vector2(12, 142), "Cash $%d" % GameState.cash, 7, Paper.INK_SOFT)
