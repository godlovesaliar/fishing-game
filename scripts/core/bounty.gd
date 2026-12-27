class_name Bounty
extends RefCounted
## The fish a lake's bait shop pays extra for today. Every shop picks one kind each day
## (never bass, which already pay well) and adds a few dollars to the first LIMIT you sell.
## The picks go round every kind before repeating, and come from the save's own seed, so a
## reload can't change them. GameState keeps the seed and how many you've sold.

const LIMIT := 3                # how many a day pay extra
## The extra brings an average fish of its kind up to about this much, within MIN..MAX.
const GOOD_PRICE := 8.0
const MIN_EXTRA := 3
const MAX_EXTRA := 6
const NEVER := [&"largemouth", &"smallmouth"]
## Only fish that bite this well at some point while it's light out, in this season's water.
const MIN_ACTIVITY := 0.35
const HOURS := [7, 19]


## Today's wanted fish at the lake you're on (null: none, or you haven't met Bruce yet).
static func fish() -> FishSpecies:
	if Story.is_route(GameState.map_id) or (Story.active() and not Story.met_keeper):
		return null
	return pick(DB.maps.get(GameState.map_id), WorldClock.day)


static func pick(map: MapData, day: int) -> FishSpecies:
	if map == null:
		return null
	var list := _choices(map, day)
	var n := list.size()
	if n == 0:
		return null
	var order := _order(list, map.id, day / n)
	if n > 2 and order[0] == _order(list, map.id, day / n - 1)[-1]:   # (not the same fish two days running)
		order[0] = order[1]
		order[1] = _order(list, map.id, day / n)[0]
	return order[day % n]


static func _choices(map: MapData, day: int) -> Array:
	var all: Array = map.species.filter(func(s): return not s.id in NEVER and s.bait_lure == &"")
	var temp: float = map.base_water_temp_f[WorldClock.season_for_day(day)]
	var biting := all.filter(func(s):
		for h in range(HOURS[0], HOURS[1] + 1):
			if s.activity_at(h, &"", temp if not s.keeps_deep else minf(temp, s.temp_max_f)) >= MIN_ACTIVITY:   # (trout find their own cold water)
				return true
		return false)
	return biting if biting.size() > 1 else all


static func _order(list: Array, map_id: StringName, lap: int) -> Array:
	if GameState.bounty_seed == 0:
		GameState.bounty_seed = randi() | 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d %s %d" % [GameState.bounty_seed, map_id, lap])
	var out := list.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	return out


## Dollars on top of the usual price, for each one.
static func extra(sp: FishSpecies) -> int:
	var usual := sp.price_per_lb * lerpf(sp.min_weight_lb, sp.max_weight_lb, 1.0 / (sp.size_skew + 1.0)) + 1.0
	return clampi(roundi(GOOD_PRICE - usual), MIN_EXTRA, MAX_EXTRA)


static func sold() -> int:
	var s: Dictionary = GameState.bounty_sold.get(String(GameState.map_id), {})
	return int(s.get("n", 0)) if int(s.get("day", -1)) == WorldClock.day else 0


## How many of the fish you're keeping would get the extra now.
static func in_creel() -> int:
	var sp := fish()
	if sp == null:
		return 0
	var n := GameState.creel.filter(func(c): return String(c.species) == String(sp.id)).size()
	return mini(n, LIMIT - sold())


static func creel_extra() -> int:
	var n := in_creel()
	return n * extra(fish()) if n > 0 else 0


## What the extra would be on one more of these, just caught.
static func extra_for(sp: FishSpecies) -> int:
	var want := fish()
	if want == null or want.id != sp.id or in_creel() + sold() >= LIMIT:
		return 0
	return extra(want)


## Call as the creel is sold, before it's emptied.
static func on_sold() -> void:
	var n := in_creel()
	if n > 0:
		GameState.bounty_sold[String(GameState.map_id)] = {"day": WorldClock.day, "n": sold() + n}


## A line for the morning's message ("" if there's nothing wanted).
static func line() -> String:
	var sp := fish()
	return "" if sp == null or sold() >= LIMIT else "\nWanted today: %s, +$%d" % [sp.display_name, extra(sp)]
