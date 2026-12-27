class_name OtherAnglers
extends Node3D
## Other anglers on the lakes past Turner Pond (Turner is yours alone). Each one is built
## from the Create an Angler parts (AnglerLook.random), gets a made-up name, and is one of
## three kinds (Booker):
##   friendly - chats, and may share a tip or a secret (the 'Gwam's local has the
##              water-clearing tip for Turner)
##   passive  - short answers if you talk to them
##   hostile  - moves in on your spot when you're catching a lot
## Passive and hostile anglers get mad if you fish too close to them.
##
## The standoff (Booker, 2026-12-23): when one is mad at you or has moved in on your spot,
## you can wave them off (Square, from the bank or your boat). They shout and shake a fist
## back until their nerve runs out, then motor off in a huff. Landing a fish in front of
## them costs them more nerve than a gesture, and landing one of their own gives some back.
## Seeing off a spot thief wins you a lure they left behind, and they leave you be all day.
##
## Where they go comes from the map's spots: "angler_local" / "angler_shore" (x,y facing)
## stand on the bank; "angler_boats" (x,y count) is where the boats put in; the boats move
## between "fishing_hole" spots, sit and cast, land a fish now and then, and take a hole
## so you have to fish somewhere else. They head in at dark.
##
## The words are Booker's (Story.ANGLERS).

signal said(text: String)

const FIRST := {   # by body (AnglerLook)
	"m": ["Dave", "Mike", "Steve", "Rick", "Tommy", "Joe", "Kevin", "Paulie", "Dennis", "Gary", "Frank",
		"Ray", "Eddie", "Manny", "Carlos", "Jimmy", "Bobby", "Terry", "Walt", "Gil", "Nate"],
	"f": ["Donna", "Sue", "Linda", "Karen", "Patty", "Deb", "Jen", "Lisa", "Rose", "Terry"],
}
const LAST := ["Sullivan", "Medeiros", "Souza", "Murphy", "Pacheco", "Doherty", "Gomes", "Rapoza",
	"Costa", "Brennan", "Fontaine", "Lopes", "Kelley", "Raposo", "Haskell", "Tavares", "Gifford",
	"Almeida", "Burgess", "Cabral", "Swift", "Besse", "Mendes", "Allen"]

const BOAT_SPEED := 2.2        # tiles a second under way
const TURN_RATE := 1.6         # radians a second
const CAST_RANGE := Vector2(4.0, 7.0)   # tiles out
const WAIT_RANGE := Vector2(6.0, 12.0)  # seconds the lure sits before the next cast
const BITE_CHANCE := 0.14      # per cast
const FIGHT_RANGE := Vector2(4.0, 8.0)
const STAY_RANGE := Vector2(70.0, 160.0)   # seconds at a hole before moving on
const TOO_CLOSE := 3.2         # tiles: fish closer than this to a passive or hostile angler and they get mad
const MAD_SECS := 20.0
const HOT_CATCHES := 3         # this many fish in HOT_MINUTES game minutes, and a hostile angler moves in
const HOT_MINUTES := 90.0
const VOICE_LEVEL := 0.8
const VOICE_PITCH := 0.09       # each angler is pitched up or down by as much as this
const TALK_REACH := 1.8        # tiles (on foot); from a boat, BOAT_TALK_REACH
const BOAT_TALK_REACH := 4.0   # with either of you in a boat
const SHOUT_REACH := 7.0       # tiles: waving off someone who's after your spot
const MAD_REACH := 5.0         # ...or who's mad at you for crowding theirs
const NERVE := {"hostile": 2, "passive": 1}   # gestures they stand (a spot thief may have one more)
const NERVE_MAX := 4
const OUTFISHED := 2           # nerve lost when you land one in front of them
const REPLY_AFTER := 1.1       # seconds from your gesture to their answer
const HUFF := 1.6              # how much faster they motor off after losing
const GESTURES := ["fist", "shoo", "what"]   # (AnglerPose chores)
## What a spot thief may leave behind.
const LEFT_BEHIND: Array[StringName] = [&"spinnerbait", &"inline_spinner", &"squarebill_crank", &"jerkbait",
	&"chug_popper", &"hollow_frog", &"weedless_spoon", &"texas_worm", &"tube_jig"]

var w: IsoWorld
var npcs: Array = []           # see _npc()
var holes: Array[Vector2] = []
var _launch := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _astar: AStarGrid2D
var _catches: Array = []       # the player's catch times (absolute game minutes)
var _talk_mat: StandardMaterial3D


func build(world: IsoWorld) -> void:
	w = world
	if GameState.at_home():
		return   # (Turner Pond is yours alone)
	_rng.seed = hash(String(GameState.map_id)) + WorldClock.day * 7
	var boats := 0
	var shore: Array = []
	for sp in w.map.spots:
		var a: PackedFloat32Array = sp.args
		match String(sp.kind):
			"fishing_hole":
				holes.append(sp.pos)
			"angler_boats":
				_launch = sp.pos
				boats = int(a[0]) if a.size() > 0 else 2
			"angler_local":
				shore.append([sp.pos, a[0] if a.size() > 0 else 0.0, "friendly", true])
			"angler_shore":
				shore.append([sp.pos, a[0] if a.size() > 0 else 0.0, "friendly" if _rng.randf() < 0.5 else "passive", false])
	for s in shore:
		_npc(s[2], s[0], s[1], false, s[3])
	if w.map.frozen:   # (no boats: they walk out, and sit by a hole)
		for i in boats:
			var at := _launch + Vector2(-3.0 - 4.5 * i, 2.5 - 4.0 * (i % 2))
			_npc(["passive", "friendly", "passive"][i % 3], at, _rng.randf() * TAU, false, false)
		for n in npcs:
			n.lure = _lure_spot(n)
			n["ice"] = w.map.is_water(Vector2i((n.lure as Vector2).floor())) and w.map.on_ice(n.pos * LakeMap.TILE)
		return
	if boats > 0 and not holes.is_empty():
		_build_paths()
		var kinds := ["hostile", "passive", "friendly", "passive"]
		for i in boats:
			var n := _npc(kinds[i % kinds.size()], _launch + Vector2(i * 1.2, 0.6 * i), PI * 0.5, true, false)
			_go_to_hole(n, _free_hole(n))


# ------------------------------------------------------------ people

func _npc(kind: String, pos: Vector2, facing: float, in_boat: bool, local: bool) -> Dictionary:
	var a := Angler.new()
	add_child(a)
	a.remove_from_group("angler")   # (the player's look changes don't dress them)
	var look := AnglerLook.random(_rng)
	if look.body == "f":
		look.beard = ""
	a.restyle(look, {})
	a.set_lamp(0.0)
	var first: Array = FIRST["f" if look.get("body", "m") == "f" else "m"]
	var n := {
		"name": "%s %s" % [first[_rng.randi() % first.size()], LAST[_rng.randi() % LAST.size()]],
		"kind": kind, "local": local, "model": a, "boat": null, "pos": pos, "heading": facing,
		"face": facing, "state": "fish", "path": PackedVector2Array(), "hole": -1, "t": _rng.randf_range(1.0, 4.0),
		"stay": _rng.randf_range(STAY_RANGE.x, STAY_RANGE.y), "phase": "wait", "lure": pos + Vector2.from_angle(facing) * 5.0,
		"mad": 0.0, "caught": 0, "bob": null, "mood": null, "stealing": false,
		"nerve": int(NERVE.get(kind, 0)), "beaten": false, "outfished": false, "huff": false,
		"reply_t": 0.0, "argue_t": 0.0,
	}
	_give_voice(n, look)
	if in_boat:
		var b := (load(IsoWorld.BOAT_MODEL) as PackedScene).instantiate() as Node3D if ResourceLoader.exists(IsoWorld.BOAT_MODEL) else Node3D.new()
		b.scale = Vector3.ONE * IsoWorld.BOAT_SCALE
		var root := Node3D.new()
		root.add_child(b)
		add_child(root)
		n.boat = root
	var bob := MeshInstance3D.new()   # a red-and-white bobber where the line goes in
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	sm.radial_segments = 8
	sm.rings = 4
	bob.mesh = sm
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.9, 0.15, 0.12)
	bob.material_override = bm
	add_child(bob)
	n.bob = bob
	var mood := Label3D.new()   # "!" when they're mad at you
	mood.text = "!"
	mood.font_size = 64
	mood.pixel_size = 0.004
	mood.modulate = Color(0.95, 0.2, 0.15)
	mood.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mood.no_depth_test = true
	mood.visible = false
	add_child(mood)
	n.mood = mood
	a.set_fishing(true)
	npcs.append(n)
	return n


## One of four mumbling voices (young or old, man or woman), pitched a little differently
## for each angler. Passive ones are mostly old. Goes by the name, so it doesn't use up _rng.
func _give_voice(n: Dictionary, look: Dictionary) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = hash(String(n.name))
	var old := r.randf() < (0.8 if n.kind == "passive" else 0.4)
	if String(look.get("hair_color", "")) == "Gray":
		old = true
	n["voice"] = ("f" if look.get("body", "m") == "f" else "m") + ("o" if old else "y")
	n["pitch"] = 1.0 + r.randf_range(-VOICE_PITCH, VOICE_PITCH)


## They mumble: how is "hello", "talk", "mad" or "bye" (assets/audio/vo_angler_*).
static func speak(n: Dictionary, how: String, volume: float = 1.0) -> void:
	Sfx.speak("vo_angler_%s_%s_%s" % [n.get("voice", "my"), n.get("kind", "passive"), how],
		VOICE_LEVEL * volume, float(n.get("pitch", 1.0)))


## A boat's way from where it is to a hole, round the land (AStarGrid2D on the water tiles).
func _build_paths() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, w.map.width, w.map.height)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for y in w.map.height:
		for x in w.map.width:
			var t := Vector2i(x, y)
			if not w.map.is_water(t) or w.map.depth_at_tile(t) < 0.5:
				_astar.set_point_solid(t, true)


func _free_hole(n: Dictionary) -> int:
	var player := _player_tile()
	var best := -1
	var tries := 0
	while tries < 20:
		tries += 1
		var i := _rng.randi() % holes.size()
		if i == int(n.hole):
			continue
		var taken := false
		for o in npcs:
			if o != n and int(o.hole) == i:
				taken = true
		if taken or holes[i].distance_to(player) < 8.0:
			continue
		best = i
		break
	return best


func _go_to_hole(n: Dictionary, i: int) -> void:
	if i < 0:
		return
	_go_to(n, holes[i])
	n.hole = i


func _go_to(n: Dictionary, to: Vector2) -> void:
	var path := PackedVector2Array()
	if _astar:
		var a := Vector2i(n.pos.floor())
		var b := Vector2i(to.floor())
		if _astar.is_in_boundsv(a) and _astar.is_in_boundsv(b) and not _astar.is_point_solid(b):
			if _astar.is_point_solid(a):
				_astar.set_point_solid(a, false)
			for p in _astar.get_id_path(a, b):
				path.append(Vector2(p) + Vector2(0.5, 0.5))
	if path.is_empty():
		path.append(to)
	n.path = path
	n.state = "travel"
	(n.model as Angler).set_fishing(false)


# ------------------------------------------------------------ each frame

func _process(dt: float) -> void:
	if npcs.is_empty() or w == null or w.ow == null:
		return
	var dark := WorldClock.daylight() < 0.25
	var player := _player_tile()
	var p_fishing: bool = w.ow.player.state in [Player.State.AIM, Player.State.FLIGHT] or w.ow.player.get("fishing") == true
	for n in npcs:
		var a: Angler = n.model
		var gone: bool = dark and n.boat != null   # (the boats head in at dark)
		a.visible = not gone
		if n.boat:
			(n.boat as Node3D).visible = not gone
		(n.bob as Node3D).visible = not gone and n.state == "fish" and n.phase != "cast"
		if gone:
			continue
		# mad at you for crowding them
		n.mad = maxf(0.0, float(n.mad) - dt)
		if n.kind != "friendly" and not n.beaten and not n.stealing and n.mad <= 0.0 and p_fishing and player.distance_to(n.pos) < TOO_CLOSE:
			n.mad = MAD_SECS
			said.emit("%s: %s" % [n.name, _line(n.kind, "mad")])
			speak(n, "mad")
			if n.kind == "passive" and n.boat != null:
				_go_to_hole(n, _free_hole(n))   # (they'd rather move than argue)
		(n.mood as Label3D).visible = standoff(n)
		(n.mood as Label3D).position = a.position + Vector3(0, Angler.HEIGHT * 1.35, 0)
		# a hostile angler moves in on you when you're on a hot streak
		if n.kind == "hostile" and n.boat != null and not n.stealing and not n.beaten and n.state == "fish" and _hot():
			var near := _water_near(player, 2.6)
			if near != Vector2.INF:
				n.stealing = true
				n.nerve = int(NERVE.hostile) + _rng.randi() % 2
				n.hole = -1
				_go_to(n, near)
				said.emit("%s %s" % [n.name, "is moving in on your spot"])
				speak(n, "talk", 0.6)
		_argue(n, dt)
		if n.state == "travel":
			_travel(n, dt)
		elif float(n.reply_t) <= 0.0 and float(n.argue_t) <= 0.0:
			_fish(n, dt)
		_place(n, dt)


func _travel(n: Dictionary, dt: float) -> void:
	var path: PackedVector2Array = n.path
	if path.is_empty():
		_arrive(n)
		return
	var to := path[0]
	var d: Vector2 = to - n.pos
	if d.length() < 0.4:
		path.remove_at(0)
		n.path = path
		return
	var want := d.angle()
	n.heading = rotate_toward(float(n.heading), want, TURN_RATE * dt * 2.0)
	var speed := BOAT_SPEED * (HUFF if n.huff else 1.0) * clampf(1.0 - absf(angle_difference(float(n.heading), want)) / PI, 0.3, 1.0)
	n.pos += Vector2.from_angle(n.heading) * speed * dt


func _arrive(n: Dictionary) -> void:
	n.state = "fish"
	n.phase = "wait"
	n.huff = false
	n.t = _rng.randf_range(1.0, 3.0)
	n.stay = _rng.randf_range(STAY_RANGE.x, STAY_RANGE.y) * (2.0 if n.stealing else 1.0)
	n.face = float(n.heading) + _rng.randf_range(-1.2, 1.2)
	n.lure = _lure_spot(n)
	(n.model as Angler).set_fishing(true)


func _fish(n: Dictionary, dt: float) -> void:
	var a: Angler = n.model
	n.t = float(n.t) - dt
	if n.boat != null:
		n.stay = float(n.stay) - dt
		if n.stay <= 0.0 and (n.phase == "wait" or n.stay < -20.0):
			n.stealing = false
			_go_to_hole(n, _free_hole(n))
			return
	var lure3 := Vector3(n.lure.x, 0.02, n.lure.y)
	match String(n.phase):
		"wait":
			a.fish_tick(dt, 0.15, 0.08, lure3, false)
			if n.t <= 0.0:
				if _rng.randf() < BITE_CHANCE:
					n.phase = "fight"
					n.t = _rng.randf_range(FIGHT_RANGE.x, FIGHT_RANGE.y)
					a.hookset()
				elif w.map.frozen:   # (just a jig of the line)
					a.twitch(Vector2.UP)
					n.t = _rng.randf_range(WAIT_RANGE.x, WAIT_RANGE.y) * 0.5
				else:
					n.phase = "cast"
					n.t = 0.0
					a.set_fishing(false)
					a.aim()
		"cast":
			# wind up, swing, let the lure go (on a timer)
			n.t = float(n.t) + 2.0 * dt   # (counts up: this undoes the countdown above too)
			if n.t > 0.55 and a._hold_top:
				a.release()
			elif not a._hold_top and n.t > 1.0:
				a.follow_through()
				n.face = float(n.face) + _rng.randf_range(-0.6, 0.6)
				n.lure = _lure_spot(n)
				a.set_fishing(true)
				n.phase = "wait"
				n.t = _rng.randf_range(WAIT_RANGE.x, WAIT_RANGE.y)
		"fight":
			# the fish comes in toward the boat, thrashing now and then
			if not w.map.frozen:
				n.lure = (n.lure as Vector2).move_toward(n.pos, dt * 0.8)
			a.fish_tick(dt, 0.8, 0.65, lure3, true, _rng.randf() < 0.3)
			if n.t <= 0.0:
				n.phase = "land"
				a.set_fishing(false)
				n.t = a.act("land") + 0.4
				n.caught = int(n.caught) + 1
				if n.stealing:   # (out of your own spot, too)
					n.nerve = mini(int(n.nerve) + 1, NERVE_MAX)
					said.emit("%s: %s" % [n.name, _line(n.kind, "gloat")])
					speak(n, "talk")
		"land":
			if n.t <= 0.0 and w.map.frozen:
				n.phase = "wait"
				n.t = _rng.randf_range(WAIT_RANGE.x, WAIT_RANGE.y)
				a.set_fishing(true)
			elif n.t <= 0.0:
				n.phase = "cast"
				n.t = 0.0
				a.aim()


func _place(n: Dictionary, dt: float) -> void:
	var a: Angler = n.model
	var gh := 0.0
	if n.boat != null:
		var b: Node3D = n.boat
		b.position = Vector3(n.pos.x, sin(Time.get_ticks_msec() * 0.0017 + float(n.pos.x)) * 0.012 + 0.02, n.pos.y)
		b.rotation = Vector3(0, -float(n.heading), 0)
		var spot: Vector3 = IsoWorld.BOAT_SEAT if n.state == "travel" else IsoWorld.BOAT_STAND
		a.position = b.transform * (spot * IsoWorld.BOAT_SCALE)
		a.seated = false
		if n.state == "travel":
			if not a.busy():
				a.play("drive", 0.3)
			a.rotation.y = -float(n.heading) + PI / 2.0
		else:
			a.rotation.y = lerp_angle(a.rotation.y, -float(n.face) + PI / 2.0, clampf(dt * 4.0, 0.0, 1.0))
	else:
		gh = w.surface_h(n.pos.x, n.pos.y)
		a.position = Vector3(n.pos.x, gh, n.pos.y)
		a.rotation.y = lerp_angle(a.rotation.y, -float(n.face) + PI / 2.0, clampf(dt * 4.0, 0.0, 1.0))
	(n.bob as Node3D).position = Vector3(n.lure.x, 0.03 + sin(Time.get_ticks_msec() * 0.004) * 0.008, n.lure.y)


## Where a cast lands: out in front, on water.
func _lure_spot(n: Dictionary) -> Vector2:
	if w.map.frozen:
		return n.pos + Vector2.from_angle(float(n.face)) * 0.7
	for i in 8:
		var ang := float(n.face) + (0.0 if i == 0 else _rng.randf_range(-1.0, 1.0))
		var at: Vector2 = n.pos + Vector2.from_angle(ang) * _rng.randf_range(CAST_RANGE.x, CAST_RANGE.y)
		if w.map.is_water(Vector2i(at.floor())):
			n.face = ang
			return at
	return n.pos + Vector2.from_angle(float(n.face)) * 2.0


func _player_tile() -> Vector2:
	return w.ow.player.position / LakeMap.TILE


func _water_near(at: Vector2, r: float) -> Vector2:
	for i in 12:
		var p := at + Vector2.from_angle(i * TAU / 12.0) * r
		var t := Vector2i(p.floor())
		if w.map.is_water(t) and _astar and _astar.is_in_boundsv(t) and not _astar.is_point_solid(t):
			return p
	return Vector2.INF


# ------------------------------------------------------------ you

## main.gd tells us when you land a fish (a hot streak brings the hostile ones over).
func note_catch() -> void:
	var now := Camp.now_abs()
	_catches.append(now)
	_catches = _catches.filter(func(t): return now - float(t) <= HOT_MINUTES)
	for n in npcs:   # landed one right in front of whoever moved in
		if n.stealing and n.state == "fish" and _player_tile().distance_to(n.pos) < SHOUT_REACH:
			n.nerve = int(n.nerve) - OUTFISHED
			n.outfished = n.nerve <= 0
			_stop_to_argue(n)


# ------------------------------------------------------------ the standoff

## Mad at you, or after your spot: someone you can wave off.
static func standoff(n: Dictionary) -> bool:
	return n.kind != "friendly" and not n.beaten and (n.stealing or float(n.mad) > 0.0)


## You waved an arm at them (main.gd plays your side). They answer in a moment.
func wave_off(i: int) -> void:
	var n: Dictionary = npcs[i]
	if not standoff(n) or float(n.reply_t) > 0.0 or float(n.argue_t) > 0.0:
		return
	n.nerve = int(n.nerve) - 1
	n.mad = maxf(float(n.mad), MAD_SECS)   # (it isn't over until somebody gives)
	_stop_to_argue(n)


func _stop_to_argue(n: Dictionary) -> void:
	n.reply_t = REPLY_AFTER
	if n.state == "fish":
		(n.model as Angler).set_fishing(false)
		(n.model as Angler).play("idle", 0.3)
		face_player(n)


func face_player(n: Dictionary) -> void:
	n.face = (_player_tile() - (n.pos as Vector2)).angle()


## Their side of it: the answer, then back to fishing (or off in a huff).
func _argue(n: Dictionary, dt: float) -> void:
	if WorldClock.paused:
		return   # (the catch card or a menu is up: they wait)
	if float(n.reply_t) > 0.0:
		n.reply_t = float(n.reply_t) - dt
		if n.reply_t <= 0.0:
			if int(n.nerve) <= 0:
				_give_up(n)
			else:
				n.argue_t = (n.model as Angler).act(GESTURES[_rng.randi() % GESTURES.size()]) + 0.3
				said.emit("%s: %s" % [n.name, _line(n.kind, "shout")])
				speak(n, "mad")
	elif float(n.argue_t) > 0.0:
		n.argue_t = float(n.argue_t) - dt
		if n.argue_t <= 0.0:
			_back_to_fishing(n)


func _back_to_fishing(n: Dictionary) -> void:
	if n.state != "fish":
		return
	n.phase = "wait"
	n.t = _rng.randf_range(1.5, 3.0)
	n.lure = _lure_spot(n)
	(n.model as Angler).set_fishing(true)


func _give_up(n: Dictionary) -> void:
	var thief: bool = n.stealing
	n.beaten = true
	n.stealing = false
	n.mad = 0.0
	n.reply_t = 0.0
	n.argue_t = 0.0
	var key := "outfished" if n.outfished else "back_down" if n.kind == "hostile" else "bye"
	said.emit("%s: %s" % [n.name, _line(n.kind, key)])
	speak(n, "bye")
	if n.boat == null:
		_back_to_fishing(n)   # (on the bank: they were there first, but they'll let it go)
		return
	var hole := _free_hole(n)
	if hole >= 0:
		_go_to_hole(n, hole)
	else:
		n.hole = -1
		_go_to(n, _launch)
	n.huff = true
	Sfx.play("motor_small_start_01", 0.4)
	if thief:
		_catches.clear()
		get_tree().create_timer(3.0).timeout.connect(_leave_lure.bind(String(n.name).split(" ")[0]))


## In the rush, something went over the side.
func _leave_lure(who: String) -> void:
	var have := LEFT_BEHIND.filter(func(id): return DB.lures.has(id))
	if have.is_empty():
		return
	var id: StringName = have[_rng.randi() % have.size()]
	GameState.add_tackle(id, 1)
	Sfx.play("splash_lure_small_01", 0.6)
	said.emit("%s left behind: %s +1" % [who, (DB.lures[id] as LureData).display_name])


func _hot() -> bool:
	var now := Camp.now_abs()
	var n := 0
	for t in _catches:
		if now - float(t) <= HOT_MINUTES:
			n += 1
	return n >= HOT_CATCHES


## Someone to deal with from here: {"kind", "label", "pos", "i"}. "angler_wave" is someone
## to wave off (they come first, from further away), "angler" someone to talk to. Anyone in
## a boat can be talked to from the bank or from yours. `by_shore`: you're in your boat with
## somewhere to step ashore, so people on the bank and boats passing by don't get in the way.
func nearest(at: Vector2, in_boat: bool, by_shore := false) -> Dictionary:
	var best := {}
	var bd := INF
	for i in npcs.size():
		var n: Dictionary = npcs[i]
		var d: float = at.distance_to(n.pos)
		if standoff(n) and (n.model as Angler).visible and d < (SHOUT_REACH if n.stealing else MAD_REACH) and d < bd:
			bd = d
			best = {"kind": "angler_wave", "label": "Wave off %s" % String(n.name).split(" ")[0], "pos": n.pos, "i": i}
	if not best.is_empty():
		return best
	for i in npcs.size():
		var n: Dictionary = npcs[i]
		if not (n.model as Angler).visible:
			continue
		if by_shore and (n.boat == null or n.state == "travel"):
			continue
		var d: float = at.distance_to(n.pos)
		if d < (BOAT_TALK_REACH if in_boat or n.boat != null else TALK_REACH) and d < bd:
			bd = d
			best = {"kind": "angler", "label": "Talk to %s" % String(n.name).split(" ")[0], "pos": n.pos, "i": i}
	return best


## One of Booker's lines for this kind of angler (Story.ANGLERS[kind][key]).
static func _line(kind: String, key: String) -> String:
	var d: Dictionary = Story.ANGLERS.get(kind, {})
	var v: Variant = d.get(key, "...")
	if v is Array:   # several lines: one at random
		return String(v.pick_random()) if not v.is_empty() else "..."
	return String(v)
