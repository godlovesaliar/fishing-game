extends Node
## The home base loop (Booker, 2026-12-14): camp anywhere, gather what the pond gives you,
## build a fire ring and work a tent up into a cabin, haul junk to the dumpster, and over
## the long run bring the water back from polluted red-brown to clear blue.
##
##  - Stones lie along the shore and in the clearings (they don't come back). Sticks fall
##    in the woods; a fresh lot turns up every day. Both go in your pack.
##  - The wood axe is stuck in a stump at the island's old fire ring. With it you can fell
##    trees (they leave a stump and two logs to carry; a shovel digs the stump out) and cut out the culvert jam.
##  - Eight stones make a fire ring anywhere you can camp (the island keeps its own).
##    Sticks or a log keep a fire going; cooking wants a fire.
##  - "Make home" at your camp starts a woodpile there; what you carry goes on the pile
##    when you come home, and the pile builds the tent up: platform, shack, cabin.
##  - Junk you reel in or pick up goes in your haul until you dump it in the dumpster by
##    the bait shack. Dumped junk and a clear culvert are what the cleanup counts, and the
##    water comes back a little each day toward how much of it you've done.
##
## Positions are in map tiles (the 3D world's x, z). Any sentence the player reads is
## Booker's to write: those sit in TEXT as placeholders.

signal changed          # pack, haul, pile, home or fire
signal world_changed    # something in the world appeared or went (pickups, trees, buildings)
signal water_changed    # the pond's health moved
signal milestone(text: String)   # the water reached the next stage of clean

const CARRY := {"stones": 12, "sticks": 12, "logs": 3}
const RING_STONES := 8
const FIRE_STICKS := 3
const STICK_HOURS := 2.0        # a fire of sticks
const LOG_HOURS := 5.0          # each log on the fire
const HAUL_MAX := 6             # pieces of junk you can carry to the dumpster
const LOGS_PER_TREE := 2
const STICKS_PER_TREE := 2
const CHOP_MIN := 30.0          # game minutes to fell a tree
const STUMP_MIN := 20.0         # to dig a stump out
const STICKS_PER_STUMP := 1     # (a root worth keeping)
const CULVERT_MIN := 120.0
const REACH := 0.9              # tiles: how close you stand to pick something up
const TREE_REACH := 1.1
const DUMP_REACH := 1.7
const CULVERT_REACH := 2.4
## The tent, then what you build up from it (labels only). Each step is built at home
## from your pack and the woodpile; "gear" is what you have to buy for it (GearData ids);
## "sleep" multiplies the energy a night gives back.
const LEVELS := [
	{"name": "Tent", "logs": 0, "sticks": 0, "stones": 0, "hours": 0.0, "sleep": 1.0},
	{"name": "Platform", "logs": 4, "sticks": 4, "stones": 0, "hours": 2.0, "sleep": 1.15},
	{"name": "Shack", "logs": 12, "sticks": 8, "stones": 0, "hours": 6.0, "sleep": 1.3, "gear": [&"nails", &"tar_paper", &"door"]},
	{"name": "Cabin", "logs": 12, "sticks": 0, "stones": 12, "hours": 8.0, "sleep": 1.6},
]
## From this level the home is a building you walk into (HomeInterior), and its spot is fixed.
const INDOORS := 2
## How the cleanup adds up (to 1.0), and how fast the water follows: a day's worth.
const W_WATER := 0.5
const W_SHORE := 0.2
const W_CULVERT := 0.3
const HEAL_PER_DAY := 0.12
## Turner Pond's water, polluted (a stained red-brown) and clean (clear blue). The map's
## own clarity is the polluted one.
const POLLUTED_SHALLOW := Color(0.64, 0.45, 0.28)
const POLLUTED_DEEP := Color(0.55, 0.32, 0.17)
const CLEAN_SHALLOW := Color(0.34, 0.52, 0.58)
const CLEAN_DEEP := Color(0.09, 0.22, 0.33)
const CLEAN_CLARITY := 0.75
const CLEAN_OPACITY := 0.72

## Lines with voice are Booker's to write; these stand in until then.
const TEXT := {
	"cleanup": "[Booker: what's wrong with the pond, and that cleaning it up brings it back]",
	"axe_hint": "I wonder if there's an axe out here somewhere. Maybe a remote spot where someone would set up camp...",
	"culvert": "I can't get my canoe through the water at the north bridge. I'll need something to clear the logs.",
	"home": "Seems like a good enough place as any.",
	"built": "My home just got a bit cozier.",
	"stay_put": "[Booker: once the shack is up, home stays on this spot]",
	"water_1": "Water has cleared a bit.",
	"water_2": "Water's looking okay.",
	"water_3": "Water is looking nice today.",
	"water_4": "Water is crystal clear! Like glass.",
}

# --- what you carry
var pack := {"stones": 0, "sticks": 0, "logs": 0}
var has_axe := false
var haul: Array = []            # {id, kind}: junk on its way to the dumpster
# --- home
var home_tile := Vector2i(-1, -1)
var home_level := 0             # LEVELS index; 0 is just the tent and woodpile
var pile := {"stones": 0, "sticks": 0, "logs": 0}
var rings: Array = []           # Vector2i: fire rings you built
var ring_spots := {}            # "x,y" (a ring's tile) -> [x, y, yaw]: exactly where it was placed
var home_spot := Vector2.INF    # where the home stands (map tiles; INF: the old spot on its tile)
var home_yaw := 0.4
var room := HomeRoom.new()      # what's inside, once there's an inside
var fire_tile := Vector2i(-1, -1)
var fire_until := -1.0          # absolute game minute the fire burns down
# --- the world
var taken: Array = []           # ids of stones, shore junk and the axe you picked up
var sticks_taken: Array = []    # today's sticks you picked up
var sticks_day := -1
var felled: Array = []          # [x, z] of trees you cut down (the stump stays), [x, z, 1] once it's dug out
var cleared: Array = []         # [x, y]: woods tiles you've cleared, open to the truck (_clear_round)
var dropped: Array = []         # {id, kind, x, y}: logs by a stump, junk set down on a bank
var dumped: Array = []          # junk ids in the dumpster
var culvert_clear := false
var health := 0.0               # 0 polluted .. 1 clear, as the water looks now
var _health_day := -1
var _next_drop := 0

# --- built from the map (setup)
var map: LakeMap
var stones: Array = []          # {id, pos, n}
var sticks: Array = []          # {id, pos, n} (today's)
var shore_junk: Array = []      # {id, pos, kind, yaw}
var water_junk_total := 0
var axe_pos := Vector2.INF
var dumpster_pos := Vector2.INF
var culvert_pos := Vector2.INF
var culvert_yaw := 0.785   # the jam lies along the flow through the pipe (radians)
var premade_rings: Array = []   # Vector2i: the island's old fire ring
## Set by the 3D world: nearest standing tree to a point (Vector2.INF if none within
## reach), and cutting one down.
var tree_near: Callable
var tree_fell: Callable
## And: is a tree standing on this tile, and tidying up the tiles just cleared.
var tree_on: Callable
var trees_clear: Callable


func _ready() -> void:
	WorldClock.day_changed.connect(_on_day)


## Reads the map: the stones, sticks and junk lying about, the dumpster, the axe stump,
## the culvert jam, and which campsite is the island's.
func setup(m: LakeMap) -> void:
	map = m
	_open_map()
	stones.clear()
	shore_junk.clear()
	premade_rings.clear()
	water_junk_total = 0
	var k := 0
	for sp in map.spots:
		var kind: String = sp.kind
		var a: PackedFloat32Array = sp.args
		if kind.begins_with("junk_"):
			shore_junk.append({"id": "lj%d" % k, "pos": sp.pos, "kind": kind.substr(5), "yaw": a[0] if a.size() > 0 else 0.0})
			k += 1
		elif kind.begins_with("wjunk_"):
			water_junk_total += 1
		elif kind == "dumpster":
			dumpster_pos = sp.pos
		elif kind == "axe_stump":
			axe_pos = sp.pos
		elif kind == "culvert_jam":
			culvert_pos = sp.pos
			if (sp.args as PackedFloat32Array).size() > 0:
				culvert_yaw = sp.args[0]
	# the same lake as last time (a reload): the same stones and island ring (Loading.cache)
	var key := hash([map.chars, map.spots, map.player_start])
	var kept: Dictionary = Loading.kept("home_base:%d" % key)
	if not kept.is_empty():
		stones = kept.stones.duplicate(true)
		premade_rings = kept.rings.duplicate()
		_roll_sticks()
		return
	var got: Dictionary = await _stones_and_rings(map)
	stones = got.stones
	premade_rings = got.rings
	Loading.keep_put("home_base:%d" % key, {"stones": stones.duplicate(true), "rings": premade_rings.duplicate()})
	_roll_sticks()


## Another lake's stones and island ring, ahead of time while you drive there
## (IsoWorld.prefetch), into Loading.cache for setup() to find.
func prefetch(m: LakeMap) -> void:
	var key := hash([m.chars, m.spots, m.player_start])
	if not Loading.kept("home_base:%d" % key).is_empty():
		return
	var got: Dictionary = await _stones_and_rings(m)
	if not Loading.prefetch_stopped():
		Loading.keep_put("home_base:%d" % key, got)


func _stones_and_rings(m: LakeMap) -> Dictionary:
	# stones: along the shore and on sand, a few piles in every stretch; fixed, so a
	# pile you took stays gone
	var out_stones: Array = []
	var rings: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var n := 0
	for y in m.height:
		if y % Loading.every(24) == 0:
			await Loading.breathe()   # (a slice per frame under a load screen)
		for x in m.width:
			var t := Vector2i(x, y)
			var c := m.char_at(t)
			if m.is_water(t) or not m.is_walkable(t) or c in ["=", "Z", "U", "F", "D", "O", "@", "p"]:
				continue
			var shore := _by_water(t, m)
			var chance := 0.05 if shore else (0.025 if c == "s" or c == "^" else 0.0)
			if chance > 0.0 and rng.randf() < chance:
				out_stones.append({"id": "st%d" % n, "pos": Vector2(x + rng.randf_range(0.25, 0.75), y + rng.randf_range(0.25, 0.75)), "n": rng.randi_range(1, 3)})
				n += 1
	# the island's campsite: a "K" you can't walk to from the start
	var reach: Dictionary = await _walkable_from(m.player_start, m)
	for y in m.height:
		var i := m.chars[y].find("K")
		while i >= 0:
			if not reach.has(Vector2i(i, y)):
				rings.append(Vector2i(i, y))
			i = m.chars[y].find("K", i + 1)
	return {"stones": out_stones, "rings": rings}


func _by_water(t: Vector2i, m: LakeMap = null) -> bool:
	if m == null:
		m = map
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if m.is_water(t + d) and not m.char_at(t + d) in ["U", "F"]:
			return true
	return false


func _walkable_from(start: Vector2i, m: LakeMap) -> Dictionary:
	var seen := {start: true}
	var todo: Array[Vector2i] = [start]
	var k := 0
	var each := Loading.every(4096, 512)
	while not todo.is_empty():
		k += 1
		if k % each == 0:
			await Loading.breathe()
		var t: Vector2i = todo.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var u: Vector2i = t + d
			if m.in_bounds(u) and not seen.has(u) and m.is_walkable(u):
				seen[u] = true
				todo.append(u)
	return seen


## Today's sticks: where the woods meet open ground, a new lot each day.
func _roll_sticks() -> void:
	sticks.clear()
	if map == null:
		return
	if sticks_day != WorldClock.day:
		sticks_day = WorldClock.day
		sticks_taken.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7700 + WorldClock.day * 131
	var n := 0
	for y in map.height:
		for x in map.width:
			var t := Vector2i(x, y)
			var c := map.char_at(t)
			if c != "T" and c != "C":
				continue
			var edge := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if map.char_at(t + d) in [".", ",", "s", "p", "K"]:
					edge = true
			if edge and rng.randf() < 0.015:
				var id := "sk%d" % n
				n += 1
				if not sticks_taken.has(id):
					sticks.append({"id": id, "pos": Vector2(x + rng.randf_range(0.2, 0.8), y + rng.randf_range(0.2, 0.8)), "n": rng.randi_range(1, 3)})


func _on_day(_d: int) -> void:
	_roll_sticks()
	_heal()
	world_changed.emit()


# ------------------------------------------------------------ the pack

## How many of a thing fit in the pack, and how much junk you can haul (more with the big pack on).
func carry(what: String) -> int:
	var n := pack_carry(what)
	if what == "logs" and Story.cart_held and Story.barrel != "carried" and Story.cart_part == "":   # (pushing the empty cart)
		n += CART_LOGS
	return n


## What the pack alone holds (the hand cart takes more logs: CART_LOGS).
func pack_carry(what: String) -> int:
	return int((Wear.BIG_PACK if GameState.wearing(&"big_pack") else CARRY)[what])


## Logs riding on the hand cart: whatever won't fit in the pack. They only go on while
## you're pushing the cart; Square-hold tips them off onto the ground (main.gd).
const CART_LOGS := 9

func cart_logs() -> int:
	return maxi(0, int(pack.logs) - pack_carry("logs"))


## Does the Shawmut culvert's log jam block a boat here (tiles)? Until it's cut out,
## nothing floats through the pipe; you can still carry the canoe over the road.
const JAM_BLOCK := 1.8

func jam_blocks(at: Vector2) -> bool:
	return not culvert_clear and culvert_pos != Vector2.INF and GameState.at_home() and at.distance_to(culvert_pos) < JAM_BLOCK


func haul_max() -> int:
	return Wear.BIG_HAUL if GameState.wearing(&"big_pack") else HAUL_MAX


func space(what: String) -> int:
	return maxi(0, carry(what) - int(pack[what]))


func add(what: String, n: int) -> int:
	var got := mini(n, space(what))
	pack[what] = int(pack[what]) + got
	if got > 0:
		changed.emit()
	return got


## What you could build with: your pack, and the woodpile too when you're home.
func have(what: String, at: Vector2i) -> int:
	return int(pack[what]) + (int(pile[what]) if near_home(at) else 0)


## Takes from the pack first, then the pile (when you're home).
func use(what: String, n: int, at: Vector2i) -> bool:
	if have(what, at) < n:
		return false
	var from_pack := mini(n, int(pack[what]))
	pack[what] = int(pack[what]) - from_pack
	pile[what] = int(pile[what]) - (n - from_pack)
	changed.emit()
	return true


# ------------------------------------------------------------ home and fire

func has_home() -> bool:
	return home_tile.x >= 0


func near_home(t: Vector2i, r: int = 3) -> bool:
	return has_home() and GameState.at_home() and absi(t.x - home_tile.x) <= r and absi(t.y - home_tile.y) <= r


## A shack or better: you walk into it.
func indoors() -> bool:
	return has_home() and home_level >= INDOORS


## The home's spot can still change: until the shack goes up.
func can_move() -> bool:
	return home_level < INDOORS


## Making a camp your home starts a woodpile there. Allowed until the shack is built. The
## home goes up where the tent stands, turned the way it is. (Moving a built home later
## only takes a new home_tile, home_spot and home_yaw: what's inside isn't tied to the map.)
func make_home(t: Vector2i) -> void:
	if not can_move() or (home_level > 0 and t == home_tile):
		return
	if home_level > 0:   # the platform comes apart and its wood comes along
		for k in pile:
			pile[k] = int(pile[k]) + int(LEVELS[home_level][k])
		home_level = 0
		if Camp.bag_at == "home":
			Camp.bag_at = "tent"
	home_tile = t   # (a pile already started comes along: nothing's built on it yet)
	if Camp.has_camp() and Camp.camp_tile == t:
		home_spot = Camp.tent_spot()
		home_yaw = Camp.camp_yaw
	else:
		home_spot = Vector2.INF
		home_yaw = 0.4
	world_changed.emit()
	changed.emit()


## Coming home, what you carry goes on the woodpile.
func unload_at(t: Vector2i) -> bool:
	if not near_home(t):
		return false
	var any := false
	for k in pack:
		if int(pack[k]) > 0:
			pile[k] = int(pile[k]) + int(pack[k])
			pack[k] = 0
			any = true
	if any:
		changed.emit()
		world_changed.emit()
	return any


func next_level() -> Dictionary:
	return LEVELS[home_level + 1] if home_level + 1 < LEVELS.size() else {}


func can_build(at: Vector2i) -> bool:
	var nl := next_level()
	if nl.is_empty() or not near_home(at, 1):
		return false
	for k in ["logs", "sticks", "stones"]:
		if have(k, at) < int(nl[k]):
			return false
	for id in nl.get("gear", []):
		if not GameState.has_gear(id):
			return false
	return true


func build(at: Vector2i) -> bool:
	if not can_build(at):
		return false
	var nl := next_level()
	for k in ["logs", "sticks", "stones"]:
		use(k, int(nl[k]), at)
	for id in nl.get("gear", []):
		GameState.gear.erase(id)   # (it's part of the building now)
	home_level += 1
	if home_level >= INDOORS:
		_move_in()
	WorldClock.advance(float(nl.hours) * 60.0)
	Camp.drain(float(nl.hours) * 3.0)
	Camp.acted.emit("pull")
	changed.emit()
	world_changed.emit()
	return true


## The first night indoors: the tent and bag come off the platform (the tent is free to
## pitch somewhere else), and the room gets what it starts with.
func _move_in() -> void:
	room.furnish()
	if Camp.camp_tile == home_tile and Camp.camp_map == GameState.HOME_MAP:
		if Camp.bag_at == "tent":
			Camp.bag_at = "home"
		Camp.pack_up()


## Where you can sleep: your tent, or the shack or cabin at home.
func can_sleep_at(t: Vector2i) -> bool:
	return Camp.near_camp(t) or (near_home(t) and home_level >= 2)


func sleep_mult(t: Vector2i) -> float:
	return float(LEVELS[home_level].sleep) if near_home(t) else 1.0


## Every place a fire can burn: rings you built, the island's, the cabin's hearth.
func all_rings() -> Array:
	var out: Array = premade_rings.duplicate()
	out.append_array(rings)
	if home_level >= 3:
		out.append(home_tile)
	return out


func ring_near(t: Vector2i, r: int = 2) -> Vector2i:
	if not GameState.at_home():
		return Vector2i(-1, -1)   # (the home base loop is Turner Pond's)
	for g in all_rings():
		if absi(g.x - t.x) <= r and absi(g.y - t.y) <= r:
			return g
	return Vector2i(-1, -1)


func can_build_ring(t: Vector2i) -> bool:
	return ring_near(t, 1).x < 0 and Camp.can_camp_on(map, t) and have("stones", t) >= RING_STONES


func build_ring(t: Vector2i) -> bool:
	return build_ring_at(Vector2(t) + Vector2(0.5, 0.5), 0.0)


## A ring of stones at an exact spot (map tiles); `yaw` turns the log seat beside it.
func build_ring_at(spot: Vector2, yaw: float) -> bool:
	var t := Vector2i(floori(spot.x), floori(spot.y))
	if not can_build_ring(t):
		return false
	use("stones", RING_STONES, t)
	rings.append(t)
	ring_spots["%d,%d" % [t.x, t.y]] = [spot.x, spot.y, yaw]
	WorldClock.advance(20.0)
	Camp.acted.emit("place")
	world_changed.emit()
	return true


## Where a ring stands (map tiles): where it was placed, or on its tile as the island's has always.
func ring_spot(t: Vector2i) -> Vector2:
	var r: Array = ring_spots.get("%d,%d" % [t.x, t.y], [])
	if r.size() >= 2:
		return Vector2(float(r[0]), float(r[1]))
	return Vector2(t) + Vector2(1.0, 0.9)


func ring_yaw(t: Vector2i) -> float:
	var r: Array = ring_spots.get("%d,%d" % [t.x, t.y], [])
	return float(r[2]) if r.size() >= 3 else 0.0


## The logs to sit on round a ring: [{pos, face}] (map tiles, and the way you sit). One
## you built has one (HomeProps._ring), the island's has two (IsoWorld._build_camp).
func log_seats(t: Vector2i) -> Array:
	var c := ring_spot(t)
	if premade_rings.has(t):
		return [{"pos": c + Vector2(-0.38, 0), "face": Vector2.RIGHT}, {"pos": c + Vector2(0.38, 0), "face": Vector2.LEFT}]
	if not rings.has(t):
		return []   # (the cabin's hearth)
	var yaw := ring_yaw(t)
	var out := Vector2(sin(yaw), cos(yaw))
	return [{"pos": c + out * 0.42, "face": -out}]


## Where the home stands, and where its woodpile goes.
func home_at() -> Vector2:
	return home_spot if home_spot != Vector2.INF else Vector2(home_tile) + Vector2(0.15, 0.2)


func woodpile_at() -> Vector2:
	return home_at() + Vector2(1.6, -0.65).rotated(-(home_yaw - 0.4))


## Can a tent or a fire ring go exactly here (map tiles)? Clear of the other things you
## put up, on ground you can camp on. A tent put on the platform at home goes onto it.
func can_place(kind: String, spot: Vector2) -> bool:
	if map == null:
		return false
	var t := Vector2i(floori(spot.x), floori(spot.y))
	if not GameState.at_home():   # (another lake: no home or rings of yours there)
		if kind == "ring" or not Camp.can_camp_on(map, t):
			return false
		if kind == "pup" and Camp.has_camp() and spot.distance_to(Camp.tent_spot()) < 0.9:
			return false
		if kind == "tent" and Camp.pup_pitched() and spot.distance_to(Camp.pup_spot()) < 0.9:
			return false
		return kind == "pup" or GameState.has_gear(&"tent")
	var on_home := has_home() and home_level == 1 and spot.distance_to(home_at()) < 1.2
	if kind == "tent" and on_home:
		return true
	if not Camp.can_camp_on(map, t):
		return false
	for g in all_rings():
		if g == home_tile and home_level >= 3:
			continue
		if spot.distance_to(ring_spot(g)) < (1.3 if kind == "ring" else 0.85):
			return false
	if has_home() and home_level >= 1 and spot.distance_to(home_at()) < 1.5:
		return false
	if has_home() and spot.distance_to(woodpile_at()) < 0.7:
		return false
	if kind == "ring":
		if Camp.has_camp() and spot.distance_to(Camp.tent_spot()) < 0.9:
			return false
		return can_build_ring(t)
	return GameState.has_gear(&"tent")


func fire_lit() -> bool:
	return fire_tile.x >= 0 and Camp.now_abs() < fire_until


func fire_near(t: Vector2i, r: int = 3) -> bool:
	return fire_lit() and GameState.at_home() and absi(t.x - fire_tile.x) <= r and absi(t.y - fire_tile.y) <= r


## Lights a fire of sticks at the nearest ring, or adds to one that's going.
func light_fire(t: Vector2i) -> bool:
	var g := ring_near(t)
	if g.x < 0 or not use("sticks", FIRE_STICKS, t):
		return false
	var start := fire_until if fire_lit() and g == fire_tile else Camp.now_abs()
	fire_tile = g
	fire_until = start + STICK_HOURS * 60.0
	Camp.acted.emit("cook")
	world_changed.emit()
	return true


## Hours a firestarter log burns on its own.
const FIRESTARTER_HOURS := 3.0


## Lights the fire with a log (no sticks needed: no hard survival here), or with a
## firestarter log from the shop. On a fire that's going, it just adds to it.
## `what`: "logs" or "firestarter".
func light_with(t: Vector2i, what: String) -> bool:
	var g := ring_near(t)
	if g.x < 0:
		return false
	if what == "firestarter":
		if not GameState.has_gear(&"firestarter"):
			return false
		GameState.gear[&"firestarter"] = int(GameState.gear[&"firestarter"]) - 1
		GameState.equipment_changed.emit()
	elif not use("logs", 1, t):
		return false
	var start := fire_until if fire_lit() and g == fire_tile else Camp.now_abs()
	fire_tile = g
	fire_until = start + (FIRESTARTER_HOURS if what == "firestarter" else LOG_HOURS) * 60.0
	Camp.acted.emit("cook")
	world_changed.emit()
	return true


func add_log(t: Vector2i) -> bool:
	if not fire_near(t) or not use("logs", 1, t):
		return false
	fire_until += LOG_HOURS * 60.0
	Camp.acted.emit("cook")
	changed.emit()
	return true


func fire_hours_left() -> float:
	return maxf(0.0, fire_until - Camp.now_abs()) / 60.0 if fire_lit() else 0.0


# ------------------------------------------------------------ things to do in the world

## The nearest thing to do at a point (tiles), for the Square prompt:
## {kind, id, label, pos} or {} when there's nothing.
func nearest(at: Vector2) -> Dictionary:
	if map == null or not GameState.at_home():
		return {}   # (gathering, junk, chopping and building are Turner Pond's home base loop)
	var best := {}
	var best_d := INF
	var consider := func(kind: String, id: String, label: String, pos: Vector2, reach: float) -> void:
		var d := at.distance_to(pos)
		if d <= reach and d < best_d:
			best_d = d
			best.clear()
			best.merge({"kind": kind, "id": id, "label": label, "pos": pos})
	for s in stones:
		if not taken.has(s.id):
			consider.call("stones", s.id, "Take stones", s.pos, REACH)
	for s in sticks:
		if not sticks_taken.has(s.id):
			consider.call("sticks", s.id, "Take sticks", s.pos, REACH)
	for j in shore_junk:
		if not taken.has(j.id) and not dumped.has(j.id) and not _in_haul(j.id):
			consider.call("junk", j.id, "Pick up", j.pos, REACH)
	for dr in dropped:
		consider.call("log" if dr.kind == "log" else "junk", dr.id, "Take log" if dr.kind == "log" else "Pick up", Vector2(dr.x, dr.y), REACH)
	if not has_axe and axe_pos != Vector2.INF:
		consider.call("axe", "axe", "Take axe", axe_pos, REACH)
	if not best.is_empty():
		return best
	if not haul.is_empty() and dumpster_pos != Vector2.INF and at.distance_to(dumpster_pos) <= DUMP_REACH:
		return {"kind": "dump", "id": "", "label": "Dump junk", "pos": dumpster_pos}
	if has_axe and not culvert_clear and culvert_pos != Vector2.INF and at.distance_to(culvert_pos) <= CULVERT_REACH:
		return {"kind": "culvert", "id": "", "label": "Clear jam", "pos": culvert_pos}
	var stump := stump_near(at) if GameState.has_gear(&"shovel") else Vector2.INF
	if has_axe and tree_near.is_valid():
		var tp: Vector2 = tree_near.call(at, TREE_REACH)
		if tp != Vector2.INF and at.distance_to(tp) <= at.distance_to(stump):
			return {"kind": "tree", "id": "", "label": "Chop tree", "pos": tp}
	if stump != Vector2.INF:
		return {"kind": "stump", "id": "", "label": "Dig up stump", "pos": stump}
	return {}


## Does it. Returns a short line for the HUD ("" when nothing happened).
func act(target: Dictionary) -> String:
	if target.is_empty():
		return ""
	match String(target.kind):
		"stones":
			var s := _find(stones, target.id)
			if space("stones") <= 0:
				return "Pack full"
			add("stones", int(s.n))
			taken.append(target.id)
			Sfx.play("gather_stones_01", 0.5)
			Camp.acted.emit("pickup")
			world_changed.emit()
			return "Stones %d/%d" % [pack.stones, carry("stones")]
		"sticks":
			var s := _find(sticks, target.id)
			if space("sticks") <= 0:
				return "Pack full"
			add("sticks", int(s.n))
			sticks_taken.append(target.id)
			Sfx.play("gather_sticks_01", 0.5)
			Camp.acted.emit("pickup")
			world_changed.emit()
			return "Sticks %d/%d" % [pack.sticks, carry("sticks")]
		"log":
			if space("logs") <= 0:
				return "Pack full"
			add("logs", 1)
			_drop_remove(target.id)
			Sfx.play("gather_sticks_01", 0.5)
			Camp.acted.emit("pickup")
			world_changed.emit()
			return "Logs %d/%d" % [pack.logs, carry("logs")]
		"junk":
			if haul.size() >= haul_max():
				return "Haul full"
			var kind := ""
			var dr := _find(dropped, target.id)
			if not dr.is_empty():
				kind = String(dr.kind)
				_drop_remove(target.id)
			else:
				kind = String(_find(shore_junk, target.id).get("kind", "junk"))
				taken.append(target.id)
			haul.append({"id": target.id, "kind": kind})
			Camp.acted.emit("pickup")
			changed.emit()
			world_changed.emit()
			return "Junk %d/%d" % [haul.size(), haul_max()]
		"axe":
			has_axe = true
			taken.append("axe")
			Camp.acted.emit("pickup")
			changed.emit()
			world_changed.emit()
			return "Wood axe"
		"dump":
			var n := dump()
			return "Junk dumped (%d)" % n if n > 0 else ""
		"culvert":
			clear_culvert()
			return "Culvert clear"
		"tree":
			return "Tree down" if chop(target.pos, target.get("from", Vector2.INF)) else ""
		"stump":
			return "Stump out" if dig_stump(target.pos) else ""
	return ""


func _find(arr: Array, id: String) -> Dictionary:
	for e in arr:
		if String(e.id) == id:
			return e
	return {}


func _in_haul(id: String) -> bool:
	for h in haul:
		if String(h.id) == id:
			return true
	return false


func _drop_remove(id: String) -> void:
	for i in dropped.size():
		if String(dropped[i].id) == id:
			dropped.remove_at(i)
			return


func _drop(kind: String, pos: Vector2, id := "") -> void:
	if id == "":
		id = "d%d" % _next_drop
		_next_drop += 1
	dropped.append({"id": id, "kind": kind, "x": pos.x, "y": pos.y})


## Fells the tree nearest a point: a stump stays, two logs lie beside it, a few sticks
## go in the pack.
func chop(at: Vector2, from := Vector2.INF) -> bool:
	if not has_axe or not tree_near.is_valid():
		return false
	var tp: Vector2 = tree_near.call(at, TREE_REACH)
	if tp == Vector2.INF:
		return false
	felled.append([snappedf(tp.x, 0.001), snappedf(tp.y, 0.001)])
	if tree_fell.is_valid():
		tree_fell.call(tp)
	if from == Vector2.INF:
		from = at
	var away := (tp - from).normalized() if tp.distance_to(from) > 0.01 else Vector2.RIGHT   # it falls away from you
	for k in LOGS_PER_TREE:
		_drop("log", tp + away * (0.45 + 0.3 * k) + away.orthogonal() * (0.12 if k == 0 else -0.12))
	add("sticks", STICKS_PER_TREE)
	WorldClock.advance(CHOP_MIN)
	Camp.drain(5.0)
	Sfx.play_any("chop_tree_fall", 0.6)
	Camp.acted.emit("chop")
	world_changed.emit()
	return true


## The nearest stump still in the ground (tiles), or Vector2.INF if none is in reach.
func stump_near(at: Vector2) -> Vector2:
	var best := Vector2.INF
	for f in felled:
		var p := Vector2(float(f[0]), float(f[1]))
		if f.size() < 3 and at.distance_to(p) <= minf(REACH, at.distance_to(best)):
			best = p
	return best


## Digs out the stump at a point (needs the shovel): the ground there is clear for good.
func dig_stump(at: Vector2) -> bool:
	var p := stump_near(at)
	if p == Vector2.INF or not GameState.has_gear(&"shovel"):
		return false
	for f in felled:
		if f.size() < 3 and Vector2(float(f[0]), float(f[1])) == p:
			f.append(1)
			break
	_clear_round(Vector2i(p.floor()))
	add("sticks", STICKS_PER_STUMP)
	WorldClock.advance(STUMP_MIN)
	Camp.drain(4.0)
	Camp.acted.emit("dig")
	world_changed.emit()
	return true


## Opens the tile a stump came out of, and any bare woods tiles touching it (no tree, no
## stump, no landmark), so a cleared strip has no invisible walls left in it.
func _clear_round(at: Vector2i) -> void:
	var stumps := {}
	for f in felled:
		if f.size() < 3:
			stumps[Vector2i(floori(float(f[0])), floori(float(f[1])))] = true
	var keep: Array = Landmarks.clearings(map)
	var fresh: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var t := at + Vector2i(dx, dy)
			if not map.in_bounds(t) or not map.char_at(t) in ["T", "C"] or map.cleared.has(t) or stumps.has(t):
				continue
			if tree_on.is_valid() and tree_on.call(t):
				continue
			var mid := Vector2(t) + Vector2(0.5, 0.5)
			if t != at and keep.any(func(c: Array) -> bool: return mid.distance_to(c[0]) < float(c[1])):
				continue
			map.cleared[t] = true
			cleared.append([t.x, t.y])
			fresh.append(t)
	if trees_clear.is_valid():
		trees_clear.call(fresh)


## Puts the tiles you've cleared on the map (Turner Pond only: that's where you can chop).
func _open_map() -> void:
	if map == null:
		return
	map.cleared.clear()
	if GameState.at_home():
		for c in cleared:
			map.cleared[Vector2i(int(c[0]), int(c[1]))] = true


func clear_culvert() -> void:
	culvert_clear = true
	add("sticks", 4)
	_drop("log", culvert_pos + Vector2(1.2, 1.2))   # pulled out onto the road
	WorldClock.advance(CULVERT_MIN)
	Camp.drain(12.0)
	Camp.acted.emit("chop")
	world_changed.emit()
	water_changed.emit()


# ------------------------------------------------------------ junk

## Junk reeled out of the pond: into the haul, or set down on the bank when the haul's
## full. Returns false when it was set down.
func pulled_from_water(id: String, kind: String, at: Vector2) -> bool:
	if haul.size() < haul_max():
		haul.append({"id": id, "kind": kind})
		changed.emit()
		return true
	_drop(kind, _bank_near(at), id)
	world_changed.emit()
	return false


func _bank_near(at: Vector2) -> Vector2:
	var t0 := Vector2i(floori(at.x), floori(at.y))
	for r in range(0, 14):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := t0 + Vector2i(dx, dy)
				if map.is_walkable(t) and not map.is_water(t):
					return Vector2(t) + Vector2(0.5, 0.5)
	return at


## Empties the haul into the dumpster. Returns how many pieces went in.
func dump() -> int:
	var n := haul.size()
	for h in haul:
		if not dumped.has(String(h.id)):
			dumped.append(String(h.id))
	haul.clear()
	if n > 0:
		Sfx.play("dump_junk_01", 0.6)
		Camp.acted.emit("pickup")
		changed.emit()
		world_changed.emit()
		water_changed.emit()
	return n


# ------------------------------------------------------------ the cleanup

func water_dumped() -> int:
	var n := 0
	for id in dumped:
		if String(id).begins_with("w"):
			n += 1
	return n


func shore_dumped() -> int:
	var n := 0
	for id in dumped:
		if String(id).begins_with("lj"):
			n += 1
	return n


## How clean the work so far will make the pond (0..1); the water gets there day by day.
func target_health() -> float:
	var w := float(water_dumped()) / maxf(1.0, float(water_junk_total))
	var s := float(shore_dumped()) / maxf(1.0, float(shore_junk.size()))
	if Story.active():
		# story mode: Booker's five stages (the dam, the barrel, 2/4/6 treatments) carry
		# it; hauling junk out only nudges it within a stage
		return clampf(Story.water_stage() * STORY_STEP + (1.0 - 5.0 * STORY_STEP) * (0.7 * w + 0.3 * s), 0.0, 1.0)
	return clampf(W_WATER * w + W_SHORE * s + (W_CULVERT if culvert_clear else 0.0), 0.0, 1.0)


## Stage 0..4 of the cleanup, for the milestone lines (story mode: 0..5, Booker's).
func stage() -> int:
	if Story.active():
		return clampi(int(floor(health / STORY_STEP + 0.001)), 0, 5)
	return int(floor(health * 4.0 + 0.001))


const STORY_STEP := 0.19   # health per story stage (the last 0.05 is the junk's share)
signal stage_card(k: int)   # story mode: the water came up to stage k (1..5)


## A new day: the water comes back a step toward what the cleanup has earned.
func _heal() -> void:
	if _health_day == WorldClock.day:
		return
	_health_day = WorldClock.day
	var before := stage()
	var target := target_health()
	if Story.active() and target < health:
		target = health   # (an older save's cleaner water doesn't get dirty again)
	health = move_toward(health, target, HEAL_PER_DAY)
	water_changed.emit()
	if stage() > before:
		if Story.active():
			stage_card.emit(stage())
		else:
			milestone.emit(TEXT["water_%d" % stage()])



## Puts the pond's current health on a map's water: color, how far you see into it.
func apply_water(md: MapData) -> void:
	if md == null:
		return
	if not md.has_meta("polluted"):   # (kept on the map itself: a new game resets this node, not the map)
		md.set_meta("polluted", [md.water_shallow, md.water_deep, md.clarity, md.surface_opacity if md.surface_opacity > 0.0 else lerpf(0.92, 0.6, md.clarity)])
	var b: Array = md.get_meta("polluted")
	if md.id != &"turner_pond":
		return
	var k := health
	md.water_shallow = POLLUTED_SHALLOW.lerp(CLEAN_SHALLOW, k)
	md.water_deep = POLLUTED_DEEP.lerp(CLEAN_DEEP, k)
	md.clarity = lerpf(float(b[2]), CLEAN_CLARITY, k)
	md.surface_opacity = lerpf(float(b[3]), CLEAN_OPACITY, k)


# ------------------------------------------------------------ save

func to_dict() -> Dictionary:
	var rs: Array = []
	for g in rings:
		rs.append([g.x, g.y])
	return {"pack": pack.duplicate(), "axe": has_axe, "haul": haul.duplicate(true),
		"home": [home_tile.x, home_tile.y], "level": home_level, "pile": pile.duplicate(),
		"rings": rs, "ring_spots": ring_spots.duplicate(true), "home_spot": [home_spot.x, home_spot.y] if home_spot != Vector2.INF else [], "home_yaw": home_yaw,
		"fire": [fire_tile.x, fire_tile.y], "fire_until": fire_until, "room": room.to_dict(),
		"taken": taken.duplicate(), "sticks_taken": sticks_taken.duplicate(), "sticks_day": sticks_day,
		"felled": felled.duplicate(true), "cleared": cleared.duplicate(true), "dropped": dropped.duplicate(true), "next_drop": _next_drop,
		"dumped": dumped.duplicate(), "culvert": culvert_clear, "health": health, "health_day": _health_day}


func from_dict(d: Dictionary) -> void:
	for k in pack:
		pack[k] = int((d.get("pack", {}) as Dictionary).get(k, 0))
		pile[k] = int((d.get("pile", {}) as Dictionary).get(k, 0))
	has_axe = bool(d.get("axe", false))
	haul = Array(d.get("haul", []))
	var h: Array = d.get("home", [-1, -1])
	home_tile = Vector2i(int(h[0]), int(h[1]))
	home_level = int(d.get("level", 0))
	rings.clear()
	for g in d.get("rings", []):
		rings.append(Vector2i(int(g[0]), int(g[1])))
	ring_spots = (d.get("ring_spots", {}) as Dictionary).duplicate(true)
	var hs: Array = d.get("home_spot", [])
	home_spot = Vector2(float(hs[0]), float(hs[1])) if hs.size() == 2 else Vector2.INF
	home_yaw = float(d.get("home_yaw", 0.4))
	var f: Array = d.get("fire", [-1, -1])
	fire_tile = Vector2i(int(f[0]), int(f[1]))
	fire_until = float(d.get("fire_until", -1.0))
	room.from_dict(d.get("room", {}))
	if indoors():
		_move_in()   # (a shack or cabin from before they had an inside)
	taken = Array(d.get("taken", []))
	sticks_taken = Array(d.get("sticks_taken", []))
	sticks_day = int(d.get("sticks_day", -1))
	felled = Array(d.get("felled", []))
	cleared = Array(d.get("cleared", []))
	_open_map()
	dropped = Array(d.get("dropped", []))
	for dr in dropped:
		dr.x = float(dr.x)
		dr.y = float(dr.y)
	_next_drop = int(d.get("next_drop", dropped.size()))
	dumped = Array(d.get("dumped", []))
	culvert_clear = bool(d.get("culvert", false))
	health = float(d.get("health", 0.0))
	_health_day = int(d.get("health_day", WorldClock.day))
	_roll_sticks()
	changed.emit()
	world_changed.emit()
	water_changed.emit()
