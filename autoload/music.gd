extends Node
## Background music. One track for now (assets/audio/friends.ogg), looped:
## full on the main menu, quiet under gameplay. Plays on the master bus, so
## the Settings volume (and mute at 0%) covers it too.

const TRACK := "res://assets/audio/friends.ogg"
const LEVELS := {"menu": 0.7, "game": 0.22, "off": 0.0}   # linear, 1 = as recorded
const FADE := 0.5   # linear volume per second

var _player: AudioStreamPlayer
var _target := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps going while the game is paused
	_player = AudioStreamPlayer.new()
	_player.volume_db = -80.0
	add_child(_player)
	if ResourceLoader.exists(TRACK):
		var s = load(TRACK)
		if s and "loop" in s:
			s.loop = true
		_player.stream = s


## "menu", "game" or "off". Fades between levels; the track keeps its place
## when going menu -> game, so it doesn't restart.
func set_mode(mode: String) -> void:
	_target = LEVELS.get(mode, 0.0)
	if _target > 0.0 and _player.stream and not _player.playing:
		_player.play()


func _process(dt: float) -> void:
	if not _player.playing:
		return
	var cur := db_to_linear(_player.volume_db)
	cur = move_toward(cur, _target, dt * FADE)
	_player.volume_db = linear_to_db(maxf(cur, 0.0001))
	if _target <= 0.0 and cur <= 0.001:
		_player.stop()
