extends Node
## Background music. The menu loops one song (friends.ogg). In play, the lake's calm
## piece comes and goes, with a quiet stretch between plays so nature can be heard
## (tools and notes: the project's music folder).
##
## A fight has its own, faster piece. It starts the instant the hook sets (its first
## bar is the sting) and cuts the calm one off. Drums, bass and a muted guitar carry
## it; the full guitars join when the line is loaded, and the rest only when it is
## close to breaking. A big fish gets the guitars all the way through.
## Under way in a boat or the truck, the travel song takes over from the lake's piece.
## Each bait shop has a radio going behind the counter; the lake's piece stops for it.
## Settings.music turns all of it off.

const MENU_TRACK := "res://assets/audio/friends.ogg"
const LEVELS := {"menu": 0.7, "game": 0.7, "off": 0.0}   # linear, 1 = as recorded
const FADE := 0.5   # linear volume per second
const SLOW_FADE := 0.2   # the calm piece making way for the travel song, and back

## Each lake's music, by map: its folder, and the tempo of the calm piece and the fight.
## A map that isn't here plays the last lake's (the drives between them do too).
const DIR := "res://assets/audio/music/"
const LAKES := {
	&"turner_pond": {"dir": "turner_pond/", "bpm": 66.0, "fight_bpm": 118.0},
	&"agawam_mill_pond": {"dir": "gwam/", "bpm": 70.0, "fight_bpm": 104.0},
	&"long_pond": {"dir": "long_pond/", "bpm": 76.0, "fight_bpm": 122.0},
	# not built yet: these play as soon as a map's id starts with the name here
	&"onota": {"dir": "onota/", "bpm": 72.0, "fight_bpm": 126.0},
	&"ct_river": {"dir": "ct_river/", "bpm": 84.0, "fight_bpm": 114.0},
	&"quabbin": {"dir": "quabbin/", "bpm": 54.0, "fight_bpm": 84.0},
	&"saltwater": {"dir": "saltwater/", "bpm": 66.0, "fight_bpm": 100.0},
	&"snipatuit": {"dir": "snipatuit/", "bpm": 62.0, "fight_bpm": 110.0},
}
const CALM: Array[String] = ["base", "lead_a", "lead_b"]   # one lead or the other each time
const FIGHT: Array[String] = ["fight_pulse", "fight_drive", "fight_panic"]

## When the fight's layers come in and drop out, as line tension (1 = it breaks).
## Tension is averaged over TENSION_SMOOTH seconds, so a single jerk doesn't count.
## Reeling hard against the usual drag sits near 0.72: that much is only the light layer.
const DRIVE_IN := 0.76
const DRIVE_OUT := 0.73
const PANIC_IN := 0.86
const PANIC_OUT := 0.8
const PANIC_IN_BIG := 0.68   # a big fish gets there sooner, in bursts:
const PANIC_BURST := 8.0     # seconds on, then
const PANIC_REST := 15.0     # seconds before the next one
const TENSION_SMOOTH := 0.6
const LAYER_HOLD := 3.0      # seconds a layer stays before it can drop out

const AFTER_FIGHT := 2.5   # seconds of quiet before the calm piece picks up again
const GAP := Vector2(6.0, 14.0)   # seconds of quiet between plays (the piece has its own silences)
const FIRST_GAP := 3.0

## The song on each shop's radio, by map. The files are mixed to sound like a small speaker.
## ready for their shops: danny (CT River), wayne (Onota), kyle (Quabbin)
const RADIO_DIR := "res://assets/audio/music/radio/"
const RADIO := {
	&"turner_pond": "bruce",
	&"agawam_mill_pond": "harry",
	&"onota_lake": "wayne",
	&"long_pond": "harry",   # stand-in: Ralph's own song isn't written yet
}
const RADIO_LEVEL := 0.4

const TRAVEL_TRACK := "res://assets/audio/music/travel.ogg"
const TRAVEL_LEVEL := 0.5
const TRAVEL_AFTER := 14.0   # seconds under way before it starts: a hop to the next spot isn't travel
const TRAVEL_AFTER_ROAD := 4.0   # on the drive between lakes
const TRAVEL_AFTER_WATER := 7.0  # in a boat, where the rod has to be put away first: that already says you're off
const TRAVEL_GRACE := 8.0    # and stopped before it gives up (a turn, a stop sign)
const TRAVEL_RESUME := 180.0 # off again within this: it picks up where it left off
const AFTER_TRAVEL := 1.0    # quiet on arrival, before the lake's piece

var _menu: AudioStreamPlayer
var _lake: AudioStreamPlayer
var _battle: AudioStreamPlayer
var _hit: AudioStreamPlayer
var _radio: AudioStreamPlayer
var _radio_on := false
var _travel: AudioStreamPlayer
var _travel_on := false
var _angling := false
var _travel_t := 0.0      # how long under way, or stopped, against the current state
var _travel_pos := 0.0
var _travel_left := -1.0e6   # when it last stopped, in seconds
var _lake_id := &""
var _loading := PackedStringArray()   # files on their way in from the background
var _calm: AudioStreamSynchronized
var _calm_from := 0.0     # where the calm piece picks up after a fight
var _lead := 1            # which lead it plays this time
var _mode := "off"
var _gap := FIRST_GAP
var _layers: AudioStreamSynchronized   # the fight's
var _fighting := false
var _big := false
var _tension := 0.0
var _level: Array[float] = [1.0, 1.0, 0.0]   # each fight layer's volume now
var _on: Array[bool] = [true, false, false]
var _hold: Array[float] = [0.0, 0.0, 0.0]    # seconds each one still has to stay
var _burst := 0.0         # where a big fish is in its burst and rest
var _land: AudioStream
var _land_in := -1.0      # seconds until the landing hit


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps going while the game is paused
	_menu = _make_player()
	_lake = _make_player()
	_battle = _make_player()
	_hit = _make_player()
	_radio = _make_player()
	_travel = _make_player()
	if ResourceLoader.exists(MENU_TRACK):
		var s = load(MENU_TRACK)
		if s and "loop" in s:
			s.loop = true
		_menu.stream = s


func _make_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = -80.0
	add_child(p)
	return p


## The lake whose music a map plays, or "" for the drives in between.
func _lake_for(map_id: StringName) -> StringName:
	for id: StringName in LAKES:
		if String(map_id).begins_with(id):
			return id
	return &""


## Fetches one lake's music in the background, so nothing waits for it: not the start of
## the game, not the way into a lake. Only the lake you're at is kept in memory.
func _load_lake(id: StringName) -> void:
	var files := PackedStringArray()
	for n in CALM + FIGHT + ["land"]:
		files.append(DIR + LAKES[id].dir + n + ".ogg")
	if _travel.stream == null:
		files.append(TRAVEL_TRACK)
	for f in files:
		if not ResourceLoader.exists(f):
			return
	_lake_id = id
	_lake.stop()
	_battle.stop()
	_calm = null
	_layers = null
	_calm_from = 0.0
	for f in files:
		ResourceLoader.load_threaded_request(f)
	_loading = files


func _finish_loading() -> void:
	for f in _loading:
		if ResourceLoader.load_threaded_get_status(f) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	var got := {}
	for f in _loading:
		got[f] = ResourceLoader.load_threaded_get(f)
	_loading.clear()
	if got.values().has(null):
		push_warning("Music: couldn't load everything for %s" % _lake_id)
		return
	if got.has(TRAVEL_TRACK):
		got[TRAVEL_TRACK].loop = true
		_travel.stream = got[TRAVEL_TRACK]
	_calm = _stack(CALM)
	_layers = _stack(FIGHT)
	for i in FIGHT.size():   # after the last bar, back to the one after the sting
		var s = _layers.get_sync_stream(i)
		s.loop = true
		s.loop_offset = _fight_bar()
	_lake.stream = _calm
	_battle.stream = _layers
	_land = load(DIR + LAKES[_lake_id].dir + "land.ogg")


func _stack(names: Array[String]) -> AudioStreamSynchronized:
	var st := AudioStreamSynchronized.new()
	st.stream_count = names.size()
	for i in names.size():
		st.set_sync_stream(i, load(DIR + LAKES[_lake_id].dir + names[i] + ".ogg"))
	return st


## "menu", "game" or "off".
func set_mode(mode: String) -> void:
	_radio_on = false
	_fighting = false
	_land_in = -1.0
	if mode != "game":
		_travel_on = false
	else:
		if _mode != "game":
			_gap = FIRST_GAP
		var id := _lake_for(GameState.map_id)
		if id == &"" and _lake_id == &"":   # a save made on the road
			id = &"turner_pond"
		if id != &"" and id != _lake_id:
			_load_lake(id)
			_gap = FIRST_GAP
	_mode = mode


## Into a bait shop: its radio is on, partway through the song, as if it never stops.
func shop_enter(map_id: StringName) -> void:
	var path: String = RADIO_DIR + RADIO.get(map_id, "") + ".ogg"
	if not RADIO.has(map_id) or not ResourceLoader.exists(path):
		return
	var s = load(path)
	s.loop = true
	if _radio.stream != s:
		_radio.stop()
		_radio.stream = s
	_radio_on = true


func shop_leave() -> void:
	_radio_on = false
	_gap = maxf(_gap, FIRST_GAP)


## Called every frame of play: is the boat or truck moving? fishing (casting, or the rod
## out in a boat) ends the song and brings the lake's piece straight back.
func travel(moving: bool, dt: float, fishing := false, on_water := false) -> void:
	_angling = fishing
	if fishing or _travel.stream == null or _mode != "game":
		_travel_on = false
		_travel_t = 0.0
		return
	if moving == _travel_on:
		_travel_t = 0.0
		return
	_travel_t += dt
	if _travel_t >= (_travel_after(on_water) if moving else TRAVEL_GRACE):
		_travel_on = moving
		_travel_t = 0.0


func _travel_after(on_water: bool) -> float:
	if on_water:
		return TRAVEL_AFTER_WATER
	return TRAVEL_AFTER if _lake_for(GameState.map_id) != &"" else TRAVEL_AFTER_ROAD


## Where the calm piece stopped, to pick up from there at the next chord.
func _keep_place() -> void:
	if _lake.playing:
		var two_bars: float = 8.0 * 60.0 / LAKES[_lake_id].bpm
		_calm_from = ceilf(_lake.get_playback_position() / two_bars) * two_bars


## A fish is on. big: the guitars play throughout.
func fight_start(big := false) -> void:
	if _mode != "game" or _layers == null:
		return
	_fighting = true
	_big = big
	_tension = 0.0
	_burst = 0.0
	_land_in = -1.0
	_travel_on = false
	_travel.stop()
	_keep_place()
	_level = [1.0, 1.0, 0.0]   # the sting is in the first two
	_on = [true, false, false]
	_hold = [0.0, 0.0, 0.0]
	if Settings.music:
		_start_battle(0.0)


## Every frame of the fight: line tension, 1 = it breaks.
func fight_tension(frac: float, dt: float) -> void:
	_tension = lerpf(_tension, frac, 1.0 - exp(-dt / TENSION_SMOOTH))


## The fight is over: landed, or lost.
func fight_end(landed: bool) -> void:
	if not _fighting:
		return
	_fighting = false
	_gap = AFTER_FIGHT
	if landed and _battle.playing:   # the last hit lands on the next beat
		var beat := _fight_bar() / 4.0
		_land_in = beat - fmod(_battle.get_playback_position() + AudioServer.get_time_since_last_mix(), beat)


func _start_battle(from: float) -> void:
	for i in FIGHT.size():
		_layers.set_sync_stream_volume(i, linear_to_db(maxf(_level[i], 0.0001)))
	_battle.volume_db = linear_to_db(LEVELS.game)
	_battle.play(from)


func _process(dt: float) -> void:
	if not _loading.is_empty():
		_finish_loading()
	var on: bool = Settings.music
	_fade(_menu, LEVELS.menu if on and _mode == "menu" else 0.0, dt, true)
	if on and _radio_on and not _radio.playing:
		_radio.play(fmod(Time.get_ticks_msec() / 1000.0, _radio.stream.get_length()))
	_fade(_radio, RADIO_LEVEL if on and _radio_on else 0.0, dt, false)
	var going := on and _travel_on and not _radio_on
	_run_travel(going, dt)
	if _layers == null:
		return
	_run_fight(on and _mode == "game", dt)
	var playing := on and _mode == "game" and not _radio_on and not going and not _travel.playing and not _battle.playing and not _fighting
	if playing and not _lake.playing:
		_gap -= dt
		if _gap > 0.0:
			return
		_gap = randf_range(GAP.x, GAP.y)
		if _calm_from >= _calm.get_length() - 20.0:
			_calm_from = 0.0
		if _calm_from == 0.0:
			_lead = 3 - _lead
		_calm.set_sync_stream_volume(_lead, 0.0)
		_calm.set_sync_stream_volume(3 - _lead, -80.0)
		_lake.volume_db = linear_to_db(LEVELS.game)
		_lake.play(_calm_from)
		_calm_from = 0.0
	if going:
		_keep_place()
	elif playing and _lake.playing:
		_calm_from = 0.0   # it stopped before the song had to
	_fade(_lake, LEVELS.game if playing else 0.0, dt * (40.0 if _fighting else SLOW_FADE / FADE if going else 1.0), false)


func _run_travel(want: bool, dt: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if want and not _travel.playing and not _lake.playing:   # the calm piece fades out first
		_travel.play(_travel_pos if now - _travel_left < TRAVEL_RESUME else 0.0)
	if _travel.playing:
		_travel_pos = _travel.get_playback_position()
		_travel_left = now
		_gap = AFTER_TRAVEL
	_fade(_travel, TRAVEL_LEVEL if want else 0.0, dt * (1.0 if want or _angling else SLOW_FADE / FADE), false)


func _run_fight(on: bool, dt: float) -> void:
	if not _fighting:
		if not on:
			_land_in = -1.0
		if _land_in >= 0.0:
			_land_in -= dt
			if _land_in > 0.0:
				return
			_play_hit(_land)
			_land_in = -1.0
		_fade(_battle, 0.0, dt * 20.0, false)
		if not on:
			_fade(_hit, 0.0, dt, false)
		return
	if not on:
		_fade(_battle, 0.0, dt, false)
		return
	if not _battle.playing:   # music switched on in the middle of a fight
		_start_battle(_fight_bar())
	if _battle.get_playback_position() < _fight_bar() - 0.03:   # still the sting
		return
	_layer(1, _big or _tension > DRIVE_IN, _tension > DRIVE_OUT, dt)
	var close := _tension > PANIC_IN   # to breaking
	_burst = fposmod(_burst + dt, PANIC_BURST + PANIC_REST) if _big and (_on[2] or _burst > 0.0) else 0.0
	var burst := _big and _tension > PANIC_IN_BIG and _burst < PANIC_BURST - LAYER_HOLD
	_layer(2, close or burst, _tension > PANIC_OUT and not _big, dt)


## Brings one fight layer in fast, or lets it go once it has had its time.
func _layer(i: int, want: bool, keep: bool, dt: float) -> void:
	_hold[i] -= dt
	if want:
		_on[i] = true
		_hold[i] = LAYER_HOLD
	elif not keep and _hold[i] <= 0.0:
		_on[i] = false
	_level[i] = move_toward(_level[i], 1.0 if _on[i] else 0.0, dt * (8.0 if _on[i] else 1.5))
	_layers.set_sync_stream_volume(i, linear_to_db(maxf(_level[i], 0.0001)))


func _play_hit(s: AudioStream) -> void:
	_hit.stream = s
	_hit.volume_db = linear_to_db(LEVELS.game)
	_hit.play()


func _fade(p: AudioStreamPlayer, want: float, dt: float, start: bool) -> void:
	if not p.playing:
		if not start or want <= 0.0 or p.stream == null:
			return
		p.volume_db = -80.0
		p.play()
	var cur := move_toward(db_to_linear(p.volume_db), want, dt * FADE)
	p.volume_db = linear_to_db(maxf(cur, 0.0001))
	if want <= 0.0 and cur <= 0.001:
		p.stop()


func _fight_bar() -> float:
	return 240.0 / LAKES[_lake_id].fight_bpm
