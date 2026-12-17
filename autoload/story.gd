extends Node
## Story mode ("I'm goin' fishin'"): the goals, rumors, tips and finds the journal keeps,
## the opening, and the story's own lines. Free Fish skips all of it.
##
## Booker writes every line with a voice. His lines are in LINES word for word; the
## rest are "[Booker: ...]" placeholders saying what the line has to do. Short labels
## (goal names, button words) are drafts he can change.
##
## Goals open and close as the player does things: main.gd and the shop call the on_*
## hooks, and poll() (twice a second) checks what can be seen in the world.

signal entry_added(tab: String, id: String)   # something new in the journal
signal changed

const TABS := ["Goals", "Rumors", "Tips", "Finds"]

## Booker's lines, word for word (plan doc, 2026-12-16).
const LINES := {
	"note": "Tomorrow. 9:00am. City Hall deeds. Plot #13426. This will cover it.",
	"paper": "The Default Times",
	"headlines": [
		"NORTH END NEIGHBORHOOD OUT IN CONTROVERSIAL DEAL",
		"DEMOLITION FOR SYNERGYCO DEAL NEARS COMPLETION",
		"LAWSUITS ABOUND FOR SYNERGY'S 'TECHNOLOGY CENTER'",
		"FORMER SYNERGY SITE PENDING SALE",
	],
	"clerk": "I mean...this doesn't seem right? But it's what it says on the paper. I don't get paid enough to care...",
	"dam": "I don't think that's supposed to be like that...",
	"bampy": "I think this is the biggest bass I'll ever catch. It's gotta be a state record. Why the hell is it named 'Bampy'?",
	"ending": "You still owe me $13.",
	"water": [
		["THE WATER IS...CLEARER?", "It still looks entirely like garbage."],
		["THE WATER IS CLEARER", "It no longer smells when you camp near the shore."],
		["THE WATER IS CLEARER", "No, it's not the tannins. It's still dirty as hell."],
		["THE WATER IS CLEARER!", "Is...is that blue? Oh, it's my sunglasses."],
		["THE WATER HAS CLEARED!", "Your own personal oasis."],
	],
}

## The shop's talk. All placeholders until Booker writes them.
const SHOP := {
	"keeper": "Shopkeeper",   # (speaker label)
	"you": "You",
	"first_hello": "[Booker: the shopkeeper's first hello to the new owner of the land]",
	"no_rod": "[Booker: he notices you've got no rod, and $7 won't buy one]",
	"gift": "[Booker: he digs out the old pink push-button rod that was his granddaughter's and hands it over]",
	"gift_after": "[Booker: a last word as you take it (keep it, she's grown, good luck)]",
	"hello": "[Booker: his everyday hello]",
	"shop_ask": "[Booker: you point out a bait shop makes no sense on land they cleared of everything]",
	"shop_reply": "[Booker: he brushes it off]",
	"water_ask": "[Booker: you ask what's wrong with the water]",
	"water_reply": "[Booker: he says the pond used to run, and points you at the dam on Old Fall River Rd]",
	"boat_ask": "[Booker: you ask if there's a boat around]",
	"boat_reply": "[Booker: he thinks he saw an old canoe back in the woods somewhere]",
	"bye": "[Booker: see you later]",
}

## Story spots: the first time you walk near one, a small italic thought.
const THOUGHTS := {
	"dam": "dam",   # -> LINES.dam
}

## Goals, in the order the journal lists them. Labels are drafts; bodies are Booker's.
const GOALS := {
	"bait_shop": {"label": "Visit Bruce's Baits", "body": "[Booker: journal note: you've got no rod, maybe the bait shop can help]"},
	"first_fish": {"label": "Catch a fish", "body": "[Booker: journal note: catch something, sell it or keep it]"},
	"camp": {"label": "Make camp", "body": "[Booker: journal note: find a spot for the tent and get a fire going]",
		"steps": [["tent", "Pitch the tent"], ["fire", "Light a fire"]]},
	"axe": {"label": "Find the axe", "body": "[Booker: journal note: you'll need an axe for firewood and the culvert]"},
	"ask_water": {"label": "Ask about the water", "body": "[Booker: journal note: the water's red-brown; ask at the shop]"},
	"dam": {"label": "Why is the dam dry?", "body": "[Booker: journal note: the shopkeeper says the pond used to run]",
		"steps": [["look", "Look at the dam"], ["tree", "Chop the fallen tree"], ["junk", "Haul out the junk"], ["log", "Pry out the wedged log"]]},
	"canoe": {"label": "Find the canoe", "body": "[Booker: journal note: the shopkeeper thinks he saw a canoe in the woods]"},
	"barrel": {"label": "Get rid of the barrel", "body": "[Booker: journal note: a rusted SynergyCo barrel leaking into the inlet]",
		"steps": [["dig", "Dig it out (shovel)"], ["wrap", "Contain it (spill kit)"], ["move", "Cart it to the bait shop lot"], ["pickup", "Hazmat pickup (every 7th day)"]]},
}
const GOAL_ORDER := ["bait_shop", "first_fish", "camp", "axe", "ask_water", "dam", "canoe", "barrel"]

const RUMORS := {
	"envelope": {"label": "Who sent the envelope?", "body": "[Booker: journal note: a blank envelope, a note and a $20 bill. Who?]"},
	"canoe": {"label": "A canoe in the woods?", "body": "[Booker: journal note: the shopkeeper's half-remembered canoe]"},
}

const TIPS := {}

const FINDS := {
	"note": {"label": "The envelope note", "body": LINES.note},
}

## Where the dam is (map tiles): the spillway on Old Fall River Rd.
const DAM_AT := Vector2(37.5, 220.5)
const THOUGHT_REACH := 6.0
## The jam packed into the spillway's intake: a fallen tree, junk, and the log wedged
## in the box that needs the pry bar. Map tiles.
const DAM_TREE := Vector2(36.2, 219.8)
const DAM_LOG := Vector2(37.5, 219.75)
const DAM_JUNK := [["dj0", "tire", Vector2(36.8, 220.1)], ["dj1", "cart", Vector2(38.5, 219.9)], ["dj2", "tire", Vector2(38.1, 219.5)], ["dj3", "scrap", Vector2(37.0, 219.4)]]
const DAM_REACH := 2.8   # (from the dam road: the jam sits in the water against the spillway)
## The old canoe, overturned in the woods at the end of the overgrown trail west of
## the Swimming Hole, and the barrel, half buried by the inlet riffle. Map tiles.
const CANOE_AT := Vector2(51.5, 202.5)
const BARREL_AT := Vector2(84.2, 4.6)
const BARREL_SEEN := 5.0
## Where the barrel waits for the hazmat pickup: the bait shop's dirt lot.
const PICKUP_AT := Vector2(71.0, 149.2)
const PICKUP_REACH := 3.0
const PICKUP_EVERY := 7   # days
## Water clearing: stage 3, 4, 5 come with this many treatments done.
const TREATMENT_STAGES := [2, 4, 6]

## Set false by tests so a fresh start doesn't play the opening.
var auto_intro: bool = not (OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script"))
## The shopkeeper talks before you shop (off in the older tests, which go straight to the wall).
var talks: bool = auto_intro

var intro_seen := false
var met_keeper := false
var goals := {}          # id -> {"state": "open"|"done", "steps": [step ids done], "day": n}
var rumors := {}         # id -> {"state": "heard"|"followed"|"confirmed"|"busted", "day": n}
var tips := {}           # id -> {"state": "heard"|"got"|"applied", "day": n}
var found := {}          # id -> {"day": n}
var thoughts_had: Array = []
var pinned := ""
var unread := false      # something new since the journal was last opened
var flags := {}          # "dam_tree", "dam_flowing", "barrel_found", "canoe_found", ...
var dam_junk_taken: Array = []
var treatments := 0      # mercury treatments applied (part 3)
## The canoe in story mode: on land (overturned) or in the water, where it was left.
var canoe_spot := Vector2.INF      # map px; INF: still where it was hidden
var canoe_heading := 0.0
var canoe_ashore := true
## The barrel: "buried", "dug", "wrapped", "carried", "down" (set down), "lot", "gone".
var barrel := "buried"
var barrel_spot := Vector2.INF     # map tiles, once moved

var _poll_t := 0.0
var player_tile := Vector2.INF   # set by main.gd each frame (map tiles)
var boat_ref: Node2D              # the canoe (main.gd), so a save knows where it was left


func active() -> bool:
	return not GameState.free_fish


## A new story: the note in the journal, the envelope mystery, and the first goal.
func begin() -> void:
	if not goals.is_empty():
		return
	add_find("note", false)
	hear_rumor("envelope", false)
	open_goal("bait_shop", false)
	unread = false


## An older save from before story mode: what's already done counts as done.
func adopt_old_save() -> void:
	intro_seen = true
	begin()
	flags["canoe_found"] = true   # (it was already at the dock)
	canoe_ashore = false
	if not GameState.owned_rods.is_empty():
		met_keeper = true
		finish_goal("bait_shop", false)
		open_goal("first_fish", false)
		open_goal("camp", false)


# ------------------------------------------------------------ goals

func goal_open(id: String) -> bool:
	return goals.has(id) and goals[id].state == "open"


func goal_done(id: String) -> bool:
	return goals.has(id) and goals[id].state == "done"


func open_goal(id: String, cue := true) -> void:
	if goals.has(id) or not GOALS.has(id):
		return
	goals[id] = {"state": "open", "steps": [], "day": WorldClock.day}
	_added("Goals", id, cue)


func tick_step(id: String, step: String) -> void:
	if not goal_open(id) or step in goals[id].steps:
		return
	goals[id].steps.append(step)
	var all := true
	for s in GOALS[id].get("steps", []):
		if not s[0] in goals[id].steps:
			all = false
	if all and GOALS[id].has("steps") and id != "dam":   # (the dam goal closes when the water runs)
		finish_goal(id)
	else:
		changed.emit()


func finish_goal(id: String, cue := true) -> void:
	if not goals.has(id):
		goals[id] = {"state": "open", "steps": [], "day": WorldClock.day}
	if goals[id].state == "done":
		return
	goals[id].state = "done"
	if pinned == id:
		pinned = ""
	if cue:
		Sfx.play("rod_bail_close_01", 0.4)
	_after_goal(id)
	changed.emit()


## What opens up when a goal is checked off.
func _after_goal(id: String) -> void:
	match id:
		"bait_shop":
			open_goal("first_fish")
			open_goal("camp")
		"camp":
			open_goal("axe")
		"first_fish":
			open_goal("ask_water")
		"ask_water":
			open_goal("dam")


## The goal shown as the current one: the pinned goal, or the oldest open one.
func current_goal() -> String:
	if pinned != "" and goal_open(pinned):
		return pinned
	for id in GOAL_ORDER:
		if goal_open(id):
			return id
	return ""


func goal_label(id: String) -> String:
	return String(GOALS[id].label) if GOALS.has(id) else ""


# ------------------------------------------------------------ flags and the water

func flag(id: String) -> bool:
	return bool(flags.get(id, false))


func set_flag(id: String) -> void:
	if not flag(id):
		flags[id] = true
		changed.emit()


## 0..5: how far the cleanup has come (Booker's five stages): the dam running, the
## barrel gone, then 2, 4 and 6 treatments.
func water_stage() -> int:
	var n := 0
	if flag("dam_flowing"):
		n += 1
	if barrel == "gone":
		n += 1
	for t in TREATMENT_STAGES:
		if treatments >= t:
			n += 1
	return n


## The bait shop fixes itself up as the pond comes back: 0 run down .. 3 kept nice.
func shop_level() -> int:
	if not active():
		return 2
	return [0, 1, 1, 2, 2, 3][clampi(water_stage(), 0, 5)]


# ------------------------------------------------------------ rumors, tips, finds

func hear_rumor(id: String, cue := true) -> void:
	if rumors.has(id) or not RUMORS.has(id):
		return
	rumors[id] = {"state": "heard", "day": WorldClock.day}
	_added("Rumors", id, cue)


func add_find(id: String, cue := true) -> void:
	if found.has(id) or not FINDS.has(id):
		return
	found[id] = {"day": WorldClock.day}
	_added("Finds", id, cue)


func _added(tab: String, id: String, cue: bool) -> void:
	if cue:
		unread = true
		entry_added.emit(tab, id)
	changed.emit()


## The journal's entries for one tab: [{id, label, body, state, steps}].
func entries(tab: String) -> Array:
	var out: Array = []
	match tab:
		"Goals":
			for id in GOAL_ORDER:
				if goals.has(id):
					var steps: Array = []
					for s in GOALS[id].get("steps", []):
						steps.append([s[1], s[0] in goals[id].steps])
					out.append({"id": id, "label": GOALS[id].label, "body": GOALS[id].body, "state": goals[id].state, "steps": steps})
		"Rumors":
			for id in RUMORS:
				if rumors.has(id):
					out.append({"id": id, "label": RUMORS[id].label, "body": RUMORS[id].body, "state": rumors[id].state, "steps": []})
		"Tips":
			for id in TIPS:
				if tips.has(id):
					out.append({"id": id, "label": TIPS[id].label, "body": TIPS[id].body, "state": tips[id].state, "steps": []})
		"Finds":
			for id in FINDS:
				if found.has(id):
					out.append({"id": id, "label": FINDS[id].label, "body": FINDS[id].body, "state": "found", "steps": []})
	return out


# ------------------------------------------------------------ hooks

## The shopkeeper hands over his granddaughter's old rod.
func on_rod_gift() -> void:
	met_keeper = true
	GameState.give_rod(GameState.START_ROD)
	finish_goal("bait_shop")


func on_catch() -> void:
	if active() and goal_open("first_fish"):
		finish_goal("first_fish")


func on_asked_water() -> void:
	if goal_open("ask_water"):
		finish_goal("ask_water")


func on_asked_boat() -> void:
	hear_rumor("canoe")
	open_goal("canoe")


func _found_canoe() -> void:
	if flag("canoe_found"):
		return
	set_flag("canoe_found")
	canoe_spot = CANOE_AT * LakeMap.TILE
	canoe_ashore = true
	if rumors.has("canoe"):
		rumors.canoe.state = "confirmed"
	finish_goal("canoe")
	_added("Goals", "canoe", true)


func _process(dt: float) -> void:
	_poll_t -= dt
	if _poll_t > 0.0:
		return
	_poll_t = 0.5
	poll()


## Checks what can be seen in the world: a tent up, a fire lit, the axe, the dam.
## Returns a thought to show ("" for none).
func poll() -> String:
	if not active() or goals.is_empty():
		return ""
	if goal_open("camp"):
		if Camp.has_camp():
			tick_step("camp", "tent")
		if HomeBase.fire_lit():
			tick_step("camp", "fire")
	if HomeBase.has_axe and not goal_done("axe"):
		finish_goal("axe")
	if not flag("canoe_found") and player_tile != Vector2.INF and player_tile.distance_to(CANOE_AT) < 2.5:
		_found_canoe()
	if barrel == "buried" and not flag("barrel_found") and player_tile != Vector2.INF and player_tile.distance_to(BARREL_AT) < BARREL_SEEN:
		set_flag("barrel_found")
		open_goal("barrel")
	_pickup_day()
	if player_tile != Vector2.INF and player_tile.distance_to(DAM_AT) < THOUGHT_REACH:
		if goal_open("dam"):
			tick_step("dam", "look")
		if not "dam" in thoughts_had:
			thoughts_had.append("dam")
			return LINES.dam
	return ""


# ------------------------------------------------------------ the dam and the barrel

## The nearest story thing to do at a point (tiles), for the Square prompt, as
## HomeBase.nearest: {kind, id, label, pos} or {}.
func nearest(at: Vector2) -> Dictionary:
	if not active():
		return {}
	var best := {"d": INF}   # (filled in place: a lambda can't reassign the locals it sees)
	var consider := func(kind: String, id: String, label: String, pos: Vector2, reach: float) -> void:
		var d := at.distance_to(pos)
		if d <= reach and d < float(best.d):
			best.merge({"d": d, "kind": kind, "id": id, "label": label, "pos": pos}, true)
	if not flag("dam_flowing"):
		for j in DAM_JUNK:
			if not j[0] in dam_junk_taken:
				consider.call("dam_junk", j[0], "Pick up", j[2], DAM_REACH)
		if not flag("dam_tree") and HomeBase.has_axe:
			consider.call("dam_tree", "", "Chop tree", DAM_TREE, DAM_REACH)
		consider.call("dam_log", "", "Pry log" if GameState.has_gear(&"pry_bar") else "Wedged log", DAM_LOG, DAM_REACH)
	match barrel:
		"buried":
			if flag("barrel_found"):
				consider.call("barrel_dig", "", "Dig out" if GameState.has_gear(&"shovel") else "Buried barrel", BARREL_AT, 1.6)
		"dug":
			consider.call("barrel_wrap", "", "Contain" if GameState.has_gear(&"spill_kit") else "Leaking barrel", BARREL_AT, 1.6)
		"wrapped", "down":
			consider.call("barrel_load", "", "Load cart" if GameState.has_gear(&"hand_cart") else "Too heavy", barrel_pos(), 1.6)
	if not best.has("kind"):
		return {}
	best.erase("d")
	return best


func barrel_pos() -> Vector2:
	return barrel_spot if barrel_spot != Vector2.INF else BARREL_AT


## Is the dam jam's last piece ready to come out? (the tree and the junk first)
func dam_ready() -> bool:
	return flag("dam_tree") and dam_junk_taken.size() >= DAM_JUNK.size()


## Does it. Returns a short line for the HUD.
func act(t: Dictionary) -> String:
	match String(t.kind):
		"dam_junk":
			if HomeBase.haul.size() >= HomeBase.haul_max():
				return "Haul full"
			var kind := "junk"
			for j in DAM_JUNK:
				if j[0] == t.id:
					kind = j[1]
			HomeBase.haul.append({"id": String(t.id), "kind": kind})
			dam_junk_taken.append(String(t.id))
			Camp.acted.emit("pickup")
			HomeBase.changed.emit()
			if dam_junk_taken.size() >= DAM_JUNK.size():
				tick_step("dam", "junk")
			changed.emit()
			return "Junk %d/%d" % [HomeBase.haul.size(), HomeBase.haul_max()]
		"dam_tree":
			set_flag("dam_tree")
			HomeBase._drop("log", DAM_TREE + Vector2(-1.2, -0.6))
			HomeBase._drop("log", DAM_TREE + Vector2(-0.8, -1.0))
			HomeBase.add("sticks", 3)
			WorldClock.advance(HomeBase.CHOP_MIN)
			Camp.drain(6.0)
			HomeBase.world_changed.emit()
			tick_step("dam", "tree")
			return "Tree cut"
		"dam_log":
			if not GameState.has_gear(&"pry_bar"):
				return "Need a pry bar"
			if not dam_ready():
				return "Clear the rest first"
			set_flag("dam_flowing")
			HomeBase._drop("log", DAM_LOG + Vector2(1.0, -0.8))
			WorldClock.advance(60.0)
			Camp.drain(10.0)
			HomeBase.world_changed.emit()
			HomeBase.water_changed.emit()
			tick_step("dam", "log")
			finish_goal("dam")
			return "The water's moving"
		"barrel_dig":
			if not GameState.has_gear(&"shovel"):
				return "Need a shovel"
			barrel = "dug"
			WorldClock.advance(45.0)
			Camp.drain(8.0)
			tick_step("barrel", "dig")
			changed.emit()
			return "Dug out"
		"barrel_wrap":
			if not GameState.has_gear(&"spill_kit"):
				return "Need a spill kit"
			barrel = "wrapped"
			tick_step("barrel", "wrap")
			changed.emit()
			return "Contained"
		"barrel_load":
			if not GameState.has_gear(&"hand_cart"):
				return "Need a hand cart"
			barrel = "carried"
			changed.emit()
			return "On the cart"
	return ""


## Setting the cart down (Square while carrying): at the bait shop lot it waits for the
## hazmat pickup.
func set_barrel_down(at: Vector2) -> String:
	if barrel != "carried":
		return ""
	barrel_spot = at
	if at.distance_to(PICKUP_AT) <= PICKUP_REACH:
		barrel = "lot"
		tick_step("barrel", "move")
		changed.emit()
		return "Left for pickup"
	barrel = "down"
	changed.emit()
	return "Set down"


func days_to_pickup() -> int:
	return (PICKUP_EVERY - WorldClock.day % PICKUP_EVERY) % PICKUP_EVERY


func _pickup_day() -> void:
	if barrel == "lot" and WorldClock.day % PICKUP_EVERY == 0 and WorldClock.minutes >= 8.0 * 60.0:
		barrel = "gone"
		tick_step("barrel", "pickup")
		finish_goal("barrel")
		HomeBase.water_changed.emit()
		changed.emit()


# ------------------------------------------------------------ save

func to_dict() -> Dictionary:
	if boat_ref and is_instance_valid(boat_ref) and active():
		canoe_spot = boat_ref.position
		canoe_heading = boat_ref.heading
		canoe_ashore = boat_ref.ashore or boat_ref.carried
	return {"intro_seen": intro_seen, "met_keeper": met_keeper, "goals": goals.duplicate(true),
		"rumors": rumors.duplicate(true), "tips": tips.duplicate(true), "found": found.duplicate(true),
		"thoughts": thoughts_had.duplicate(), "pinned": pinned, "unread": unread,
		"flags": flags.duplicate(), "dam_junk": dam_junk_taken.duplicate(), "treatments": treatments,
		"canoe": [canoe_spot.x, canoe_spot.y, canoe_heading, canoe_ashore] if canoe_spot != Vector2.INF else [],
		"barrel": barrel, "barrel_spot": [barrel_spot.x, barrel_spot.y] if barrel_spot != Vector2.INF else []}


func from_dict(d: Dictionary) -> void:
	intro_seen = bool(d.get("intro_seen", true))
	met_keeper = bool(d.get("met_keeper", false))
	goals = (d.get("goals", {}) as Dictionary).duplicate(true)
	for id in goals:
		goals[id].steps = Array(goals[id].get("steps", []))
	rumors = (d.get("rumors", {}) as Dictionary).duplicate(true)
	tips = (d.get("tips", {}) as Dictionary).duplicate(true)
	found = (d.get("found", {}) as Dictionary).duplicate(true)
	thoughts_had = Array(d.get("thoughts", []))
	pinned = String(d.get("pinned", ""))
	unread = bool(d.get("unread", false))
	flags = (d.get("flags", {}) as Dictionary).duplicate()
	dam_junk_taken = Array(d.get("dam_junk", []))
	treatments = int(d.get("treatments", 0))
	var c: Array = d.get("canoe", [])
	canoe_spot = Vector2(float(c[0]), float(c[1])) if c.size() >= 4 else Vector2.INF
	canoe_heading = float(c[2]) if c.size() >= 4 else 0.0
	canoe_ashore = bool(c[3]) if c.size() >= 4 else true
	barrel = String(d.get("barrel", "buried"))
	var bs: Array = d.get("barrel_spot", [])
	barrel_spot = Vector2(float(bs[0]), float(bs[1])) if bs.size() == 2 else Vector2.INF
	changed.emit()
