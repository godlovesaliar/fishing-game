extends Node
## Player options (Options on the main menu and on the pause card), kept in
## user://settings.cfg (apart from the save game, so starting over keeps them).

const PATH := "user://settings.cfg"

var volume := 0.8        # master volume, 0..1
var music := true        # background music on / off (Music)
var fullscreen := false
var rumble := true       # controller rumble (PadFX)
var show_fps := false    # the frame rate in the corner (FpsCounter; F3 or Options)
var tips := true         # a new story's button cards (Lessons)
var look := 3            # the 3D look (main.gd LOOK_NAMES): 1 Painterly, 3 Hybrid, 0 Plain 3D


func _ready() -> void:
	load_settings()
	apply()


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	volume = clampf(float(cf.get_value("audio", "volume", volume)), 0.0, 1.0)
	music = bool(cf.get_value("audio", "music", music))
	fullscreen = bool(cf.get_value("video", "fullscreen", fullscreen))
	rumble = bool(cf.get_value("controls", "rumble", rumble))
	show_fps = bool(cf.get_value("video", "show_fps", show_fps))
	tips = bool(cf.get_value("controls", "tips", tips))
	look = int(cf.get_value("video", "look_pick", look))   # (was "look": everyone starts over on Hybrid)


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "volume", volume)
	cf.set_value("audio", "music", music)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("controls", "rumble", rumble)
	cf.set_value("controls", "tips", tips)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("video", "look_pick", look)
	cf.save(PATH)


## The options both menus list: [label, key].
const OPTIONS := [
	["Music", "music"],
	["Volume", "volume"],
	["Fullscreen", "fullscreen"],
	["FPS counter", "show_fps"],
	["Rumble", "rumble"],
	["Button tips", "tips"],
]


## An option's value as the menus write it.
func value_text(key: String) -> String:
	if key == "volume":
		return "%d%%" % roundi(volume * 100.0)
	return "on" if get(key) else "off"


## Steps an option (dir: 1 or -1; on / off ones just flip), applies it and saves.
## wrap: volume goes back to 0 past the top (Cross only steps up).
func change(key: String, dir := 1, wrap := false) -> void:
	if key == "volume":
		var v := volume + 0.1 * dir
		if wrap and v > 1.001:
			v = 0.0
		volume = clampf(snappedf(v, 0.1), 0.0, 1.0)
	else:
		set(key, not get(key))
		if key == "rumble" and rumble:
			PadFX.rumble(0.3, 0.2, 0.15)
	apply()
	save_settings()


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
