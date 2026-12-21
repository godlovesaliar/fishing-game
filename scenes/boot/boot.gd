extends Node
## The first scene: black, nothing else. Godot has to compile every game script before
## main.tscn can open (about 7 s on Booker's PC), so the studio intros start here at once
## (StudioIntro) and main.tscn loads on a worker thread behind them, then takes over.

const MAIN := "res://scenes/main/main.tscn"

var _black: ColorRect


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # (the intros pause the tree)
	var layer := CanvasLayer.new()
	add_child(layer)
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_black)
	if ResourceLoader.load_threaded_request(MAIN, "", true) != OK:
		get_tree().change_scene_to_file.call_deferred(MAIN)
		set_process(false)


func _process(_dt: float) -> void:
	match ResourceLoader.load_threaded_get_status(MAIN):
		ResourceLoader.THREAD_LOAD_LOADED:
			set_process(false)
			get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(MAIN))
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			set_process(false)
			get_tree().change_scene_to_file(MAIN)
