extends Node
## Sound effects from assets/audio (names as in the audio list). One-shots
## play on a small pool of players; *_loop sounds (looped in their import
## settings) run on their own player each, faded in and out by volume.

const DIR := "res://assets/audio/"
const POOL := 12

var _streams := {}          # name -> AudioStream, loaded the first time it plays (or warmed after the boot)
var _paths := {}            # name -> file
var _warming: Array = []    # paths being read in on threads, after the game has loaded
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _loops := {}            # name -> AudioStreamPlayer
var _loop_target := {}      # name -> target linear volume (0 = off)
var _last_take := {}        # name -> the take play_any used last
var _voice: AudioStreamPlayer   # one person talks at a time


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# (only the names here: reading in a few hundred files held up the first frame at boot)
	for f in ResourceLoader.list_directory(DIR):
		if f.ends_with(".mp3") or f.ends_with(".ogg") or f.ends_with(".wav"):
			_paths[f.get_basename()] = DIR + f
	_warm_later()
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_voice = AudioStreamPlayer.new()
	add_child(_voice)


## Once the game is up: the rest read in on threads, so a first play doesn't hitch.
func _warm_later() -> void:
	var ld := get_node_or_null("/root/Loading")
	if ld == null or DisplayServer.get_name() == "headless":
		return
	while not ld.get("_booted") or ld.active:   # (the boot load first: it needs the disk more)
		await get_tree().create_timer(0.5, true, false, true).timeout
	for k in _paths:
		if not _streams.has(k) and ResourceLoader.load_threaded_request(_paths[k]) == OK:
			_warming.append(k)


func _stream(sound: String) -> AudioStream:
	var s: AudioStream = _streams.get(sound)
	if s == null:
		s = load(_paths[sound])
		_keep(sound, s)
	return s


func _keep(sound: String, s: AudioStream) -> void:
	if s is AudioStreamOggVorbis and sound.ends_with("_loop"):
		s.loop = true
	_streams[sound] = s


func has(sound: String) -> bool:
	return _paths.has(sound)


## Plays a one-shot. volume is linear (1 = as recorded); pitch varies a little.
func play(sound: String, volume: float = 1.0, pitch_jitter: float = 0.06) -> void:
	if not _paths.has(sound):
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL
	p.stream = _stream(sound)
	p.volume_db = linear_to_db(maxf(volume, 0.0001))
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()


## Plays one of the numbered takes of a sound ("step_grass" -> step_grass_01, _02...),
## never the same one twice running.
func play_any(sound: String, volume: float = 1.0, pitch_jitter: float = 0.06) -> void:
	var take := _pick_take(sound)
	if take != "":
		play(take, volume, pitch_jitter)


## Someone mumbles one of the numbered takes, cutting off whatever was being said.
func speak(sound: String, volume: float = 1.0, pitch: float = 1.0) -> void:
	var take := _pick_take(sound)
	if take == "":
		return
	_voice.stream = _stream(take)
	_voice.volume_db = linear_to_db(maxf(volume, 0.0001))
	_voice.pitch_scale = pitch + randf_range(-0.02, 0.02)
	_voice.play()


func hush() -> void:
	_voice.stop()


func _pick_take(sound: String) -> String:
	var n := 0
	while _paths.has("%s_%02d" % [sound, n + 1]):
		n += 1
	if n == 0:
		return ""
	var i := randi_range(1, n)
	if n > 1 and i == int(_last_take.get(sound, 0)):
		i = i % n + 1
	_last_take[sound] = i
	return "%s_%02d" % [sound, i]


## Keeps a loop playing at a volume (0 stops it, with a short fade).
func loop(sound: String, volume: float, pitch: float = 1.0) -> void:
	if not _paths.has(sound):
		return
	if not _loops.has(sound):
		var p := AudioStreamPlayer.new()
		p.stream = _stream(sound)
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
	if not _warming.is_empty():
		var k: String = _warming[0]
		var st := ResourceLoader.load_threaded_get_status(_paths[k])
		if st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_warming.pop_front()
			if st == ResourceLoader.THREAD_LOAD_LOADED and not _streams.has(k):
				_keep(k, ResourceLoader.load_threaded_get(_paths[k]))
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
