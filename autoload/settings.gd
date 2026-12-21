extends Node
## Player options from the main menu, kept in user://settings.cfg (apart from the
## save game, so starting over keeps them).

const PATH := "user://settings.cfg"

var volume := 0.8        # master volume, 0..1
var fullscreen := false
var rumble := true       # controller rumble (PadFX)
var show_fps := false    # the frame rate in the corner (FpsCounter; F3 or Options)
var look := 1            # the 3D look (main.gd LOOK_NAMES): 1 Painterly, 3 Hybrid, 0 Plain 3D


func _ready() -> void:
	load_settings()
	apply()


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	volume = clampf(float(cf.get_value("audio", "volume", volume)), 0.0, 1.0)
	fullscreen = bool(cf.get_value("video", "fullscreen", fullscreen))
	rumble = bool(cf.get_value("controls", "rumble", rumble))
	show_fps = bool(cf.get_value("video", "show_fps", show_fps))
	look = int(cf.get_value("video", "look", look))


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "volume", volume)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("controls", "rumble", rumble)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("video", "look", look)
	cf.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	var now := DisplayServer.window_get_mode()
	var is_full := now == DisplayServer.WINDOW_MODE_FULLSCREEN or now == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if is_full != fullscreen:
		DisplayServer.window_set_mode(want)
