class_name CatchPopup
extends MenuBase
## Shown when a fish is landed: keep it for cash or release it for a
## conservation credit. Both fill the fish log.

var species: FishSpecies
var weight := 0.0
var length := 0.0
var lure_name := ""
var personal_best := false


func title() -> String:
	return "Nice catch!"


func build() -> void:
	var pic := TextureRect.new()
	pic.texture = species.sprite
	pic.custom_minimum_size = Vector2(150, 56)
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	body.add_child(pic)
	body.add_child(UiTheme.label(species.display_name, UiTheme.TEXT, UiTheme.TITLE_SIZE))
	body.add_child(UiTheme.label("%s   •   %.1f in   •   on %s" % [FishLogMenu._lb_oz(weight), length, lure_name], UiTheme.TEXT))
	if personal_best:
		body.add_child(UiTheme.label("New personal best!", UiTheme.GOOD))
	var value := GameState.fish_value(species, weight)
	var credit := int(round(species.release_credit))
	var row := HBoxContainer.new()
	body.add_child(row)
	var full := GameState.creel.size() >= GameState.CREEL_LIMIT
	add_button("Keep (sells for $%d)" % value if not full else "Creel full", _keep, row, not full)
	add_button("Release (+$%d credit)" % credit, _release, row)


func _keep() -> void:
	GameState.add_to_creel({"species": String(species.id), "weight": weight, "length": length, "lure": lure_name})
	close()


func _release() -> void:
	GameState.add_cash(int(round(species.release_credit)))
	close()


func _unhandled_input(event: InputEvent) -> void:
	# Must pick keep or release; cancel means release.
	if visible and (event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_release()
