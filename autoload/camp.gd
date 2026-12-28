extends Node
## Camping, energy and hunger, and gathering your own bait.
##
## Energy and hunger are gentle: they never stop you. Low energy (below a third)
## shortens casts and weakens reeling, down to 70% at worst. Hunger only slows how
## much energy sleep gives back. Cooking a kept fish over the campfire makes you
## "well fed" for a few hours: longer casts and stronger reeling. The whole system
## can be switched off.

signal changed
signal camp_moved
signal traps_changed
## A chore was done (dig, pull): the angler plays it out.
signal acted(kind: String)

const ENERGY_LOW := 35.0          # below this, casting and reeling start to weaken
const LOW_MULT := 0.7             # the weakest you ever get
const WELL_FED_MULT := 1.1
const WELL_FED_MIN := 240.0       # game minutes of "well fed" from a cooked fish
## A proper night's sleep (WELL_RESTED_HOURS, most of it at night) makes you "well rested"
## for the rest of that day: every energy cost is cut to WELL_RESTED_DRAIN.
const WELL_RESTED_HOURS := 6.0
const WELL_RESTED_NIGHT := 5.0    # of those hours, how many between 10 PM and 6 AM
const WELL_RESTED_DRAIN := 0.6
const SLEEP_TIMES := {"dawn": 5.5, "noon": 12.0, "dusk": 18.5, "night": 22.0}
const SEINE_WEAR := 1.0 / 30.0    # of the net's life each haul uses
const SEINE_HOLES := 0.7          # worn past this it's full of holes and holds fewer
const BAG_REST := 1.4             # a night in the sleeping bag gives back this much more
## Resting (sitting on the log by the fire, or on the bed in the shack): energy a real
## second. Beside a dead fire it's slower.
const REST_RATE := 0.25
const REST_COLD := 0.12
const TRAP_PER_HOUR := 0.8        # baitfish a minnow trap catches per game hour
const TRAP_MAX := 8

# drain per real second of each activity (the clock runs 2 game minutes a second)
const DRAIN_WALK := 0.09
const DRAIN_BOAT := 0.05
const DRAIN_FIGHT := 0.25
const DRAIN_CAST := 0.6
const HUNGER_PER_GAME_MIN := 0.06

var enabled := true
var energy := 100.0               # 0..100
var fullness := 80.0              # 0..100
var well_fed_until := -1.0        # absolute game minute
var well_rested_day := -1         # the day you woke from a good night's sleep
var food: Dictionary = {&"sandwich": 1}   # food id -> count, in your pack (story mode starts with one sandwich)
## The cooked fish in your pack, oldest first: {species, weight, length}. food["cooked_fish"] counts them.
var cooked: Array = []
const COFFEE_MIN := 10.0           # game minutes a pot takes on the fire
const PACK_FOOD := 6               # meals your pack holds; a cooler holds six more
var camp_tile := Vector2i(-1, -1) # where the tent is pitched (-1 = no camp)
## Which lake the tent is on: you have one tent, so camping on another lake takes it there.
var camp_map: StringName = &"turner_pond"
## Exactly where the tent stands (map tiles, INF = the old spot on its tile) and which
## way it's turned: placed with the ghost (main.gd).
var camp_spot := Vector2.INF
var camp_yaw := 0.4
## A pup tent rented for the night at another lake's bait shop (Glen Charlie Baits): the
## lake, the day it was rented, and where it's pitched (INF = not up yet). Gone after the
## next morning, or when you take the bus.
var pup := {}
const PUP_PRICE := 6
## Sleeping without a tent: on a bus stop bench, you get back only this much of a night.
const BENCH_SHELTER := 0.5
## Where your sleeping bag is laid out: "tent" (it goes where the tent goes), "home" (the
## platform, shack or cabin), or "" rolled up with you. In a rented tent it's pup.bag.
var bag_at := ""
var traps: Array = []             # {tile: Vector2i, set_at: float}
var trap_spots: Array = []        # {center: Vector2 (tiles), radius, mult}: moving water fills traps faster
var _last_abs := -1.0
## What you're eating or drinking, in your hand: {id, of (bites in all), left, fullness and
## energy (what the whole of it gives), fed (minutes of well fed, with the last bite),
## species, weight and length (a cooked fish), mug (coffee from your own pot)}. Empty: nothing.
var held := {}
signal held_changed
## Bites or sips in each, and the seconds between them if you don't ask for one (Cross).
const BITES := {&"coffee": 7, &"sandwich": 6, &"fish_sandwich": 7, &"cooked_fish": 6, &"canned_stew": 6, &"trail_mix": 5, &"apples": 5}
const BITE_EVERY := 5.0
const SIP_EVERY := 8.0
const FIRST_BITE := 0.5
var eater: EatPose               # the angler you see, if their hands can show it
var _bite_t := 0.0
var held_for := 0.0   # seconds since it was taken in hand (bite_prompt)


func _process(dt: float) -> void:
	if not WorldClock.paused:   # (a menu's up, or the title)
		eat_tick(dt)
	var now := now_abs()
	if _last_abs >= 0.0 and now > _last_abs and enabled:
		fullness = maxf(0.0, fullness - (now - _last_abs) * HUNGER_PER_GAME_MIN)
	_last_abs = now


## Absolute game time in minutes since day 1, 00:00.
func now_abs() -> float:
	return float(WorldClock.day - 1) * 1440.0 + WorldClock.minutes


func has_camp() -> bool:
	return camp_tile.x >= 0 and camp_map == GameState.map_id


## The tent is up, but on another lake.
func tent_elsewhere() -> bool:
	return camp_tile.x >= 0 and camp_map != GameState.map_id


## Minnow traps out on this lake (each trap remembers its lake).
func traps_here() -> Array:
	return traps.filter(func(t): return StringName(t.get("map", "turner_pond")) == GameState.map_id)


func is_well_fed() -> bool:
	return enabled and now_abs() < well_fed_until


func is_well_rested() -> bool:
	return enabled and WorldClock.day == well_rested_day


## Minutes of a sleep from `start` (minute of the day) lasting `mins` that fall between
## 10 PM and 6 AM.
static func night_minutes(start: float, mins: float) -> float:
	var n := 0.0
	var t := 0.0
	while t < mins:
		var step := minf(5.0, mins - t)
		var m := fmod(start + t + step * 0.5, 1440.0)
		if m >= 1320.0 or m < 360.0:
			n += step
		t += step
	return n


# ------------------------------------------------------------ effects on fishing

func cast_mult() -> float:
	return _mult()


func reel_mult() -> float:
	return _mult()


func _mult() -> float:
	if not enabled:
		return 1.0
	var m := 1.0
	if energy < ENERGY_LOW:
		m = lerpf(LOW_MULT, 1.0, energy / ENERGY_LOW)
	if is_well_fed():
		m *= WELL_FED_MULT
	return m


func drain(amount: float) -> void:
	if not enabled or amount <= 0.0:
		return
	if WorldClock.weather == &"rain" and GameState.wearing(&"rain_jacket"):
		amount *= Wear.RAIN_DRAIN
	if is_well_rested():
		amount *= WELL_RESTED_DRAIN
	energy = maxf(0.0, energy - amount)
	changed.emit()


## Sitting down for a while: energy comes back slowly, in real time.
func rest(dt: float, warm := true) -> void:
	if not enabled or energy >= 100.0:
		return
	energy = minf(100.0, energy + (REST_RATE if warm else REST_COLD) * dt)
	changed.emit()


func set_enabled(on: bool) -> void:
	enabled = on
	changed.emit()


# ------------------------------------------------------------ camp

## Where the tent stands (map tiles).
func tent_spot() -> Vector2:
	return camp_spot if camp_spot != Vector2.INF else Vector2(camp_tile) + Vector2(0.15, 0.2)


## Flat, dry, open ground: grass, a clearing, sand, the sand-pit campsite.
static func can_camp_on(map: LakeMap, t: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := map.char_at(t + Vector2i(dx, dy))
			if map.is_water(t + Vector2i(dx, dy)) and dx == 0 and dy == 0:
				return false
			if c in ["H", "W", "O", "=", "U", "Z"]:
				return false
	return map.char_at(t) in [".", ",", "s", "K", "@", "p", "u"]


func pitch(t: Vector2i) -> void:
	camp_tile = t
	camp_map = GameState.map_id
	camp_spot = Vector2.INF
	camp_yaw = 0.4
	camp_moved.emit()
	changed.emit()


## Pitches the tent at an exact spot (map tiles), turned by `yaw`.
func pitch_at(spot: Vector2, yaw: float) -> void:
	camp_tile = Vector2i(floori(spot.x), floori(spot.y))
	camp_map = GameState.map_id
	camp_spot = spot
	camp_yaw = yaw
	acted.emit("place")
	camp_moved.emit()
	changed.emit()


func pack_up() -> void:
	camp_tile = Vector2i(-1, -1)
	camp_moved.emit()
	changed.emit()


func near_camp(t: Vector2i, r: int = 3) -> bool:
	if near_pup(t, r):
		return true
	return has_camp() and absi(t.x - camp_tile.x) <= r and absi(t.y - camp_tile.y) <= r


## The rented pup tent is yours for tonight, on this lake.
func pup_rented() -> bool:
	if pup.is_empty() or StringName(pup.get("map", "")) != GameState.map_id:
		return false
	var d := int(pup.get("day", -9))
	# rented today, or slept in last night and it's still morning
	return WorldClock.day == d or (WorldClock.day == d + 1 and WorldClock.minutes < 11.0 * 60.0)


func pup_pitched() -> bool:
	return pup_rented() and pup.has("x")


func pup_spot() -> Vector2:
	return Vector2(float(pup.x), float(pup.y)) if pup_pitched() else Vector2.INF


func near_pup(t: Vector2i, r: int = 3) -> bool:
	if not pup_pitched():
		return false
	var c := Vector2i(floori(float(pup.x)), floori(float(pup.y)))
	return absi(t.x - c.x) <= r and absi(t.y - c.y) <= r


func rent_pup() -> bool:
	if pup_rented() or GameState.cash < PUP_PRICE:
		return false
	GameState.cash -= PUP_PRICE
	pup = {"map": String(GameState.map_id), "day": WorldClock.day}
	changed.emit()
	return true


func pitch_pup(spot: Vector2, yaw: float) -> void:
	pup.x = spot.x
	pup.y = spot.y
	pup.yaw = yaw
	acted.emit("place")
	camp_moved.emit()
	changed.emit()


func pack_pup() -> void:
	pup = {}
	camp_moved.emit()
	changed.emit()


## The bag's rolled up and with you: not laid out anywhere (a packed-up tent has it with it).
func bag_loose() -> bool:
	if not GameState.has_gear(&"sleeping_bag") or bag_here("rented"):
		return false
	match bag_at:
		"tent": return camp_tile.x < 0
		"home": return HomeBase.home_level < HomeBase.INDOORS and camp_tile != HomeBase.home_tile   # (the tent's off the platform)
	return true


## The bag's laid out in this shelter ("tent", "home" or "rented").
func bag_here(where: String) -> bool:
	if not GameState.has_gear(&"sleeping_bag"):
		return false
	if where == "rented":
		return pup_rented() and bool(pup.get("bag", false))
	return bag_at == where


func lay_bag(where: String) -> void:
	bag_at = "" if where == "rented" else where
	pup.erase("bag")
	if where == "rented":
		pup["bag"] = true
	changed.emit()


func roll_bag() -> void:
	bag_at = ""
	pup.erase("bag")
	changed.emit()


## Sleeps until the next dawn, noon, dusk or night. Returns the hours slept. `shelter`
## is what you sleep in (HomeBase.sleep_mult: a platform, shack or cabin rests you better); `in_bag`: your sleeping bag's laid
## out in it.
func sleep_until(which: String, shelter := 1.0, in_bag := false) -> float:
	finish_held()
	var target: float = SLEEP_TIMES[which] * 60.0
	var now := WorldClock.minutes
	var mins := target - now
	if mins <= 30.0:
		mins += 1440.0
	var fed_factor := 0.5 + 0.5 * fullness / 100.0
	var bag := BAG_REST if in_bag else 1.0
	if enabled:
		energy = minf(100.0, energy + mins / 60.0 * 10.0 * fed_factor * bag * shelter)
	var good_night := mins >= WELL_RESTED_HOURS * 60.0 and night_minutes(now, mins) >= WELL_RESTED_NIGHT * 60.0
	WorldClock.advance(mins)
	_last_abs = now_abs()
	if good_night:
		well_rested_day = WorldClock.day
	if enabled:
		fullness = maxf(0.0, fullness - mins * HUNGER_PER_GAME_MIN * 0.5)   # you burn less asleep
	changed.emit()
	return mins / 60.0


## Cooks a kept fish over the fire: a cooked fish in your pack (it needs a free meal
## slot), to eat when you like or put in a fish sandwich. Returns a line for the HUD.
func cook(creel_index: int) -> String:
	if creel_index < 0 or creel_index >= GameState.creel.size() or not can_cook():
		return ""
	var c: Dictionary = GameState.creel[creel_index]
	GameState.creel.remove_at(creel_index)
	GameState.creel_changed.emit()
	_sync_cooked()
	cooked.append({"species": String(c.species), "weight": float(c.weight), "length": float(c.length)})
	food[&"cooked_fish"] = int(food.get(&"cooked_fish", 0)) + 1
	acted.emit("cook")
	WorldClock.advance(20.0)
	_last_abs = now_abs()
	changed.emit()
	var sp: FishSpecies = DB.species.get(StringName(c.species))
	return "Cooked %s +1" % (sp.display_name if sp else "fish")


## Room in the pack for one more meal (a cooked fish goes in it).
## (cooked fish stack in one spot, like the creel: once you have one, more always fit)
func can_cook() -> bool:
	return DB.food.has(&"cooked_fish") and (int(food.get(&"cooked_fish", 0)) > 0 or food_count() < food_capacity())


## Keeps the cooked list as long as the pack's cooked fish count (old saves, odd edits).
func _sync_cooked() -> void:
	var n := int(food.get(&"cooked_fish", 0))
	while cooked.size() < n:
		cooked.append({"species": "", "weight": 0.6})
	while cooked.size() > n:
		cooked.pop_back()


## Takes one cooked fish in hand by its place in `cooked` (the cooking scene picks which).
func hold_cooked(i: int) -> bool:
	_sync_cooked()
	if i < 0 or i >= cooked.size():
		return false
	var e: Dictionary = cooked[i]
	cooked.remove_at(i)
	cooked.push_front(e)
	return hold(&"cooked_fish")


## Cups left in your bag of grounds.
func coffee_left() -> int:
	return int(GameState.gear.get(&"coffee_grounds", 0))


## A cup of coffee from the pot on your fire, straight into your hand in the mug (it doesn't
## go in your pack): the same as a cup from the bait shop.
func make_coffee() -> bool:
	if not GameState.has_gear(&"coffee_pot") or coffee_left() <= 0 or not DB.food.has(&"coffee"):
		return false
	GameState.gear[&"coffee_grounds"] = coffee_left() - 1
	if coffee_left() <= 0:
		GameState.gear.erase(&"coffee_grounds")
	GameState.equipment_changed.emit()
	WorldClock.advance(COFFEE_MIN)
	_last_abs = now_abs()
	food[&"coffee"] = int(food.get(&"coffee", 0)) + 1
	return hold(&"coffee", true)


## Slices of bread a fish sandwich takes (bread is bought as bait: GameState.tackle).
const SANDWICH_BREAD := 2


func can_make_sandwich() -> bool:
	return GameState.lure_count(&"bread") >= SANDWICH_BREAD and DB.food.has(&"fish_sandwich")


## Puts a cooked fish (by its place in `cooked`) between two slices of bread: a fish
## sandwich in your pack (it fills far more than the fish alone, and you're well fed
## longer). It takes the cooked fish's place in the pack. Returns a line for the HUD.
func make_fish_sandwich(i: int) -> String:
	_sync_cooked()
	if i < 0 or i >= cooked.size() or not can_make_sandwich():
		return ""
	cooked.remove_at(i)
	food[&"cooked_fish"] = int(food.get(&"cooked_fish", 0)) - 1
	if food[&"cooked_fish"] <= 0:
		food.erase(&"cooked_fish")
	for k in SANDWICH_BREAD:
		GameState.consume(&"bread")
	WorldClock.advance(5.0)
	_last_abs = now_abs()
	food[&"fish_sandwich"] = int(food.get(&"fish_sandwich", 0)) + 1
	changed.emit()
	return "%s +1" % (DB.food[&"fish_sandwich"] as FoodData).display_name


## Meal spots in use. Cooked fish are one stack, so however many there are, they take one.
func food_count() -> int:
	var n := 0
	for k in food:
		n += mini(int(food[k]), 1) if k == &"cooked_fish" else int(food[k])
	return n


func food_capacity() -> int:
	return PACK_FOOD + (6 if GameState.has_gear(&"cooler") else 0) + (Wear.FANNY_MEALS if GameState.wearing(&"fanny_pack") else 0)


func add_food(id: StringName) -> bool:
	if food_count() >= food_capacity():
		return false
	food[id] = int(food.get(id, 0)) + 1
	changed.emit()
	return true


## What the whole of a food gives: {fullness, energy}. A cooked fish goes by its size (the
## one you'd eat next).
func worth(id: StringName) -> Dictionary:
	var f: FoodData = DB.food.get(id)
	if f == null:
		return {"fullness": 0.0, "energy": 0.0}
	var fill := f.fullness * (Story.fish_fill_mult() if f.fish_meal and f.fullness > 0.0 else 1.0)
	if id == &"cooked_fish":
		var e: Dictionary = cooked[0] if not cooked.is_empty() else {}
		fill = (20.0 + float(e.get("weight", 0.6)) * 18.0) * Story.fish_fill_mult()
	return {"fullness": fill, "energy": f.energy}


## Takes a food out of your pack and into your hand. It's eaten a bite at a time
## (eat_tick, bite), so what it gives comes bit by bit. Anything already in your hand is
## finished off first. `mug`: coffee from your own pot.
func hold(id: StringName, mug := false) -> bool:
	var f: FoodData = DB.food.get(id)
	if f == null or int(food.get(id, 0)) <= 0:
		return false
	finish_held()
	_sync_cooked()
	var w := worth(id)
	held = {"id": String(id), "of": int(BITES.get(id, 5)), "left": int(BITES.get(id, 5)), "fullness": w.fullness, "energy": w.energy, "fed": f.well_fed_min, "mug": mug}
	if id == &"cooked_fish":
		var e: Dictionary = cooked.pop_front()
		held.species = String(e.get("species", ""))
		held.weight = float(e.get("weight", 0.6))
		held.length = CookedFish.length(e)
		if Story.fish_fill_mult() < 1.0:
			Story.think_once("turner_fish")   # (story mode: Turner fish only half fill you until it's treated)
	food[id] = int(food[id]) - 1
	if food[id] <= 0:
		food.erase(id)
	_bite_t = FIRST_BITE
	held_for = 0.0
	held_changed.emit()
	changed.emit()
	return true


func is_holding() -> bool:
	return not held.is_empty()


func held_food() -> FoodData:
	return DB.food.get(StringName(held.get("id", ""))) if is_holding() else null


## Each frame you're out in the world: the next bite when it's time. The angler
## lifts it to their mouth (EatPose, which calls bite()) if you can see them with a hand
## free; at the wheel, in a boat or fishing it just goes down.
func eat_tick(dt: float) -> void:
	if not is_holding():
		return
	held_for += dt
	_bite_t -= dt
	if _bite_t <= 0.0:
		next_bite()


## The button for it, while there's something in a hand that's free: said for the first few
## seconds, then only with the usual prompts.
func bite_prompt() -> Array:
	if not is_holding() or eater == null or not is_instance_valid(eater) or not eater.can_eat():
		return []
	return [["bite", "Sip" if held_food().drink else "Bite", {"quiet": held_for > 6.0}]]


## The next bite now (a tap of Cross, or it's time).
func next_bite() -> void:
	var f := held_food()
	if f == null:
		held = {}
		return
	if eater != null and is_instance_valid(eater) and eater.can_eat():
		if not eater.start():
			return   # (still on the last one)
	else:
		bite()
	_bite_t = (SIP_EVERY if f.drink else BITE_EVERY) * randf_range(0.8, 1.25)


## One bite or sip: its share of what the food gives. The last one leaves your hand empty.
func bite(quiet := false) -> void:
	var f := held_food()
	if f == null or int(held.left) <= 0:
		return
	var part := 1.0 / float(held.of)
	fullness = clampf(fullness + float(held.fullness) * part, 0.0, 100.0)   # (coffee: less full, more awake)
	energy = minf(100.0, energy + float(held.energy) * part)
	held.left = int(held.left) - 1
	if not quiet:
		Sfx.play("camp_coffee_01" if f.drink else "cook_eat_01" if f.fish_meal else "camp_snack_01", 0.4, 0.08)
	if int(held.left) <= 0:
		if float(held.fed) > 0.0:
			well_fed_until = maxf(well_fed_until, now_abs() + float(held.fed))
		held = {}
		held_changed.emit()
	changed.emit()


## The rest of it at once (you start on something else, or go to sleep).
func finish_held() -> void:
	while is_holding() and held_food() != null:
		bite(true)
	held = {}


## All of it on the spot, for the menus that stay open. Returns a line for the HUD.
func eat(id: StringName) -> String:
	var f: FoodData = DB.food.get(id)
	if not hold(id):
		return "Nothing like that in your pack."
	Sfx.play("camp_coffee_01" if f.drink else "cook_eat_01" if f.fish_meal else "camp_snack_01", 0.5)
	finish_held()
	if f.drink:
		return "You drink the %s. Energy +%d, hunger +%d." % [f.display_name.to_lower(), int(f.energy), int(-f.fullness)]
	return "You eat the %s. %d meals left in your pack." % [f.display_name.to_lower(), food_count()]


# ------------------------------------------------------------ bait

## Digging for nightcrawlers on grass: an hour's work, best at night or in the rain.
func dig_worms() -> String:
	var h := WorldClock.hour()
	var n := randi_range(2, 5)
	var why := ""
	if h >= 20.0 or h < 5.0:
		if GameState.has_gear(&"headlamp"):
			n *= 2
			why = " Night is when they come up: easy picking by headlamp."
		else:
			n += 1
			why = " They're up on the grass tonight. A headlamp would help you see them."
	if WorldClock.weather == &"rain":
		n += 4
		why += " The rain brought them up."
	WorldClock.advance(60.0)
	drain(4.0)
	acted.emit("dig")
	GameState.add_tackle(&"nightcrawlers", n)
	return "You dig up %d nightcrawlers.%s" % [n, why]


## Seining the shallows: half an hour, best along weedy or sandy shallows by day. The toss
## (main.gd) draws what's in the net before it's ashore, so the count comes first.
func seine_catch(map: LakeMap, t: Vector2i) -> int:
	var weedy := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var cv := map.cover_at_tile(t + Vector2i(dx, dy))
			if cv == "weeds" or cv == "lily":
				weedy += 1
	var n := randi_range(1, 3) + mini(4, weedy / 3)
	if WorldClock.daylight() < 0.3:
		n = maxi(0, n - 2)
	if float(GameState.gear_wear.get(&"seine", 0.0)) > SEINE_HOLES:
		n = ceili(n * 0.6)
	return n


## The net's ashore with `n` in it.
func seine(n: int, bait: StringName) -> String:
	WorldClock.advance(30.0)
	drain(5.0)
	var done := " The net's worn out." if GameState.wear_gear(&"seine", SEINE_WEAR) else ""
	var lure: LureData = DB.lure(bait)
	if n <= 0:
		return "The net comes up empty. Try weedy shallows in daylight." + done
	GameState.add_tackle(bait, n)
	return "The seine comes up with %d %s.%s" % [n, lure.display_name.to_lower() if lure else "baitfish", done]


## Minnow traps you own that aren't out in the water.
func traps_loose() -> int:
	return maxi(0, GameState.gear_count(&"minnow_trap") - traps.size())


func set_trap(t: Vector2i) -> String:
	if traps_loose() <= 0:
		return "No trap to set."
	traps.append({"tile": t, "set_at": now_abs(), "map": String(GameState.map_id)})
	Sfx.play("trap_set_01", 0.6)
	acted.emit("pull")
	traps_changed.emit()
	return "Trap set, baited with bread. Come back in a few hours."


func trap_near(t: Vector2i, r: int = 2) -> int:
	for i in traps.size():
		if StringName(traps[i].get("map", "turner_pond")) != GameState.map_id:
			continue
		var tt: Vector2i = traps[i].tile
		if absi(tt.x - t.x) <= r and absi(tt.y - t.y) <= r:
			return i
	return -1


## The trap spot a tile is in ({} for none).
func trap_spot_at(t: Vector2i) -> Dictionary:
	for sp in trap_spots:
		if (Vector2(t) + Vector2(0.5, 0.5)).distance_to(sp.center) <= float(sp.radius):
			return sp
	return {}


func trap_mult(t: Vector2i) -> float:
	for sp in trap_spots:
		if sp.get("riffle", false) and not Story.riffle_ok():
			continue   # (story mode: the barrel's leak keeps the baitfish away from the inlet)
		if (Vector2(t) + Vector2(0.5, 0.5)).distance_to(sp.center) <= float(sp.radius):
			return float(sp.mult)
	return 1.0


func check_trap(i: int, bait: StringName) -> String:
	var hours := (now_abs() - float(traps[i].set_at)) / 60.0
	var t: Vector2i = traps[i].tile
	var n := mini(TRAP_MAX, int(floor(hours * TRAP_PER_HOUR * trap_mult(traps[i].tile) + randf() * 0.8)))
	traps.remove_at(i)
	if n > 0:
		Story.on_live_bait()
	Sfx.play("trap_haul_01", 0.6)
	acted.emit("pull")
	traps_changed.emit()
	var lure: LureData = DB.lure(bait)
	if n <= 0:
		return "Nothing in the trap yet. Leave it longer next time."
	if trap_spot_at(t).get("crayfish", false) and DB.lure(&"crayfish"):
		# the wetland pond: about half of what crawls in is crayfish
		var cray := n / 2 + (1 if randf() < 0.5 and n % 2 == 1 else 0)
		n -= cray
		GameState.add_tackle(&"crayfish", cray)
		GameState.add_tackle(bait, n)
		return "%d %s and %d crayfish in the trap after %.0f hours." % [n, lure.display_name.to_lower() if lure else "baitfish", cray, hours]
	GameState.add_tackle(bait, n)
	return "%d %s in the trap after %.0f hours." % [n, lure.display_name.to_lower() if lure else "baitfish", hours]


# ------------------------------------------------------------ save

func to_dict() -> Dictionary:
	var tr: Array = []
	for t in traps:
		tr.append({"x": t.tile.x, "y": t.tile.y, "set_at": t.set_at, "map": String(t.get("map", "turner_pond"))})
	return {"enabled": enabled, "energy": energy, "fullness": fullness, "well_fed_until": well_fed_until,
		"well_rested_day": well_rested_day,
		"food": GameState._keys_to_str(food), "camp": [camp_tile.x, camp_tile.y], "camp_map": String(camp_map), "traps": tr,
		"spot": [camp_spot.x, camp_spot.y] if camp_spot != Vector2.INF else [], "yaw": camp_yaw, "pup": pup, "cooked": cooked, "held": held,
		"bag_at": bag_at}


func from_dict(d: Dictionary) -> void:
	enabled = bool(d.get("enabled", true))
	energy = float(d.get("energy", 100.0))
	fullness = float(d.get("fullness", 80.0))
	well_fed_until = float(d.get("well_fed_until", -1.0))
	well_rested_day = int(d.get("well_rested_day", -1))
	food = GameState._keys_to_sn(d.get("food", {"sandwich": 2, "trail_mix": 2}), false)
	for k in food:
		food[k] = int(food[k])
	cooked = d.get("cooked", []).duplicate(true)
	_sync_cooked()
	held = (d.get("held", {}) as Dictionary).duplicate()
	if held_food() == null or int(held.get("left", 0)) <= 0:
		held = {}
	_bite_t = SIP_EVERY
	held_changed.emit()
	var c: Array = d.get("camp", [-1, -1])
	camp_tile = Vector2i(int(c[0]), int(c[1]))
	camp_map = StringName(d.get("camp_map", "turner_pond"))
	var sp: Array = d.get("spot", [])
	camp_spot = Vector2(float(sp[0]), float(sp[1])) if sp.size() == 2 else Vector2.INF
	camp_yaw = float(d.get("yaw", 0.4))
	pup = d.get("pup", {})
	bag_at = String(d.get("bag_at", ""))
	traps.clear()
	for t in d.get("traps", []):
		traps.append({"tile": Vector2i(int(t.x), int(t.y)), "set_at": float(t.set_at), "map": String(t.get("map", "turner_pond"))})
	if traps.size() > GameState.gear_count(&"minnow_trap"):
		GameState.gear[&"minnow_trap"] = traps.size()   # (set before traps were sold: they're yours)
	_last_abs = now_abs()
	camp_moved.emit()
	traps_changed.emit()
	changed.emit()
