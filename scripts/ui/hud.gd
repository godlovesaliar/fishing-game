class_name Hud
extends Control
## Top bar (cash, day, time, weather, water temp), gear readout, context
## prompts along the bottom, and short toast messages.

var top_left: Label
var energy_label: Label
var depth_label: Label
var top_right: Label
var prompt_label: Label
var toast_label: Label
var _toast_t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := ColorRect.new()
	bar.color = Color(0, 0, 0, 0.45)
	bar.position = Vector2.ZERO
	bar.size = Vector2(480, 12)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	top_left = UiTheme.shadow_label("")
	top_left.position = Vector2(4, 0)
	add_child(top_left)
	depth_label = UiTheme.shadow_label("")
	depth_label.position = Vector2(296, 244)
	depth_label.size = Vector2(180, 12)
	depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	depth_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.85))
	add_child(depth_label)
	energy_label = UiTheme.shadow_label("")
	energy_label.position = Vector2(4, 13)
	add_child(energy_label)
	top_right = UiTheme.shadow_label("")
	top_right.position = Vector2(176, 0)
	top_right.size = Vector2(300, 12)
	top_right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(top_right)
	prompt_label = UiTheme.shadow_label("")
	prompt_label.position = Vector2(4, 256)
	prompt_label.size = Vector2(472, 12)
	add_child(prompt_label)
	toast_label = UiTheme.shadow_label("")
	toast_label.position = Vector2(20, 22)
	toast_label.size = Vector2(440, 12)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_color_override("font_color", UiTheme.ACCENT)
	add_child(toast_label)


func _process(dt: float) -> void:
	top_left.text = "$%d   Day %d   %s   %s   Water %d°F" % [
		GameState.cash, WorldClock.day, WorldClock.time_text(), WorldClock.weather_text(), int(round(WorldClock.water_temp_f()))]
	energy_label.visible = Camp.enabled
	if Camp.enabled:
		energy_label.text = "Energy %d%%   Fed %d%%%s" % [int(round(Camp.energy)), int(round(Camp.fullness)),
			"   Well fed" if Camp.is_well_fed() else ("   Tired" if Camp.energy < Camp.ENERGY_LOW else "")]
		energy_label.add_theme_color_override("font_color", UiTheme.GOOD if Camp.is_well_fed() else (UiTheme.BAD if Camp.energy < Camp.ENERGY_LOW else UiTheme.MUTED))
	var lure := GameState.lure()
	var lure_txt := "%s x%d" % [lure.display_name, GameState.lure_count(lure.id)] if lure else "-"
	top_right.text = "%s  •  %s  •  %s  •  Drag %d%%" % [
		GameState.rod().display_name.replace(" Rod", ""), GameState.line().display_name, lure_txt, int(round(GameState.drag * 100.0))]
	if _toast_t > 0.0:
		_toast_t -= dt
		toast_label.modulate.a = clampf(_toast_t, 0.0, 1.0)


func set_prompts(pairs: Array) -> void:
	prompt_label.text = GameInput.prompt(pairs)


func toast(text: String, secs: float = 3.5) -> void:
	toast_label.text = text
	_toast_t = secs
	toast_label.modulate.a = 1.0
