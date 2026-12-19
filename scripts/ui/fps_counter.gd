extends Label
## The frame rate, top right: F3 turns it on and off anywhere, and so does "FPS counter"
## in Options and on the pause card (kept in Settings). Frames a second, the slowest frame
## of the last second, what the processor and the graphics card each spend on a frame (they
## still tell when the frame rate is held at the screen's own), and the look, so Painterly
## and Plain 3D can be compared.

const EVERY := 0.5          # seconds between readings

var look_name: Callable
var _t := 0.0
var _frames := 0
var _worst := 0.0
var _worst_was := 0.0       # the half second before's
var _cpu := 0.0
var _gpu := 0.0
var _was_on := false
var _began := 0             # when this frame's game code started (usec)
var _work := 0.0            # and how long it took, in ms (last frame)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_override("font", UiTheme.hud_font())
	add_theme_font_size_override("font_size", 8)
	add_theme_color_override("font_color", Gauges.INK)
	add_theme_color_override("font_shadow_color", Gauges.SHADOW)
	add_theme_constant_override("shadow_offset_x", 0)
	add_theme_constant_override("shadow_offset_y", 1)
	add_theme_constant_override("shadow_outline_size", 2)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	position = Vector2(336, 3)
	size = Vector2(140, 34)
	z_index = 100
	visible = false
	get_tree().process_frame.connect(func(): _began = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func(): _work = (Time.get_ticks_usec() - _began) / 1000.0)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		Settings.show_fps = not Settings.show_fps
		Settings.save_settings()
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	var on := Settings.show_fps
	if on != _was_on:
		_was_on = on
		visible = on
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)
		_reset()
		text = ""
	if not on:
		return
	_t += dt
	_frames += 1
	_worst = maxf(_worst, dt)
	var rid := get_viewport().get_viewport_rid()
	_cpu += _work + RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu()
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	if _t < EVERY:
		return
	text = "%d fps   low %d\nCPU %.1f ms   GPU %.1f ms\n%s" % [roundi(_frames / _t), roundi(1.0 / maxf(_worst, _worst_was)), _cpu / _frames, _gpu / _frames,
		look_name.call() if look_name.is_valid() else ""]
	var w := _worst
	_reset()
	_worst_was = w


func _reset() -> void:
	_t = 0.0
	_frames = 0
	_worst = 0.0
	_worst_was = 0.0
	_cpu = 0.0
	_gpu = 0.0
