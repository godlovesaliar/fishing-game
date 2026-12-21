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
## Credits can reuse them:  await StudioIntro.play_all()

signal finished

const CLIPS := [
	"res://assets/video/studio/studio_myster_b.ogv",
	"res://assets/video/studio/studio_claude.ogv",
	"res://assets/video/studio/studio_godot.ogv",
]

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
		_end()
		return
	_player.stream = load(_queue.pop_front())
	_player.play()


func _end() -> void:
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
