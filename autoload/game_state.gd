extends Node
## Cash, gear, tackle box and save/load.

signal cash_changed(cash: int)
signal tackle_changed
signal equipment_changed
signal creel_changed
signal worn_changed

## Story mode keeps this many save files. Each has a folder of its own under SAVES
## (file_1, file_2 ...) with everything that belongs to it: the save, the paper maps and
## the angler. Settings are shared by all of them.
const FILES := 5
const SAVES := "user://saves/"
## The file being played: 1 to FILES, the one last saved when the game starts. Free Fish
## plays on it too (gear, cash, lakes, angler). 0: no story yet, so Free Fish has a folder
## of its own (and the tests theirs, so they never touch the player's).
var file := 0
var save_path := file_path(0, "save.json")
## Story mode starts with what's left of a $20 bill after buying the land for $13
## (Booker's story), a sandwich and one worm, and no rod: the shopkeeper at Bruce's
## Baits gives you his granddaughter's old princess rod on your first visit (Story).
const START_CASH := 7
## The main menu shows when the game starts (and after "Main menu" in the pause
## menu); never in the headless tests.
var _is_test: bool = OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script")
var show_title := not _is_test
## Free Fish: the same save (gear, cash, fish log), with energy and hunger off. The
## career's own energy and hunger setting is what goes in the save.
var free_fish := false
var career_camp_enabled := true
## Free Fish's season (0 spring .. 3 winter), picked on the title screen.
var free_season := 1
## Set when a sleep carried the calendar into a new season: the scene reloads to
## redraw the world, and the angler wakes by the tent (main.gd). Not saved.
var woke_at := Vector2.INF   # where you lay down (map px) at Wayne's lakehouse
var wake_at_camp := false
## Lakes the player can pick in Free Fish (and ride the bus to in the story).
var unlocked_maps: Array[StringName] = [&"turner_pond"]
## The story's lake: where the game opens (Free Fish borrows map_id for its own pick).
var story_map: StringName = &"turner_pond"
## A boat rented from a lake's boatyard: good for the day it was rented, on that lake.
var rental: StringName = &""
var rental_day := -1
## Bus rides taken (the truck comes later, once you're tired of the bus).
var bus_trips := 0
## Where you appear after a reload that moved you: "bus" (off the bus, at the stop),
## "truck" (out of the truck where it parks), "ramp" (a rented boat brought round). Not saved.
var arrive_at := ""
## Where you were when the game was saved, so a load puts you (and the boat you were in or
## carrying) back there: {map, x, y, in_boat, carry_canoe, boat: [x, y, heading, ashore, kind]}.
## The story's spot only: Free Fish keeps the one it loaded. main.gd sets player_ref.
var saved_spot: Dictionary = {}
var player_ref: Node2D
## In your shack or cabin (main.gd's HomeInterior): saved, so a load puts you back inside.
var inside := false
const HOME_MAP := &"turner_pond"
const BUS_FARE := 5
const CREEL_LIMIT := 8

## Free Fish hands you these instead of story-only rods (the princess rod), on top of
## any other rods you've bought: the starter spinning rod and its basic reel.
const FREE_FISH_RODS: Array[StringName] = [&"medium_spinning"]
const START_ROD := &"princess_rod"

var cash: int = START_CASH
var owned_rods: Array[StringName] = []
var rod_lines: Dictionary = {}   # rod id -> line id
## The rod in your hands (&"": no rod yet). Each rod keeps its own rig: changing this puts
## the lure, bobber depth, leader and drag away with the old rod and brings back the new one's.
var equipped_rod: StringName = &"":
	set(id):
		if id == equipped_rod:
			return
		var old := equipped_rod
		if old != &"":
			rod_rigs[old] = _rig_now()
		equipped_rod = id
		if id != &"":
			_take_up_rig(id)
## The story's own rod while Free Fish lends you another (that's what goes in the save).
var career_rod: StringName = &""
var equipped_lure: StringName = &"nightcrawlers"
var tackle: Dictionary = {&"nightcrawlers": 1}
var bobber_depth_m: float = 1.5
## Drag as a fraction of line strength. Above 1.0 the line can snap on a surge.
var drag: float = 0.7
## How your other rods are rigged: rod id -> {lure, depth, leader, drag}. The rod in hand
## isn't in here; its rig is equipped_lure, bobber_depth_m, use_leader and drag.
var rod_rigs: Dictionary = {}
var creel: Array = []   # {species, weight, length, lure}
var map_id: StringName = &"turner_pond"
var owned_reels: Array[StringName] = []
var rod_reels: Dictionary = {}   # rod id -> reel id
var gear: Dictionary = {&"tent": 1}   # gear id -> count (1 for owned items, packs for leaders)
var worn: Dictionary = {}             # slot ("back", "torso", "waist", "legs") -> gear id (see Wear)
var gear_wear: Dictionary = {}        # gear id -> 0 new .. 1 worn out (the seine net)
var headlamp_on := true    # the headlamp lights up at night when you own one
var use_leader := false               # tie on a wire leader (uses one when the lure is lost)
## Line on the reel (Booker's design, 2026-12-13): each reel and line holds so much
## (ReelView.capacity_for); casts, fish and snags wear the line near the knot, which
## makes it weaker until you retie; every retie or lure change cuts a little off, and
## break-offs take more, until the spool is short and wants respooling from a roll.
const ROLL_M := 150.0          # one roll of line spools a reel two or three times
const RETIE_CUT_M := 0.6       # line cut off by a retie (or a lure change)
const RETIE_MIN := 2.0         # game minutes a retie takes
const RESPOOL_MIN := 10.0
const BREAK_LOSS_M := 2.0      # line lost when it parts (snag, snap, bite-off)
const BRAID_WEAR := 1.5        # braid wears faster
var rod_spooled: Dictionary = {}   # rod id -> metres of line on its reel
var rod_knot: Dictionary = {}      # rod id -> 0..1 health of the line at the knot
var line_rolls: Dictionary = {}    # line id -> metres left on rolls you own
## Junk pulled out of the pond (ids from the layout's "# spot wjunk_*" lines): cleaning up the lake.
var junk_cleaned: Array = []
var finds: Array = []             # things picked up around the lakes (the shed antler...)
const STALE_AFTER_MIN := 1440.0       # a day without a cooler and kept fish lose value
const STALE_MULT := 0.6
## The shops' daily wanted fish (see Bounty): this save's picks, and how many you've sold.
var bounty_seed := 0
var bounty_sold: Dictionary = {}   # map id -> {"day", "n"}

# Recent loud noise (outboard) in overworld coordinates, for spooking.
var _noise: Array = []   # {pos: Vector2, t: float}
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	while not _noise.is_empty() and _time - float(_noise[0].t) > 20.0:
		_noise.pop_front()


func _ready() -> void:
	if _is_test:
		give_rod(START_ROD)   # (the tests fish from the start)
	else:
		_adopt_single_save()
		use_file(last_file())


# ------------------------------------------------------------ save files

## Where file `n` keeps something ("save.json", "angler.json", "map_<lake>.json").
func file_path(n: int, what: String) -> String:
	if _testing():
		return "user://test_" + what if n == 0 else "user://test_saves/file_%d/%s" % [n, what]
	return SAVES + ("free_fish/" if n == 0 else "file_%d/" % n) + what


static func _testing() -> bool:
	return OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script")


## Points the game at a save file (load_game() reads it).
func use_file(n: int) -> void:
	file = n
	save_path = file_path(n, "save.json")
	DirAccess.make_dir_recursive_absolute(save_path.get_base_dir())
	AnglerLook.use(file_path(n, "angler.json"))
	_peek_story_map()


## The story file saved last, or 0 if there are none.
func last_file() -> int:
	var best := 0
	var newest := -1
	for n in range(1, FILES + 1):
		var p := file_path(n, "save.json")
		if FileAccess.file_exists(p) and int(FileAccess.get_modified_time(p)) > newest:
			newest = int(FileAccess.get_modified_time(p))
			best = n
	return best


## What the title screen says about a file: {} if it's empty, {"day", "cash"}, or
## {"damaged": true} if there's a save that can't be read.
func file_info(n: int) -> Dictionary:
	var p := file_path(n, "save.json")
	if not FileAccess.file_exists(p):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(data) != TYPE_DICTIONARY:
		return {"damaged": true}
	return {"day": int(data.get("day", 1)), "cash": int(data.get("cash", 0))}


## Erases a file: the save, its maps and its angler.
func erase_file(n: int) -> void:
	var dir := file_path(n, "save.json").get_base_dir()
	if n < 1 or not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


## The game used to have one save, loose in user://. The first time this runs, a copy of it
## (with its maps and angler) becomes File 1; the old files stay where they are as a backup.
## Copied to one side first, so a copy that's cut short is just made again next time.
func _adopt_single_save() -> void:
	if DirAccess.dir_exists_absolute(SAVES):
		return
	var old: Array = Array(DirAccess.get_files_at("user://")).filter(func(f: String):
		return f == "save.json" or f == "angler.json" or (f.begins_with("map_") and f.ends_with(".json")))
	if old.is_empty():
		return
	var side := "user://saves_copying/"
	var to := side + ("file_1/" if old.has("save.json") else "free_fish/")
	DirAccess.make_dir_recursive_absolute(to)
	for f in old:
		var err := DirAccess.copy_absolute("user://" + f, to + f)
		if err != OK:
			push_error("Couldn't copy the old save's %s (error %d)" % [f, err])
			return
	var moved := DirAccess.rename_absolute(side.trim_suffix("/"), SAVES.trim_suffix("/"))
	if moved != OK:
		push_error("Couldn't put the old save in File 1 (error %d)" % moved)


## Turner Pond: home (the home base, the story's props, the canoe).
func at_home() -> bool:
	return map_id == HOME_MAP


func has_rental() -> bool:
	return rental != &"" and rental_day == WorldClock.day and not at_home()


func rent_boat(kind: StringName, price: int) -> bool:
	if not spend(price):
		return false
	rental = kind
	rental_day = WorldClock.day
	return true


## The lake the save was on, so the game opens there (before the world is built).
func _peek_story_map() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(data) == TYPE_DICTIONARY:
		var m := StringName(data.get("story_map", "turner_pond"))
		if ResourceLoader.exists("res://data/maps/%s.tres" % m):
			story_map = m
			map_id = m


## The bus: pay, ride, and reload on the other lake (you step off at its bus stop).
func travel_to(id: StringName) -> void:
	bus_trips += 1
	rental = &""
	Camp.pup = {}   # (the rented pup tent goes back to the shop)
	map_id = id
	if not free_fish:
		story_map = id
	arrive_at = "bus"


## Driving the truck to another lake (story mode, once Joe's fixed it): no fare, no
## bus count; you get out by the truck where it parks there (main.gd).
func travel_by_truck(id: StringName) -> void:
	rental = &""
	Camp.pup = {}
	map_id = id
	if not free_fish:
		story_map = id
	arrive_at = "truck"


func rod() -> RodData:
	return DB.rod(equipped_rod)


## False until the shopkeeper gives you the princess rod (or Free Fish lends you one).
func has_rod() -> bool:
	return rod() != null


## A rod handed to you (the shopkeeper's gift): it comes with its reel and line.
func give_rod(id: StringName) -> void:
	var r := DB.rod(id)
	if r == null:
		return
	if not id in owned_rods:
		owned_rods.append(id)
	if not rod_lines.has(id):
		rod_lines[id] = &"mono_4" if id == START_ROD else &"mono_6"
	if id == START_ROD:
		if not &"push_button" in owned_reels:
			owned_reels.append(&"push_button")
		rod_reels[id] = &"push_button"
	equipped_rod = id
	if not free_fish:
		career_rod = id
	equipment_changed.emit()


## The rods you can pick up now: what you own, except that Free Fish puts story-only
## rods away and lends you its default rods. Rods hung on the pegs at home stay there.
func rod_choices() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in owned_rods:
		var r := DB.rod(id)
		if r and not (free_fish and r.story_only) and (free_fish or not HomeBase.room.is_hung(id)):
			out.append(id)
	if free_fish:
		for id in FREE_FISH_RODS:
			if not id in out:
				out.append(id)
	return out


## Into Free Fish: if the rod in hand is story-only, a default rod goes in your hand.
func enter_free_fish() -> void:
	career_rod = equipped_rod
	if not free_fish:
		story_map = map_id   # (Free Fish borrows map_id for the lake it picks)
	free_fish = true
	if not equipped_rod in rod_choices():
		equipped_rod = rod_choices()[0]
	equipment_changed.emit()


## Back out of Free Fish: the story's rod comes back.
func leave_free_fish() -> void:
	free_fish = false
	map_id = story_map
	if career_rod in owned_rods:
		equipped_rod = career_rod
	elif not equipped_rod in owned_rods:
		equipped_rod = owned_rods[0] if not owned_rods.is_empty() else &""
	for id in rod_rigs.keys():   # (the lent rods go back, with nothing of yours on them)
		if not id in owned_rods:
			rod_rigs.erase(id)
	equipment_changed.emit()


func line() -> LineData:
	return DB.line(rod_lines.get(equipped_rod, &"mono_6"))


func reel() -> ReelData:
	var id: StringName = rod_reels.get(equipped_rod, &"")
	var r := DB.reel(id)
	return r if r else DB.basic_reel(rod().rod_type if rod() else "spinning")


func line_capacity(rod_id: StringName = equipped_rod) -> float:
	var r := DB.reel(rod_reels.get(rod_id, &""))
	if r == null:
		var rd := DB.rod(rod_id)
		r = DB.basic_reel(rd.rod_type if rd else "spinning")
	return ReelView.capacity_for(r, DB.line(rod_lines.get(rod_id, &"mono_6")))


## Metres of line on the equipped rod's reel.
func spooled_m() -> float:
	# (never more than the reel holds: saves from before the capacities were cut to pond
	# scale carry 150+ m, which kept the spool looking full whatever was out)
	return minf(float(rod_spooled.get(equipped_rod, line_capacity())), line_capacity())


## 0..1: how sound the line is at the knot (1 fresh, after a retie).
func knot() -> float:
	return float(rod_knot.get(equipped_rod, 1.0))


## The line's working strength: worn line near the knot breaks sooner.
func line_strength_lb() -> float:
	return line().strength_lb * lerpf(0.55, 1.0, knot())


func wear_line(amount: float) -> void:
	if line().line_type == "braid":
		amount *= BRAID_WEAR
	rod_knot[equipped_rod] = clampf(knot() - amount, 0.0, 1.0)


func cut_line(m: float) -> void:
	rod_spooled[equipped_rod] = maxf(0.0, spooled_m() - m)


## Cut back the worn line and tie on again: costs a little line and a few minutes.
func retie() -> void:
	cut_line(RETIE_CUT_M)
	rod_knot[equipped_rod] = 1.0
	WorldClock.minutes += RETIE_MIN
	equipment_changed.emit()


func can_respool() -> bool:
	return can_wind(line().id)


## Strip the reel and fill it again from a roll of the same line.
func respool() -> bool:
	return wind_on(line().id)


## The lines you could have on this reel: what's on it now, then every roll you own.
func line_choices() -> Array[StringName]:
	var out: Array[StringName] = [line().id]
	for l in DB.lines.values():
		if float(line_rolls.get(l.id, 0.0)) >= 1.0 and not l.id in out:
			out.append(l.id)
	return out


## Metres of this line it takes to fill the reel on the rod in hand.
func fill_m(line_id: StringName) -> float:
	return ReelView.capacity_for(reel(), DB.line(line_id))


func can_wind(line_id: StringName) -> bool:
	return float(line_rolls.get(line_id, 0.0)) >= fill_m(line_id) - 0.5


## Fills the reel from a roll you own. What was on it is stripped off and lost.
func wind_on(line_id: StringName) -> bool:
	if not can_wind(line_id):
		return false
	rod_lines[equipped_rod] = line_id
	line_rolls[line_id] = maxf(0.0, float(line_rolls[line_id]) - fill_m(line_id))
	rod_spooled[equipped_rod] = line_capacity()
	rod_knot[equipped_rod] = 1.0
	WorldClock.minutes += RESPOOL_MIN
	equipment_changed.emit()
	return true


func reel_speed() -> float:
	return (rod().reel_speed if rod() else 1.0) * reel().retrieve_mult


func has_gear(id: StringName) -> bool:
	return int(gear.get(id, 0)) > 0


func gear_count(id: StringName) -> int:
	return int(gear.get(id, 0))


## All you can own of a thing: the shop won't sell you another. (A net past half worn can
## be replaced early.)
func gear_full(id: StringName) -> bool:
	var g: GearData = DB.gear.get(id)
	if g == null or g.consumable:
		return false
	return gear_count(id) >= g.max_owned and float(gear_wear.get(id, 0.0)) < 0.5


## Wears a thing by `amount`; at 1 it's done for, and gone. Returns true when that happens.
func wear_gear(id: StringName, amount: float) -> bool:
	var w := float(gear_wear.get(id, 0.0)) + amount
	if w < 0.999:
		gear_wear[id] = w
		return false
	gear_wear.erase(id)
	gear.erase(id)
	equipment_changed.emit()
	return true


func leader_on() -> bool:
	return use_leader and leader_id() != &""


## The leader you'd tie on: the heavy ones first, if you have any.
func leader_id() -> StringName:
	for id in [&"heavy_leader", &"wire_leader"]:
		if has_gear(id):
			return id
	return &""


## Teeth this heavy (a good pike) go through a plain wire leader now and then.
const BIG_TEETH_LB := 10.0


func leader_holds(fish_lb: float) -> bool:
	return leader_on() and (fish_lb < BIG_TEETH_LB or leader_id() == &"heavy_leader")


func buy_gear(id: StringName) -> bool:
	var g: GearData = DB.gear.get(id)
	if g == null or gear_full(id) or not spend(g.price):
		return false
	gear[id] = gear_count(id) + g.pack_count if g.consumable else mini(gear_count(id) + 1, g.max_owned)
	gear_wear.erase(id)   # (a new one in place of the worn one)
	if id in [&"wire_leader", &"heavy_leader"]:
		use_leader = true
	if Wear.slot_of(id) != "" and not worn.has(Wear.slot_of(id)):
		put_on(Wear.slot_of(id), id)   # (you walk out of the shop in it)
	equipment_changed.emit()
	return true


func wearing(id: StringName) -> bool:
	return StringName(worn.get(Wear.slot_of(id), &"")) == id


## Puts a thing you own on in its slot; &"" takes off what's there.
func put_on(slot: String, id: StringName) -> void:
	if id == &"":
		worn.erase(slot)
	elif has_gear(id) and Wear.slot_of(id) == slot:
		worn[slot] = id
	else:
		return
	worn_changed.emit()


## The next rod you own (a quiver on your back, L2).
func next_rod() -> void:
	var rods := rod_choices()
	if rods.size() > 1:
		equip_rod(rods[(rods.find(equipped_rod) + 1) % rods.size()])


## Buys a reel and puts it on the equipped rod (it must match the rod's type).
func buy_reel(id: StringName) -> bool:
	var r := DB.reel(id)
	if r == null or rod() == null or r.reel_type != rod().rod_type:
		return false
	if not id in owned_reels:
		if not spend(r.price):
			return false
		owned_reels.append(id)
	put_reel(id)
	return true


## The reels that can go on the rod in hand: the basic one it came with, and the better
## ones you own for its type. (One on a rod you don't have with you stays there.)
func reel_choices() -> Array[StringName]:
	var out: Array[StringName] = []
	if rod() == null:
		return out
	var with_you := rod_choices()
	for r in DB.reels.values():
		if r.reel_type != rod().rod_type or not (r.basic or r.id in owned_reels):
			continue
		var away := false
		for other in rod_reels:
			if rod_reels[other] == r.id and not r.basic and other != equipped_rod and not other in with_you:
				away = true
		if not away:
			out.append(r.id)
	return out


## Puts a reel you own on the rod in hand. There's only one of each better reel, so if it
## was on another rod, that rod gets its basic one back.
func put_reel(id: StringName) -> void:
	var r := DB.reel(id)
	if r == null or rod() == null or r.reel_type != rod().rod_type:
		return
	if not r.basic:
		for other in rod_reels.keys():
			if other != equipped_rod and rod_reels[other] == id:
				rod_reels[other] = DB.basic_reel(r.reel_type).id
	rod_reels[equipped_rod] = id
	equipment_changed.emit()


func lure() -> LureData:
	return DB.lure(equipped_lure)


func lure_count(id: StringName) -> int:
	return int(tackle.get(id, 0))


func add_cash(n: int) -> void:
	cash += n
	cash_changed.emit(cash)


func spend(n: int) -> bool:
	if cash < n:
		return false
	cash -= n
	cash_changed.emit(cash)
	return true


func add_tackle(id: StringName, n: int) -> void:
	tackle[id] = lure_count(id) + n
	tackle_changed.emit()


## Uses up one of a lure or bait. Picks something else if it runs out.
## The line parted (snap, snag, cut, bite-off): the lure goes, and the leader with it.
func lose_rig(id: StringName) -> void:
	cut_line(BREAK_LOSS_M)
	rod_knot[equipped_rod] = 1.0   # (the new lure goes on with a fresh knot)
	consume(id)
	if leader_on():
		var lid := leader_id()
		gear[lid] = int(gear[lid]) - 1
		equipment_changed.emit()


func consume(id: StringName) -> void:
	tackle[id] = maxi(0, lure_count(id) - 1)
	if tackle[id] == 0:
		tackle.erase(id)
		if equipped_lure == id:
			var left := tackle.keys()
			if not left.is_empty():
				var spare := _spare_lure()
				equipped_lure = spare if spare != &"" else left[0]
				_untie_short(equipped_lure)
			equipment_changed.emit()
	_untie_short(id)
	tackle_changed.emit()


# ------------------------------------------------------------ each rod's own rig

func _rig_now() -> Dictionary:
	return {"lure": String(equipped_lure), "depth": bobber_depth_m, "leader": use_leader, "drag": drag}


## Which of your other rods have this tied on.
func rods_with(id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for r in rod_rigs:
		if rod_rigs[r].lure == String(id):
			out.append(r)
	return out


## How many of a lure or bait are tied on, on any rod.
func tied_count(id: StringName) -> int:
	return rods_with(id).size() + (1 if equipped_lure == id else 0)


## Something you carry that isn't tied on another rod ("" if it all is).
func _spare_lure() -> StringName:
	for id in tackle:
		if lure_count(id) > rods_with(id).size():
			return id
	return &""


## The last one of a lure can't be on two rods: the one in hand has it, and the others
## come up empty.
func _untie_short(id: StringName) -> void:
	for r in rods_with(id):
		if tied_count(id) <= lure_count(id):
			return
		rod_rigs[r].lure = ""


## Brings back a rod's rig as you pick it up. A rod with nothing tied on gets what the last
## rod had if there's another, or something else you have to spare.
func _take_up_rig(id: StringName) -> void:
	var rig: Dictionary = rod_rigs.get(id, {})
	rod_rigs.erase(id)
	use_leader = bool(rig.get("leader", use_leader))
	drag = float(rig.get("drag", drag))
	var tied := StringName(rig.get("lure", ""))
	if tied != &"" and lure_count(tied) > 0:
		equipped_lure = tied
		bobber_depth_m = float(rig.depth)
		return
	if lure_count(equipped_lure) <= rods_with(equipped_lure).size():
		var spare := _spare_lure()
		if spare != &"":
			equipped_lure = spare
	_untie_short(equipped_lure)
	var l := lure()
	if l and l.uses_bobber:
		bobber_depth_m = l.default_bobber_depth_m


func equip_lure(id: StringName) -> void:
	if lure_count(id) > 0:
		if id != equipped_lure:
			retie()   # changing lures means cutting the old one off and tying on again
			equipped_lure = id
			var l := DB.lure(id)
			if l and l.uses_bobber:
				bobber_depth_m = l.default_bobber_depth_m
			_untie_short(id)
		equipment_changed.emit()


func equip_rod(id: StringName) -> void:
	if id in rod_choices():
		equipped_rod = id
		equipment_changed.emit()


func buy_rod(id: StringName) -> bool:
	var r := DB.rod(id)
	if r == null or id in owned_rods or not spend(r.price):
		return false
	owned_rods.append(id)
	if not rod_lines.has(id):
		rod_lines[id] = &"mono_6"
	var basic := DB.basic_reel(r.rod_type)   # every rod comes with a basic reel
	if basic:
		if not basic.id in owned_reels:
			owned_reels.append(basic.id)
		rod_reels[id] = basic.id
	equipped_rod = id
	equipment_changed.emit()
	return true


## Buys a roll of line. A different line than the reel has goes straight on (the old
## line is stripped off and lost); the same line just adds the roll for respooling.
func spool_line(line_id: StringName) -> bool:
	var l := DB.line(line_id)
	if l == null or not spend(l.price):
		return false
	line_rolls[line_id] = float(line_rolls.get(line_id, 0.0)) + ROLL_M
	if rod_lines.get(equipped_rod, &"mono_6") != line_id:
		rod_lines[equipped_rod] = line_id
		var cap := line_capacity()
		line_rolls[line_id] = float(line_rolls[line_id]) - cap
		rod_spooled[equipped_rod] = cap
		rod_knot[equipped_rod] = 1.0
	equipment_changed.emit()
	return true


func set_drag(v: float) -> void:
	drag = clampf(v, 0.2, 1.3)
	equipment_changed.emit()


func fish_value(species: FishSpecies, weight: float) -> int:
	return maxi(1, int(round(species.price_per_lb * weight + 1.0)))


## Value of one kept fish: fish more than a day old sell for less unless you carry a cooler.
func creel_fish_value(c: Dictionary) -> int:
	var sp: FishSpecies = DB.species.get(StringName(c.species))
	if sp == null:
		return 0
	var v := fish_value(sp, float(c.weight))
	if not has_gear(&"cooler") and Camp.now_abs() - float(c.get("caught_at", Camp.now_abs())) > STALE_AFTER_MIN:
		v = maxi(1, int(round(v * STALE_MULT)))
	return v


func add_to_creel(c: Dictionary) -> bool:
	if creel.size() >= CREEL_LIMIT:
		return false
	if not c.has("caught_at"):
		c["caught_at"] = Camp.now_abs()
	creel.append(c)
	creel_changed.emit()
	return true


func creel_value() -> int:
	var total := Bounty.creel_extra()
	for c in creel:
		total += creel_fish_value(c)
	return total


func sell_creel() -> int:
	var v := creel_value()
	Bounty.on_sold()
	creel.clear()
	add_cash(v)
	creel_changed.emit()
	return v


func add_noise(pos: Vector2) -> void:
	if not _noise.is_empty() and Vector2(_noise[-1].pos).distance_to(pos) < 24.0 and _time - float(_noise[-1].t) < 1.0:
		return
	_noise.append({"pos": pos, "t": _time})


## 0..1 how recently a loud motor ran near this overworld point.
func noise_near(pos: Vector2, radius: float = 96.0) -> float:
	var best := 0.0
	for n in _noise:
		var d: float = Vector2(n.pos).distance_to(pos)
		if d < radius:
			var age: float = _time - float(n.t)
			best = maxf(best, (1.0 - d / radius) * (1.0 - age / 20.0))
	return clampf(best, 0.0, 1.0)


func save_game() -> void:
	# (the save has the story's rod in hand, even from Free Fish)
	var held := career_rod if free_fish else equipped_rod
	var rigs := rod_rigs.duplicate(true)
	rigs[equipped_rod] = _rig_now()
	var rig: Dictionary = rigs.get(held, _rig_now())
	for id in rigs.keys():
		if id == held or not id in owned_rods:
			rigs.erase(id)
	var data := {
		"version": 1,
		"cash": cash,
		"owned_rods": owned_rods.map(func(x): return String(x)),
		"rod_lines": _keys_to_str(rod_lines),
		"equipped_rod": String(held),
		"equipped_lure": rig.lure,
		"rod_rigs": _keys_to_str(rigs),
		"tackle": _keys_to_str(tackle),
		"bobber_depth_m": rig.depth,
		"drag": rig.drag,
		"creel": creel,
		"day": WorldClock.day,
		"minutes": WorldClock.minutes,
		"weather": String(WorldClock.weather),
		"log": FishLog.to_dict(),
		"owned_reels": owned_reels.map(func(x): return String(x)),
		"rod_reels": _keys_to_str(rod_reels),
		"gear": _keys_to_str(gear),
		"gear_wear": _keys_to_str(gear_wear),
		"use_leader": rig.leader,
		"worn": _keys_to_str(worn),
		"headlamp_on": headlamp_on,
		"rod_spooled": _keys_to_str(rod_spooled),
		"rod_knot": _keys_to_str(rod_knot),
		"line_rolls": _keys_to_str(line_rolls),
		"camp": Camp.to_dict(),
		"home": HomeBase.to_dict(),
		"junk_cleaned": junk_cleaned,
		"finds": finds,
		"story": Story.to_dict(),
		"maps": unlocked_maps.map(func(x): return String(x)),
		"story_map": String(story_map if free_fish else map_id),
		"rental": String(rental),
		"rental_day": rental_day,
		"bus_trips": bus_trips,
		"bounty_seed": bounty_seed,
		"bounty_sold": bounty_sold,
		"spot": _spot_now(),
	}
	if free_fish:
		data.camp["enabled"] = career_camp_enabled
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))


## Where the angler is right now, for the save (see saved_spot). Mid-travel (the map has
## changed but you're still on the old one) and in Free Fish it keeps the last one.
func _spot_now() -> Dictionary:
	if free_fish or arrive_at != "" or player_ref == null or not is_instance_valid(player_ref):
		return saved_spot
	var p = player_ref
	var d := {"map": String(map_id), "x": p.position.x, "y": p.position.y,
		"in_boat": bool(p.in_boat), "carry_canoe": p.carrying == "canoe", "rental": has_rental(), "inside": inside}
	var b = p.boat
	if b and is_instance_valid(b) and b.position.x > -1000.0:   # (off the map: the truck bed, or no boat today)
		d["boat"] = [b.position.x, b.position.y, b.heading, bool(b.ashore or b.carried), String(b.kind)]
	saved_spot = d
	return d


func load_game() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var txt := FileAccess.get_file_as_string(save_path)
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		return false
	cash = int(data.get("cash", START_CASH))
	owned_rods.clear()
	for r in data.get("owned_rods", ["medium_spinning"]):
		owned_rods.append(StringName(r))
	rod_lines = _keys_to_sn(data.get("rod_lines", {}), true)
	equipped_rod = StringName(data.get("equipped_rod", "medium_spinning"))
	if not equipped_rod in owned_rods:
		equipped_rod = owned_rods[0] if not owned_rods.is_empty() else &""
	career_rod = equipped_rod
	equipped_lure = StringName(data.get("equipped_lure", "nightcrawlers"))
	tackle = _keys_to_sn(data.get("tackle", {}), false)
	for k in tackle:
		tackle[k] = int(tackle[k])
	bobber_depth_m = float(data.get("bobber_depth_m", 1.5))
	drag = float(data.get("drag", 0.7))
	creel = data.get("creel", [])
	WorldClock.day = int(data.get("day", 1))
	WorldClock.minutes = float(data.get("minutes", 360.0))
	WorldClock.weather = StringName(data.get("weather", "overcast"))
	FishLog.from_dict(data.get("log", {}))
	owned_reels.clear()
	for r in data.get("owned_reels", ["basic_spinning"]):
		owned_reels.append(StringName(r))
	rod_reels = _keys_to_sn(data.get("rod_reels", {"medium_spinning": "basic_spinning"}), true)
	gear = _keys_to_sn(data.get("gear", {"tent": 1}), false)
	for k in gear:
		gear[k] = int(gear[k])
	gear_wear = _keys_to_sn(data.get("gear_wear", {}), false)
	use_leader = bool(data.get("use_leader", false))
	rod_rigs.clear()
	for k in data.get("rod_rigs", {}):
		var id := StringName(k)
		if id in owned_rods and id != equipped_rod:
			rod_rigs[id] = data.rod_rigs[k]
	worn.clear()
	for slot in data.get("worn", {}):
		var w := StringName(data.worn[slot])
		if has_gear(w) and Wear.slot_of(w) == slot:
			worn[slot] = w
	worn_changed.emit()
	headlamp_on = bool(data.get("headlamp_on", true))
	rod_spooled = _keys_to_sn(data.get("rod_spooled", {}), false)
	rod_knot = _keys_to_sn(data.get("rod_knot", {}), false)
	line_rolls = _keys_to_sn(data.get("line_rolls", {}), false)
	for d in [rod_spooled, rod_knot, line_rolls]:
		for k in d:
			d[k] = float(d[k])
	Camp.from_dict(data.get("camp", {}))
	HomeBase.from_dict(data.get("home", {}))
	junk_cleaned = Array(data.get("junk_cleaned", []))
	finds = Array(data.get("finds", []))
	unlocked_maps.clear()
	for m in data.get("maps", ["turner_pond"]):
		if not StringName(m) in unlocked_maps:
			unlocked_maps.append(StringName(m))
	story_map = StringName(data.get("story_map", "turner_pond"))
	rental = StringName(data.get("rental", ""))
	rental_day = int(data.get("rental_day", -1))
	bus_trips = int(data.get("bus_trips", 0))
	bounty_seed = int(data.get("bounty_seed", 0))
	bounty_sold = (data.get("bounty_sold", {}) as Dictionary).duplicate(true)
	saved_spot = (data.get("spot", {}) as Dictionary).duplicate(true)
	if data.has("story"):
		Story.from_dict(data.story)
	else:
		Story.adopt_old_save()   # (a save from before story mode)
	if free_fish and not equipped_rod in rod_choices():
		equipped_rod = rod_choices()[0]
	cash_changed.emit(cash)
	tackle_changed.emit()
	equipment_changed.emit()
	creel_changed.emit()
	return true


func clean_junk(id: String) -> void:
	if not junk_cleaned.has(id):
		junk_cleaned.append(id)


func new_game() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


## Back to a fresh start in memory: every script variable of these autoloads goes back
## to its starting value. (The save file being played stays the same one.)
func reset_progress() -> void:
	var playing := file
	for n in [self, Camp, HomeBase, FishLog, WorldClock, Story]:
		var fresh: Object = n.get_script().new()
		for p in n.get_script().get_script_property_list():
			if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v = fresh.get(p.name)
				n.set(p.name, v.duplicate(true) if (v is Array or v is Dictionary) else v)
		fresh.free()
	file = playing
	save_path = file_path(file, "save.json")


func _keys_to_str(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[String(k)] = String(d[k]) if d[k] is StringName else d[k]
	return out


func _keys_to_sn(d: Dictionary, values_too: bool) -> Dictionary:
	var out := {}
	for k in d:
		out[StringName(k)] = StringName(d[k]) if values_too else d[k]
	return out
