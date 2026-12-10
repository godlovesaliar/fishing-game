extends Node
## Sound effects from assets/audio (names as in the audio list). One-shots
## play on a small pool of players; *_loop sounds (looped in their import
## settings) run on their own player each, faded in and out by volume.

const DIR := "res://assets/audio/"
const POOL := 8

var _streams := {}          # name -> AudioStream
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _loops := {}            # name -> AudioStreamPlayer
var _loop_target := {}      # name -> target linear volume (0 = off)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for f in ResourceLoader.list_directory(DIR):
		if f.ends_with(".mp3") or f.ends_with(".ogg") or f.ends_with(".wav"):
			_streams[f.get_basename()] = load(DIR + f)
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


func has(sound: String) -> bool:
	return _streams.has(sound)


## Plays a one-shot. volume is linear (1 = as recorded); pitch varies a little.
func play(sound: String, volume: float = 1.0, pitch_jitter: float = 0.06) -> void:
	if not _streams.has(sound):
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL
	p.stream = _streams[sound]
	p.volume_db = linear_to_db(maxf(volume, 0.0001))
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()


## Keeps a loop playing at a volume (0 stops it, with a short fade).
func loop(sound: String, volume: float, pitch: float = 1.0) -> void:
	if not _streams.has(sound):
		return
	if not _loops.has(sound):
		var p := AudioStreamPlayer.new()
		p.stream = _streams[sound]
		p.volume_db = -60.0
		add_child(p)
		_loops[sound] = p
	_loop_target[sound] = volume
	var pl: AudioStreamPlayer = _loops[sound]
	pl.pitch_scale = pitch
	if volume > 0.0 and not pl.playing:
		pl.play()


func stop_loops() -> void:
	for k in _loop_target:
		_loop_target[k] = 0.0


func _process(dt: float) -> void:
	for k in _loops:
		var p: AudioStreamPlayer = _loops[k]
		if not p.playing:
			continue
		var cur := db_to_linear(p.volume_db)
		var target: float = _loop_target.get(k, 0.0)
		cur = move_toward(cur, target, dt * 4.0)
		p.volume_db = linear_to_db(maxf(cur, 0.0001))
		if target <= 0.0 and cur <= 0.001:
			p.stop()
