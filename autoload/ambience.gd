extends Node
## The pond's own sound: looping beds that follow the hour, the season and the
## weather, places you hear as you walk up to them (the riffle and spillway, the
## vernal pool, a lit fire), and now and then a crow, a squirrel or a fish rising.
## Files live in assets/audio/nature (made by tools/audio/build_nature_sounds.py
## from the 99Sounds Nature Sounds pack), except the New England wildlife (wild_*) and
## the day birds, night insects and peepers (amb_frogs), made in ElevenLabs. Plays on the master bus like Music, so
## the Settings volume covers it.
##
## main.gd calls update() every frame with where the angler is.

const DIR := "res://assets/audio/nature/"
const FADE := 0.35          # linear volume per second, beds drift rather than snap
const HEAR := 14.0          # tiles: how far a riffle or the spillway carries
const FIRE_HEAR := 7.0

## Overall level of everything here (linear). Tuned under the music at 0.22.
var master := 0.9

var _beds := {}             # name -> AudioStreamPlayer
var _target := {}           # name -> linear volume
var _shots := {}            # name -> AudioStream
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _mode := "off"          # "game", "fishing", "menu" (in-game menu), "off" (title)
var _map: LakeMap
var _water_spots: Array[Vector2] = []    # riffles and the spillway, tiles
var _pools: Array[Vector2] = []          # vernal pools, tiles
var _wait := 6.0            # seconds to the next one-shot
var _rng := RandomNumberGenerator.new()

# what update() last heard about the angler
var _at := Vector2.INF
var _in_boat := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	for f in ResourceLoader.list_directory(DIR):
		if not f.ends_with(".ogg"):
			continue
		var s = load(DIR + f)
		var n := f.get_basename()
		if n.begins_with("amb_"):
			if "loop" in s:
				s.loop = true
			var p := AudioStreamPlayer.new()
			p.stream = s
			p.volume_db = -80.0
			add_child(p)
			_beds[n] = p
			_target[n] = 0.0
		else:
			_shots[n] = s
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


## The map, for where the moving water and the vernal pools are.
func setup(map: LakeMap) -> void:
	_map = map
	if not Story.changed.is_connected(_on_story):
		Story.changed.connect(_on_story)
	_water_spots.clear()
	_pools.clear()
	for sp in map.spots:
		match String(sp.kind):
			"riffle":
				_water_spots.append(sp.pos)
			"spillway":
				if not Story.active() or Story.flag("dam_flowing"):   # (story mode: jammed and quiet until cleared)
					_water_spots.append(sp.pos)
			"vernal":
				_pools.append(sp.pos)
	if Story.active() and Story.barrel == "gone":
		_pools.append(Story.INLET_FROGS)   # (the barrel's gone: the frogs are back at the inlet)


func _on_story() -> void:
	if not _map:
		return
	var short := Story.flag("dam_flowing") and _water_spots.size() < _map.spots.filter(func(sp): return String(sp.kind) in ["riffle", "spillway"]).size()
	if short or (Story.barrel == "gone" and not _pools.has(Story.INLET_FROGS)):
		setup(_map)


## "game", "fishing", "menu" or "off".
func set_mode(mode: String) -> void:
	_mode = mode


## Where the angler is (tiles) and whether they're on the water.
func update(at_tiles: Vector2, in_boat: bool) -> void:
	_at = at_tiles
	_in_boat = in_boat


func has(sound: String) -> bool:
	return _beds.has(sound) or _shots.has(sound)


## A one-shot from the nature set (e.g. "fish_jump" picks one of fish_jump_01..03).
func play(sound: String, volume: float = 1.0, pitch_jitter: float = 0.06) -> void:
	var pick := sound
	if not _shots.has(pick):
		var opts: Array = []
		for k in _shots:
			if String(k).begins_with(sound + "_"):
				opts.append(k)
		if opts.is_empty():
			return
		pick = opts[_rng.randi() % opts.size()]
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _shots[pick]
	p.volume_db = linear_to_db(maxf(volume * master, 0.0001))
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()


# ------------------------------------------------------------ levels

## 0..1 around a time of day (hours), wrapping midnight, flat top of `hold` hours.
static func _bump(h: float, centre: float, hold: float, edge: float) -> float:
	var d := absf(fposmod(h - centre + 12.0, 24.0) - 12.0)
	return clampf(1.0 - (d - hold) / edge, 0.0, 1.0)


## How loud each bed should be right now (linear), before the mode and master.
func levels() -> Dictionary:
	var h := WorldClock.hour()
	var season := WorldClock.season
	var w := String(WorldClock.weather)
	var day := WorldClock.daylight()
	var night := 1.0 - day
	var dawn := _bump(h, 6.0, 0.75, 1.5)
	var dusk := _bump(h, 19.75, 0.5, 1.5)
	var rain := w == "rain"
	var front := w == "cold_front"
	var fog := w == "foggy"

	var l := {}
	# birds: a dawn chorus, quieter through the day, near silent in winter
	var birds: float = (0.22 * day + 0.4 * dawn + 0.15 * dusk) * [1.0, 0.85, 0.55, 0.12][season]
	birds *= 0.3 if rain else (0.5 if front else (0.7 if fog else 1.0))
	l["amb_day_birds"] = birds
	# insects: summer and early fall nights, a little in late spring
	var bugs: float = clampf(night + 0.6 * dusk, 0.0, 1.0) * [0.12, 0.5, 0.35, 0.0][season]
	bugs *= 0.35 if rain else (0.3 if front else 1.0)
	l["amb_night_insects"] = bugs
	# frogs (spring peepers): loudest on spring nights, more after rain; louder still by a vernal pool
	var frogs: float = clampf(night + 0.8 * dusk, 0.0, 1.0) * [0.45, 0.1, 0.0, 0.0][season]
	frogs *= 1.3 if rain else (0.4 if front else 1.0)
	var near_pool := _near(_pools, 10.0)
	frogs += near_pool * clampf(night + dusk + 0.25, 0.0, 1.0) * [0.6, 0.25, 0.0, 0.0][season]
	l["amb_frogs"] = frogs
	l["amb_rain"] = 0.55 if rain else 0.0
	l["amb_wind"] = 0.4 if front else 0.0
	# moving water you walk up to
	var stream := _near(_water_spots, HEAR)
	l["amb_stream"] = 0.75 * stream * stream * (0.45 if season == 3 else 1.0)
	# water against the hull, only while you're afloat
	l["amb_lapping"] = 0.28 if _in_boat and season != 3 else 0.0
	# a lit fire close by
	var fire := 0.0
	if HomeBase.fire_lit() and _at != Vector2.INF:
		var d := _at.distance_to(Vector2(HomeBase.fire_tile) + Vector2(0.5, 0.5))
		fire = clampf(1.0 - d / FIRE_HEAR, 0.0, 1.0)
	l["amb_fire"] = 0.7 * fire * fire
	return l


## 1 standing on the nearest of the spots, 0 at `reach` tiles or more.
func _near(spots: Array[Vector2], reach: float) -> float:
	if _at == Vector2.INF:
		return 0.0
	var best := INF
	for s in spots:
		best = minf(best, _at.distance_to(s))
	return clampf(1.0 - best / reach, 0.0, 1.0)


func _process(dt: float) -> void:
	var scale := {"game": 1.0, "fishing": 0.75, "menu": 0.6, "off": 0.0}.get(_mode, 0.0) as float
	var l := levels()
	for k in _beds:
		_target[k] = float(l.get(k, 0.0)) * scale * master
	for k in _beds:
		var p: AudioStreamPlayer = _beds[k]
		var target: float = _target[k]
		if target > 0.0005 and not p.playing:
			p.volume_db = -80.0
			p.play(_rng.randf() * p.stream.get_length())   # start somewhere in the loop
		if not p.playing:
			continue
		var cur := db_to_linear(p.volume_db)
		cur = move_toward(cur, target, dt * FADE)
		p.volume_db = linear_to_db(maxf(cur, 0.0001))
		if target <= 0.0005 and cur <= 0.001:
			p.stop()
	if scale > 0.0 and not WorldClock.paused:
		_wait -= dt
		if _wait <= 0.0:
			_wait = _rng.randf_range(5.0, 16.0)
			_random_shot(scale)


## Now and then: a New England bird or animal that would be about at this hour and
## season, or a fish rising. Arrays are spring, summer, fall, winter.
func _random_shot(scale: float) -> void:
	var h := WorldClock.hour()
	var season := WorldClock.season
	var w := String(WorldClock.weather)
	var day := WorldClock.daylight()
	var night := 1.0 - day
	var dawn := _bump(h, 6.0, 0.75, 1.5)
	var dusk := _bump(h, 19.75, 0.5, 1.5)
	var rise := maxf(_bump(h, 6.5, 1.0, 1.5), _bump(h, 19.5, 1.0, 1.5))
	var dry := 0.3 if w == "rain" else 1.0
	var weights := {
		"crow": 0.4 * day * dry,
		"wild_chickadee": 0.5 * day * dry * [0.7, 0.6, 0.7, 0.9][season],
		"wild_redwing": 0.6 * day * dry * [1.0, 0.7, 0.1, 0.0][season],
		"wild_kingfisher": 0.3 * day * dry * [0.8, 0.8, 0.6, 0.0][season],
		"wild_dove": (0.5 * dawn + 0.15 * day) * dry * [1.0, 1.0, 0.5, 0.1][season],
		"wild_bluejay": 0.4 * day * dry * [0.5, 0.5, 1.0, 0.6][season],
		"wild_geese": 0.3 * day * dry * [0.6, 0.1, 1.0, 0.15][season],
		"wild_squirrel": 0.4 * day * (0.0 if w == "rain" else 1.0) * [0.8, 0.8, 1.0, 0.2][season],
		"wild_loon_wail": (0.5 * dawn + 0.6 * dusk + 0.25 * night) * dry * [0.7, 1.0, 0.3, 0.0][season],
		"wild_bullfrog": (0.9 * night + 0.4 * dusk) * [0.35, 1.0, 0.15, 0.0][season],
		"wild_barred_owl": 0.4 * night * dry * [1.0, 0.7, 0.8, 0.7][season],
		"wild_hawk": 0.3 * day * dry * [1.0, 0.8, 0.9, 0.5][season],
		"wild_eagle": (0.1 if GameState.at_home() else 0.25) * day * dry * [0.8, 0.8, 0.8, 1.0][season],
		"wild_osprey": 0.3 * day * dry * [1.0, 1.0, 0.4, 0.0][season],
		"wild_heron": (0.3 * dawn + 0.3 * dusk) * [0.8, 1.0, 0.8, 0.0][season],
		"wild_mallard": 0.35 * day * [1.0, 0.8, 1.0, 0.4][season],
		"wild_woodpecker": 0.35 * day * dry * [1.0, 0.6, 0.6, 0.7][season],
		"wild_deer_snort": (0.12 * dawn + 0.12 * dusk) * dry * [0.7, 0.7, 1.0, 0.5][season],
		"wild_buck_grunt": (0.35 * dawn + 0.35 * dusk) * dry * [0.0, 0.0, 1.0, 0.0][season],   # (the rut)
		"wild_greenfrog": (0.5 * night + 0.5 * dusk) * [0.4, 1.0, 0.1, 0.0][season],
		"wild_treefrog": 0.5 * night * [0.6, 1.0, 0.0, 0.0][season] * (1.6 if w == "rain" else 1.0),
		"wild_horned_owl": 0.35 * night * dry * [0.5, 0.4, 0.9, 1.0][season],
		"wild_whippoorwill": 0.3 * night * dry * [0.8, 1.0, 0.0, 0.0][season],
		"wild_loon_tremolo": (0.15 * day + 0.3 * dusk + 0.2 * night) * dry * [0.7, 1.0, 0.3, 0.0][season],
		"wild_beaver_slap": 0.25 * dusk * [1.0, 1.0, 1.0, 0.0][season],
		"wild_mosquito": (0.35 * dusk + 0.12 * night) * dry * [0.5, 1.0, 0.1, 0.0][season],
		"wx_gust": 1.6 if w == "cold_front" else 0.12,
		"fish_jump": (0.0 if season == 3 else 0.35 + 1.4 * rise) * (0.5 if w == "cold_front" else 1.0),
		"": 1.5,   # nothing this time
	}
	# how loud each one is, nearer or farther off
	var loud := {"crow": 0.35, "fish_jump": 0.4, "wild_bluejay": 0.25, "wild_chickadee": 0.25, "wild_barred_owl": 0.35, "wild_loon_wail": 0.35, "wild_bullfrog": 0.35}
	loud.merge({"wild_hawk": 0.25, "wild_eagle": 0.25, "wild_osprey": 0.22, "wild_deer_snort": 0.2, "wild_buck_grunt": 0.25,
		"wild_horned_owl": 0.35, "wild_loon_tremolo": 0.35, "wild_mosquito": 0.12, "wx_gust": 0.4, "wild_beaver_slap": 0.65})
	for k in weights:
		if k != "" and not _shots.has(k + "_01"):
			weights[k] = 0.0   # (no recording of it yet)
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var r := _rng.randf() * total
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			if k != "":
				play(k, float(loud.get(k, 0.3)) * _rng.randf_range(0.5, 1.0) * scale, 0.04)
			return
