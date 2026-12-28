extends CanvasLayer
## Mass Bass studio intros: Myster-B casts, the Claude Code lure lands, the
## Godot head fights the line and breaks free. Three videos in
## assets/video/studio (made by tools/video/build_studio_intros.py).
##
## At startup they play first, while main.tscn builds the world a slice at a time
## underneath (see Loading), so the load is hidden behind them. If they're skipped
## before the world is ready, Loading's black screen with its progress line takes over.
## The tree is paused while they run and any key, button or click skips to the next one.
##
## At startup a card follows them, before the main menu: the game's built for a DualSense.
## Any button moves on, or it does by itself after NOTICE_FOR seconds.
##
## Credits can reuse them:  await StudioIntro.play_all()

signal finished

const CLIPS := [
	"res://assets/video/studio/studio_myster_b.ogv",
	"res://assets/video/studio/studio_claude.ogv",
	"res://assets/video/studio/studio_godot.ogv",
]

## The DualSense card. The line is Booker's to write; "..." stands in until then.
const NOTICE := {"head": "Built for DualSense", "line": "...", "no_pad": "No controller found"}
const NOTICE_FOR := 6.0

var _notice: Control
var _notice_t := 0.0
var _player: VideoStreamPlayer
var _queue: Array = []
var _running := false
var _boot := false
var _was_paused := false


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	_player = VideoStreamPlayer.new()
	_player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player.expand = true
	_player.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # (the project default is nearest)
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.finished.connect(_next)
	add_child(_player)
	_boot_check.call_deferred()


## Only on a normal launch of the game (F5 or an exported build): not in
## headless tests, not when the editor runs some other scene, not with --no-intro.
func _boot_check() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if "--no-intro" in OS.get_cmdline_args() or "--no-intro" in OS.get_cmdline_user_args():
		return
	var cs := get_tree().current_scene
	if cs == null or cs.scene_file_path != ProjectSettings.get_setting("application/run/main_scene"):
		return
	_boot = true
	var music := get_node_or_null("/root/Music")
	if music:
		music.set_mode("off")   # (main has just asked for the menu music; it waits for us)
	play_all()


## Plays the three intros. Await it (or the finished signal) to know when they end.
func play_all() -> void:
	if _running:
		await finished
		return
	_queue = CLIPS.filter(func(p): return ResourceLoader.exists(p))
	if _queue.is_empty():
		_end.call_deferred()
		await finished
		return
	_running = true
	_was_paused = get_tree().paused
	get_tree().paused = true
	get_parent().move_child(self, -1)   # (last in the root, so we see input first)
	visible = true
	_next()
	await finished


func running() -> bool:
	return _running


## Skips the clip that is playing now.
func skip() -> void:
	if _running:
		_player.stop()
		_next()


func _next() -> void:
	if _queue.is_empty():
		if _boot and _notice == null:
			_show_notice()
		else:
			_end()
		return
	_player.stream = load(_queue.pop_front())
	_player.play()


func _show_notice() -> void:
	_player.stop()
	_player.visible = false
	_notice = Control.new()
	_notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.modulate.a = 0.0
	add_child(_notice)
	# (loaded here, not at the top: an autoload is compiled before the first frame)
	var g: GDScript = load("res://scripts/ui/gauges.gd")
	var theme_of: GDScript = load("res://scripts/ui/ui_theme.gd")
	var ink := Color("ece4d0")
	_notice.draw.connect(func():
		# the four face buttons, as they sit on the pad
		var c := Vector2(240, 92)
		for b in [["Triangle", Vector2(0, -20)], ["Cross", Vector2(0, 20)], ["Square", Vector2(-20, 0)], ["Circle", Vector2(20, 0)]]:
			_notice.draw_set_transform(c + b[1], 0.0, Vector2.ONE * 2.2)
			g.glyph(_notice, Vector2(-4.5, 0), b[0])
		_notice.draw_set_transform(Vector2.ZERO)
		var row := func(y: float, text: String, size: int, col: Color, font: Font):
			_notice.draw_string(font, Vector2(40, y), text, HORIZONTAL_ALIGNMENT_CENTER, 400, size, col)
		row.call(152.0, NOTICE.head, 18, ink, theme_of.title_font())
		row.call(174.0, NOTICE.line, 9, Color(ink, 0.8), theme_of.hud_font())
		if Input.get_connected_joypads().is_empty():
			row.call(200.0, NOTICE.no_pad, 9, Color("e07a5a"), theme_of.hud_font(true)))
	create_tween().tween_property(_notice, "modulate:a", 1.0, 0.4)


func _process(dt: float) -> void:
	if _notice == null:
		return
	_notice_t += dt
	_notice.queue_redraw()   # (a controller may turn up while it's showing)
	if _notice_t > NOTICE_FOR:
		_end()


func _end() -> void:
	if _notice:
		_notice.queue_free()
		_notice = null
	_player.visible = true
	_running = false
	visible = false
	_player.stop()
	_player.stream = null
	var loading := get_node_or_null("/root/Loading")
	if _boot and loading:
		get_tree().paused = loading.building()   # (still building: Loading lifts the pause when done)
	else:
		get_tree().paused = _was_paused
	if _boot:
		_boot = false
		var music := get_node_or_null("/root/Music")
		var gs := get_node_or_null("/root/GameState")
		if music:
			music.set_mode("menu" if (gs == null or gs.show_title) else "game")
	finished.emit()


func _input(event: InputEvent) -> void:
	if not _running:
		return
	get_viewport().set_input_as_handled()   # nothing underneath reacts while we play
	var pressed := (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) \
			and event.is_pressed() and not event.is_echo()
	if pressed:
		skip()
