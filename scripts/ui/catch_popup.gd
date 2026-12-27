class_name CatchPopup
extends MenuBase
## Shown when a fish is landed: keep it for cash or release it for a
## conservation credit. Both fill the fish log.

var species: FishSpecies
var weight := 0.0
var length := 0.0
var lure_name := ""
var personal_best := false
## Set when the fish is a map's legend: its name picks its own model (bampy.glb).
var legend := ""


func _init() -> void:
	open_sound = ""
	close_sound = ""
	own_clicks = true


func title() -> String:
	return "Nice catch!"


func page_size() -> Vector2:
	return Vector2(240, 200)


## A snapshot pinned to a card: the fish, its name and measure, and two buttons.
func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 240, 200), Paper.box(Paper.PAPER, Paper.INK, 2, 4, true))
	var photo := Paper.panel(c, Rect2(14, 10, 212, 100), Paper.box(Paper.PAPER_HI, Color("b9ab8a"), 1, 1, true))
	photo.rotation = -0.02
	var v := ItemView.make(species, Vector2(200, 84), legend.to_lower())
	v.position = Vector2(20, 16)
	v.spin = true
	c.add_child(v)
	Paper.panel(c, Rect2(112, 4, 16, 10), Paper.box(Paper.RED, Paper.INK, 1, 5))   # the pin
	Paper.text(c, Vector2(14, 112), species.display_name, 14, Paper.INK, true)
	Paper.text(c, Vector2(14, 132), "%s   ·   %.1f in   ·   on %s" % [FishLogMenu._lb_oz(weight), length, lure_name], 8, Paper.INK)
	if personal_best:
		var pb := Paper.text(c, Vector2(160, 108), "PERSONAL BEST", 9, Paper.RED, true)
		pb.rotation = -0.12
	var extra := Bounty.extra_for(species)   # (the shop's wanted fish today)
	var value := GameState.fish_value(species, weight) + extra
	if extra > 0 and not _trophy():
		var wanted := Paper.text(c, Vector2(160, 119 if personal_best else 112), "WANTED +$%d" % extra, 9, Paper.GREEN, true)
		wanted.rotation = -0.12
	var credit := int(round(species.release_credit))
	var full := GameState.creel.size() >= GameState.CREEL_LIMIT
	if _trophy():
		# Bampy in story mode: keep him for the wall, or let him go and get a replica made
		var mount := Paper.button(c, Rect2(14, 154, 102, 32), Paper.box(Paper.PAPER_HI, Paper.INK, 1, 3, true), Paper.box(Color("f4f8f6"), Paper.GOLD, 3, 3, true), "")
		Paper.text(mount, Vector2(8, 2), "Keep", 10, Paper.INK, true)
		Paper.text(mount, Vector2(8, 17), "real mount", 7, Paper.GREEN)
		mount.pressed.connect(_keep)
		var go := Paper.button(c, Rect2(124, 154, 102, 32), Paper.box(Paper.PAPER_HI, Paper.INK, 1, 3, true), Paper.box(Color("f4f8f6"), Paper.GOLD, 3, 3, true), "")
		Paper.text(go, Vector2(8, 2), "Release", 10, Paper.INK, true)
		Paper.text(go, Vector2(8, 17), "replica mount", 7, Paper.GREEN)
		go.pressed.connect(_release)
		return
	var keep := Paper.button(c, Rect2(14, 154, 102, 32), Paper.box(Paper.PAPER_HI, Paper.INK, 1, 3, true), Paper.box(Color("f4f8f6"), Paper.GOLD, 3, 3, true), "")
	Paper.text(keep, Vector2(8, 2), "Keep" if not full else "Creel full", 10, Paper.INK, true)
	Paper.text(keep, Vector2(8, 17), "sells for $%d" % value, 7, Paper.GREEN)
	keep.disabled = full
	keep.pressed.connect(_keep)
	var rel := Paper.button(c, Rect2(124, 154, 102, 32), Paper.box(Paper.PAPER_HI, Paper.INK, 1, 3, true), Paper.box(Color("f4f8f6"), Paper.GOLD, 3, 3, true), "")
	Paper.text(rel, Vector2(8, 2), "Release", 10, Paper.INK, true)
	Paper.text(rel, Vector2(8, 17), "+$%d credit" % credit, 7, Paper.GREEN)
	rel.pressed.connect(_release)


## Bampy, caught in story mode: a trophy, not a fish for the creel.
func _trophy() -> bool:
	return legend != "" and Story.active() and GameState.at_home()   # (Bampy's keep-or-replica card)


func _keep() -> void:
	if _trophy():
		Story.on_bampy(true)
		close()
		return
	Sfx.play("catch_keep_01", 0.6)
	GameState.add_to_creel({"species": String(species.id), "weight": weight, "length": length, "lure": lure_name})
	close()


func _release() -> void:
	Sfx.play("catch_release_01")
	if _trophy():
		Story.on_bampy(false)
		close()
		return
	GameState.add_cash(int(round(species.release_credit)))
	close()


func _unhandled_input(event: InputEvent) -> void:
	# Must pick keep or release; cancel means release.
	if visible and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_release()
