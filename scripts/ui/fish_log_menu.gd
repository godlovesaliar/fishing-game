class_name FishLogMenu
extends MenuBase
## One row per species on this map. Silhouettes for fish seen but not caught.

var map_data: MapData


func title() -> String:
	return "Fish Log  •  %s  •  %d%% complete" % [map_data.display_name, int(round(FishLog.completion(map_data) * 100))]


func build() -> void:
	for sp in map_data.species:
		var row := HBoxContainer.new()
		body.add_child(row)
		var pic := TextureRect.new()
		pic.texture = sp.sprite
		pic.custom_minimum_size = Vector2(72, 30)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var caught := FishLog.caught_count(sp.id)
		var seen := FishLog.is_seen(sp.id)
		if caught == 0:
			pic.modulate = Color(0, 0, 0, 0.85) if seen else Color(0, 0, 0, 0)
		row.add_child(pic)
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(300, 0)
		row.add_child(col)
		if caught > 0:
			var e: Dictionary = FishLog.entries[sp.id]
			var badge := FishLog.badge(sp)
			col.add_child(UiTheme.label("%s%s" % [sp.display_name, "   [%s]" % badge if badge != "" else ""], UiTheme.ACCENT))
			col.add_child(UiTheme.label("Caught %d  •  Best %s, %.1f in  •  on %s  •  first on day %d" % [
				caught, _lb_oz(float(e.best_weight)), float(e.best_length), e.best_lure, int(e.first_day)], UiTheme.TEXT))
			var n := UiTheme.label(sp.log_notes, UiTheme.MUTED)
			n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			n.custom_minimum_size = Vector2(300, 0)
			col.add_child(n)
		elif seen:
			col.add_child(UiTheme.label("%s  (seen, not caught)" % sp.display_name, UiTheme.TEXT))
			col.add_child(UiTheme.label("Seen underwater. Try different baits and times.", UiTheme.MUTED))
		else:
			col.add_child(UiTheme.label("???", UiTheme.MUTED))
			col.add_child(UiTheme.label("Not seen yet.", UiTheme.MUTED))
	var close_b := add_button("Close", close)
	close_b.alignment = HORIZONTAL_ALIGNMENT_CENTER


static func _lb_oz(w: float) -> String:
	var lb := int(floor(w))
	var oz := int(round((w - lb) * 16.0))
	if oz == 16:
		lb += 1
		oz = 0
	return "%d lb %d oz" % [lb, oz]
