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
signal map_hint(pos: Vector2, label: String)
signal thought(text: String)   # a thought to show now (main.gd puts it on the HUD)   # pencil a rough mark on the paper map (tiles)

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
	"first_hello": "Hey there. Been wonderin' when you'd show up. Nice to meet the new owner of Turner Pond. Name's Bruce.",
	"no_rod": "Coming out here with no rod? Unbelievable. You got any money? No? $7 isn't gonna cut it, pal.",
	"gift": "You know wait, wait a minute. I think I've got...yeah. Here, you can take this on. It was my granddaughter's.",
	"gift_after": "Don't worry, she's grown. You can keep it. Good luck out there.",
	"hello": "Hey there, how ya doin'?",
	"shop_ask": "So Bruce, What's the deal with this place? Didn't they clear out everything around here? How are you still running a bait shop on land I just bought?",
	"shop_reply": "I mean I could close up shop, if you like. Take it up with the turtle...",
	"water_ask": "Hey Bruce, why is the water so...uh...gross?",
	"water_reply": "Well, it's filled with mercury. And industrial runoff. And garbage. Years ago, the water used to run. Now the dam doesn't even flow anymore.",
	"boat_ask": "Bruce, any chance you've seen a boat around here anywhere?",
	"boat_reply": "I think I remember some kids dumped a canoe down back behind the swimmin' hole. Near the path to the point. Might smell a bit like coyote piss...",
	"bye": "Take it easy!",
	# Bampy, one story per rung of the ladder (the plan's "what the player learns")
	"bampy_ask": "Any news?",
	"bampy1": "[Booker: rumor 1, the old bass: there's a huge old largemouth everybody's tried for, and he has a name]",
	"bampy2": "[Booker: rumor 2, not the pond: he's in the old pit (the Swimming Hole), not the main pond]",
	"bampy3": "You found that old jeep in the woods? You know, there's another one around somewhere. Went through the ice back in the day. Probably still down there.",
	"bampy4": "[Booker: rumor 4, his hours: the photo on the wall; when he feeds (time of day, weather, season)]",
	"bampy5": "[Booker: rumor 5, his dinner: what he eats, pointing at live shiners / big baitfish lures]",
	"bampy6": "[Booker: rumor 6, snapped lines: he's broken off everyone; Bruce now stocks heavier line]",
	"proof_show": "[Booker: you show Bruce the proof the turtle was a hoax]",
	"proof_reply": "[Booker: Bruce's reaction (he knows more than he lets on)]",
	"sell_finds": "[Booker: Bruce looks over the old plates and bottles and pays you a little]",
	"bampy_none": "[Booker: nothing new to tell you today]",
	"bampy_after": "[Booker: Bruce sees you've caught Bampy]",
	# the trashed jon boat (Booker's lines, verbatim) -> the 'Gwam unlocks
	"jon_choice": "Ask about the trashed jon boat",
	"jon_ask": "I saw an old jon boat out there in the woods. Looked pretty ripped up.",
	"jon_reply": "*laughing* \"Oh yeah, that old thing. My nephews used to play with it in the woods, they called it the 'U.S.S. Boat.' We used to take it to The 'Gwam when I was a kid...\"",
	"unlocked": "Spot Unlocked:",
	# the old truck in the woods (truck goal): all placeholders
	"truck_choice": "Ask about a truck",
	"truck_ask": "[Booker: you ask Bruce if there's any way to get around besides the bus]",
	"truck_reply": "[Booker: Bruce remembers an old truck dumped out in the woods off the old dirt road (he marks your map)]",
	"truck_reply_seen": "[Booker: Bruce hears you already found the old truck in the woods]",
	"joe_choice": "Ask Joe to fix the truck",
	"joe_ask": "[Booker: you've got the parts; can his mechanic friend Joe look at the truck?]",
	"joe_reply": "[Booker: Bruce calls Joe; he'll tow it in and have it running by tomorrow, for a price]",
	"joe_broke": "[Booker: Bruce says Joe doesn't work for free, come back with the money]",
	"joe_waiting": "[Booker: Bruce says Joe's still working on the truck, come back tomorrow]",
}

## The boatyard at the 'Gwam (rentals, bait, a place to sell). Placeholders.
const YARD := {
	"keeper": "Boatyard",   # (speaker label)
	"hello": "[Booker: the boatyard guy says hello]",
	"rent_jon": "[Booker: he hands over the jon boat for the day ($18)]",
	"rent_canoe": "[Booker: he hands over a canoe for the day ($10)]",
	"rented": "[Booker: you've already got a boat out today]",
	"broke": "[Booker: you can't afford the rental]",
	"bye": "[Booker: the boatyard guy says goodbye]",
}
const RENT_PRICE := {&"jon": 18, &"canoe": 10}

## Story spots: the first time you walk near one, a small italic thought.
const THOUGHTS := {
	"dam": "dam",   # -> LINES.dam
}

## Goals, in the order the journal lists them. Labels are drafts; bodies are Booker's.
const GOALS := {
	"bait_shop": {"label": "Visit Bruce's Baits", "body": "You can't fish without a rod! No, you can't make one out of sticks, this isn't that kind of game. Mostly. Gotta find the BAIT SHOP."},
	"first_fish": {"label": "Catch a fish", "body": "Got one. Could probably sell this back to Bruce. Or keep it. Fish from here probably won't be too filling just yet..."},
	"camp": {"label": "Make camp", "body": "Need to find a place to get settled. I'll look for somewhere nice.",
		"steps": [["tent", "Pitch the tent"], ["fire", "Light a fire"]]},
	"axe": {"label": "Find the axe", "body": "Getting sick of making a fire out of piles of sticks. I wonder if there's an axe out here somewhere?"},
	"ask_water": {"label": "Ask about the water", "body": "I don't think I've ever seen a lake this...red before. I should ask why this place is so disgusting."},
	"dam": {"label": "Why is the dam dry?", "body": "Bruce says the pond used to have moving water. I wonder what happened to the dam?",
		"steps": [["look", "Look at the dam"], ["tree", "Chop the fallen tree"], ["junk", "Haul out the junk"], ["log", "Pry out the wedged log"]]},
	"canoe": {"label": "Find the canoe", "body": "Apparently there is a canoe somewhere just south of the \"Swimming Hole\", whatever that is. Hopefully he's wrong about the coyote piss..."},
	"truck": {"label": "Fix up the old truck", "body": "[Booker: journal note: sick of the bus; maybe there's another way to get around]",
		"steps": [["find", "Find the truck"], ["parts", "Gather the parts"], ["joe", "Have Joe fix it"]]},
	"gwam": {"label": "Get to the 'Gwam", "body": "[Booker: journal note: Bruce used to take the jon boat to the 'Gwam; there's a bus stop at the corner of Shawmut and New Plainville]",
		"steps": [["bus", "Take the bus"], ["fish", "Catch a fish at the 'Gwam"]]},
	"hoax": {"label": "Was it a hoax?", "body": "[Booker: journal note: the research sign says they found the rare turtle here]",
		"steps": [["sign", "Read the research sign"], ["proof", "Find where it was staged"], ["bruce", "Show Bruce"]]},
	"barrel": {"label": "Get rid of the barrel", "body": "There's a pretty big barrel leaking...something up on the northeast part of the pond. Probably Synergy...",
		"steps": [["dig", "Dig it out (shovel)"], ["wrap", "Contain it (spill kit)"], ["move", "Cart it to the bait shop lot"], ["pickup", "Hazmat pickup (every 7th day)"]]},
}
const GOAL_ORDER := ["bait_shop", "first_fish", "camp", "axe", "ask_water", "dam", "canoe", "barrel", "hoax", "gwam", "truck"]

const RUMORS := {
	"envelope": {"label": "Who sent the envelope?", "body": "Someone sent me 20 bucks and a note, and now I own a pond. What the hell?"},
	"canoe": {"label": "A canoe in the woods?", "body": "[Booker: journal note: the shopkeeper's half-remembered canoe]"},
	"bampy1": {"label": "The old bass", "body": "[Booker: journal shorthand: a huge old largemouth with a name]"},
	"bampy2": {"label": "Not the pond", "body": "[Booker: journal shorthand: he's in the old pit, the Swimming Hole]"},
	"bampy3": {"label": "The Jeep", "body": "[Booker: journal shorthand: a Jeep through the ice, still down there]"},
	"bampy4": {"label": "His hours", "body": "[Booker: journal shorthand: when he feeds]"},
	"bampy5": {"label": "His dinner", "body": "[Booker: journal shorthand: what he eats]"},
	"bampy6": {"label": "Snapped lines", "body": "[Booker: journal shorthand: he breaks everyone off; heavier line at the shop]"},
}
const BAMPY_RUNGS := ["bampy1", "bampy2", "bampy3", "bampy4", "bampy5", "bampy6"]

const TIPS := {}

const FINDS := {
	"note": {"label": "The envelope note", "body": LINES.note},
	"jeep": {"label": "A rusted Jeep", "body": "[Booker: journal note: an old Jeep rusting in the woods]"},
	"bampy": {"label": "Bampy", "body": LINES.bampy},
	"eviction": {"label": "Eviction notice", "body": "[Booker: what the faded eviction notice says]"},
	"photos": {"label": "Old photos", "body": "[Booker: journal note: old photos of the people who lived here, found at your old foundation]"},
	"antique_lure": {"label": "Antique lure", "body": "[Booker: journal note: an old wooden lure from a cellar hole]"},
	"papers": {"label": "Filing box papers", "body": "[Booker: what the papers in the field office filing box show about the deal]"},
	"hoax_proof": {"label": "Hoax proof", "body": "[Booker: what you found at the hideout that proves the turtle was planted]"},
}

## Things to look at, search or pick up around the pond (map tiles). kind: "read",
## "search" or "pickup"; find: what goes in the Finds tab; sell: an old plate or bottle
## for Bruce; once: gone after you take it.
const LOOKS := {
	"eviction0": {"pos": Vector2(81.6, 150.6), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction1": {"pos": Vector2(92.4, 161.2), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction2": {"pos": Vector2(135.8, 166.3), "kind": "read", "find": "eviction", "think": "eviction"},
	"eviction3": {"pos": Vector2(77.4, 146.8), "kind": "read", "find": "eviction", "think": "eviction"},
	"mailbox_home": {"pos": Vector2(82.4, 152.6), "kind": "read", "think": "mailbox_home"},
	"mailbox_2": {"pos": Vector2(90.4, 162.6), "kind": "read", "think": "mailbox_2"},
	"photos": {"pos": Vector2(78.2, 152.2), "kind": "search", "find": "photos", "once": true},
	"antique_lure": {"pos": Vector2(90.9, 165.0), "kind": "search", "find": "antique_lure", "once": true},
	"filing_box": {"pos": Vector2(132.5, 168.3), "kind": "search", "find": "papers", "once": true},
	"research_sign": {"pos": Vector2(153.4, 81.2), "kind": "read", "think": "research_sign"},
	"hoax_proof": {"pos": Vector2(163.9, 97.7), "kind": "search", "find": "hoax_proof", "once": true},
	"plate0": {"pos": Vector2(132.9, 166.6), "kind": "pickup", "sell": "plate", "once": true},
	"plate1": {"pos": Vector2(79.8, 150.6), "kind": "pickup", "sell": "plate", "once": true},
	"plate2": {"pos": Vector2(164.6, 96.6), "kind": "pickup", "sell": "plate", "once": true},
	"bottle0": {"pos": Vector2(83.4, 163.6), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle1": {"pos": Vector2(91.6, 165.8), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle2": {"pos": Vector2(130.6, 168.4), "kind": "pickup", "sell": "bottle", "once": true},
	"bottle3": {"pos": Vector2(96.9, 121.3), "kind": "pickup", "sell": "bottle", "once": true},
	"jon_boat": {"pos": Vector2(101.5, 178.5), "kind": "inspect", "think": "jon_boat", "flag": "saw_jon_boat"},
}
const LOOK_REACH := 1.3
const LOOK_LABELS := {"read": "Read", "search": "Search", "pickup": "Pick up", "inspect": "Look"}
const LOOK_REACH_OF := {"jon_boat": 1.8}
## The Turner bus stop, for the map pin when the 'Gwam opens up (map tiles).
const BUS_STOP_AT := Vector2(113.2, 182.4)
const SELL_PRICE := {"plate": 4, "bottle": 2}   # what Bruce pays for old finds
## The first time you walk up to one of these, a thought (THOUGHT_TEXT): [where, reach].
const PLACES := {
	"home": [Vector2(79.0, 151.6), 3.0],
	"trailer": [Vector2(131.6, 167.4), 4.0],
	"wetland": [Vector2(86.0, 168.5), 3.5],
	"rookery": [Vector2(96.4, 121.8), 3.5],
	"boardwalk": [Vector2(125.5, 54.5), 3.5],
	"hideout": [Vector2(163.6, 97.2), 3.0],
}

## Story thoughts with no line from Booker yet.
const THOUGHT_TEXT := {
	"eviction": "[Booker: thought reading a faded eviction notice]",
	"mailbox_home": "[Booker: thought at your family's old mailbox post]",
	"mailbox_2": "[Booker: thought at a neighbor's mailbox post]",
	"research_sign": "[Booker: what the research sign says, and your thought about it]",
	"photos": "[Booker: thought finding old photos at your old foundation]",
	"antique_lure": "[Booker: thought finding an antique lure in a cellar hole]",
	"papers": "[Booker: thought reading the filing box papers]",
	"hoax_proof": "[Booker: thought finding the hoax proof]",
	"home": "[Booker: thought arriving at the foundation of your old home]",
	"trailer": "[Booker: thought finding the SynergyCo field office trailer]",
	"wetland": "[Booker: thought at the little wetland pond]",
	"rookery": "[Booker: thought landing on the twin islands, herons overhead]",
	"boardwalk": "[Booker: thought finding the old boardwalk]",
	"hideout": "[Booker: thought finding the hidden camp in the swamp]",
	"plane": "[Booker: thought the first time a small plane flies over]",
	"turner_fish": "Ugh...fish from mercury lake...",
	"jon_boat": "[Booker: thought finding the trashed jon boat in the woods]",
	"bus_tired": "[Booker: thought after a few bus rides: you don't want to take the bus forever]",
	"truck": "[Booker: thought finding the old truck rusting in the woods (it's missing a few things)]",
	"truck_parts": "[Booker: thought once you've found every part for the truck]",
	"truck_ready": "[Booker: thought seeing the truck running again, parked at the bait shop lot]",
}

## Bampy's ladder (map tiles): the rusted Jeep in the woods, and the deep end of the
## Swimming Hole where the other Jeep sank (and where he lives).
## The old truck (Booker's truck loop, 2026-12-19): it sits in the woods off the old dirt
## road; after a few bus rides you'd rather not ride forever (TRUCK_AFTER_TRIPS); Bruce
## remembers it; you find its parts around the pond, pay for his mechanic friend Joe, and
## next morning it's in the bait shop lot. Optional. It drives you between lakes and
## carries the canoe in the bed (main.gd, TruckMenu). Map tiles.
const TRUCK_WRECK_AT := Vector2(36.5, 110.6)
const TRUCK_HINT := Vector2(35.0, 112.0)   # Bruce's rough idea of where it is
const TRUCK_REACH := 2.0
const TRUCK_AFTER_TRIPS := 4               # bus rides (each way counts) before you've had enough
const JOE_PRICE := 60
const JOE_READY_MIN := 8.0 * 60.0          # the morning after you pay
## The parts it's missing: [label, where]. Short labels; they only show once you've seen the truck.
const TRUCK_PARTS := {
	"battery": ["Battery", Vector2(130.6, 166.0)],      # by the SynergyCo field trailer
	"tire": ["Spare tire", Vector2(71.0, 165.2)],       # in the junk by the jeep in the woods
	"gas_can": ["Gas can", Vector2(138.6, 38.6)],       # out on the deer point, NE
	"plugs": ["Spark plugs", Vector2(124.2, 53.4)],     # where the old boardwalk starts, NE bog
}
const PART_REACH := 1.3
## Too heavy to carry (Booker, 2026-12-19): these go on the hand cart and get wheeled to
## the truck (Square sets the cart down; by the truck, the part goes in).
const TRUCK_HEAVY := ["battery", "tire"]
const DELIVER_REACH := 2.6
## Where the truck parks on each lake: [tile, yaw]. Turner: the bait shop lot's first
## spot (the barrel's pickup is the middle one); the 'Gwam: the yard by the ramp.
const TRUCK_PARK := {
	&"turner_pond": [Vector2(67.8, 149.9), -PI / 2.0],
	&"agawam_mill_pond": [Vector2(21.5, 223.4), PI],
}
const JEEP_AT := Vector2(72.4, 163.7)
const JEEP_SEEN := 3.0
const SWIM_HOLE := Vector2(60.5, 181.0)
const BAMPY_HOME := Vector2(61.0, 182.5)
const INLET_FROGS := Vector2(84.0, 4.0)   # where the frogs come back once the barrel's gone
const BIG_SNAP_LB := 3.0   # losing a fish this big to the line counts for rumor 6
const LARGEMOUTH_FOR_2 := 5
## Summer fish are sluggish in a pond with no flow (no oxygen) until the dam runs.
const STILL_SUMMER := 0.7
const FLOWING_SUMMER := 1.1
## Until the water's treated, a Turner fish only half fills you.
const TURNER_FILL := 0.5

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
const CANOE_HINT := Vector2(50.0, 201.0)   # Bruce's rough idea of where it is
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
var largemouth := 0                # largemouth caught in story mode (rumor 2)
var trophies := {}                 # "bampy" -> "real" (kept and mounted) | "replica" (released)
var taken: Array = []              # LOOKS ids picked up or searched (once)
var old_finds := {}                # "plate"/"bottle" -> how many you're carrying to sell
var truck := "wreck"               # "wreck" (in the woods) | "towed" (Joe has it) | "ready"
var truck_parts: Array = []        # TRUCK_PARTS ids picked up
var truck_ready_day := -1          # the day Joe's done (from JOE_READY_MIN)
var truck_at: StringName = &""     # the lake the truck is parked at, once it runs
var canoe_in_bed := false          # the canoe strapped in the truck bed (it goes where the truck goes)
var cart_part := ""                # a heavy truck part on the hand cart, being wheeled ("" none)
var part_spots := {}               # heavy part id -> Vector2 tiles, where it was set down off the cart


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


func on_catch(species_id := "", legend := "", released := false) -> void:
	if not active():
		return
	if goal_open("first_fish"):
		finish_goal("first_fish")
	if GameState.map_id == &"agawam_mill_pond":
		tick_step("gwam", "fish")
	if species_id == "largemouth" and legend == "":
		largemouth += 1
		changed.emit()


## Sold fish at the shop (rumor 1 is ready the first time).
func on_sold_fish() -> void:
	set_flag("sold_fish")


## Live bait bought, or baitfish trapped (rumor 5).
func on_live_bait() -> void:
	set_flag("live_bait")


## A fish broke the line (rumor 6 if it was a big one).
func on_snap(weight_lb: float) -> void:
	if weight_lb >= BIG_SNAP_LB:
		set_flag("big_snap")


## Bampy landed: keep him (a real mount) or let him go (a replica mount).
func on_bampy(kept: bool) -> void:
	trophies["bampy"] = "real" if kept else "replica"
	set_flag("bampy_caught")
	if kept:
		set_flag("bampy_kept")
	add_find("bampy")
	for r in BAMPY_RUNGS:
		if rumors.has(r):
			rumors[r].state = "confirmed"
	changed.emit()


## A thought the first time something happens (THOUGHT_TEXT).
func think_once(id: String) -> void:
	if not active() or id in thoughts_had:
		return
	thoughts_had.append(id)
	thought.emit(String(THOUGHT_TEXT.get(id, id)))


# ------------------------------------------------------------ Bampy's ladder

## The next rung Bruce can tell you about ("" if nothing's new): each one needs the one
## before it, and something you did.
func bampy_next() -> String:
	if not active() or flag("bampy_caught"):
		return ""
	for i in BAMPY_RUNGS.size():
		var r: String = BAMPY_RUNGS[i]
		if rumors.has(r):
			continue
		var ready := false
		match r:
			"bampy1": ready = flag("sold_fish")
			"bampy2": ready = largemouth >= LARGEMOUTH_FOR_2
			"bampy3": ready = found.has("jeep")
			"bampy4": ready = rumors.has("bampy3") and WorldClock.day > int(rumors.bampy3.day)   # (the photo, a day later)
			"bampy5": ready = flag("live_bait")
			"bampy6": ready = flag("big_snap")
		return r if ready else ""
	return ""


## Bruce tells the next rung: the rumor goes in the journal, with a pencil mark where
## it fits, and the last one puts heavier line on his shelf.
func tell_bampy(r: String) -> void:
	hear_rumor(r)
	match r:
		"bampy2":
			map_hint.emit(SWIM_HOLE, "Old pit")
		"bampy3":
			map_hint.emit(BAMPY_HOME, "?")
		"bampy6":
			set_flag("heavy_line")


## Can Bampy bite yet? Only once the dam runs and you've heard about the Jeep, so a lucky
## early hookup doesn't skip the story. (Always outside story mode.)
func bampy_can_bite() -> bool:
	if not active():
		return true
	return flag("dam_flowing") and rumors.has("bampy3") and not flag("bampy_kept")


# ------------------------------------------------------------ the cleanup paying off

## Fish activity: in summer a pond with no flow is short of oxygen until the dam runs.
func activity_mult() -> float:
	if not active() or WorldClock.season != 1:
		return 1.0
	return FLOWING_SUMMER if flag("dam_flowing") else STILL_SUMMER


## How much a cooked Turner fish fills you: half until the water's been treated.
func fish_fill_mult() -> float:
	if not active() or water_stage() >= 5:
		return 1.0
	return TURNER_FILL


## The inlet riffle fills minnow traps faster, but not while the barrel's leaking there.
func riffle_ok() -> bool:
	return not active() or barrel == "gone"


func on_asked_water() -> void:
	if goal_open("ask_water"):
		finish_goal("ask_water")


## Can you ask Bruce about the jon boat? (seen it, sold him fish once, not asked yet)
func jon_boat_ready() -> bool:
	return flag("saw_jon_boat") and flag("sold_fish") and not flag("gwam_unlocked")


## Bruce's story about the U.S.S. Boat: the 'Gwam opens up, and the bus stop goes on the map.
func on_asked_jon_boat() -> void:
	set_flag("gwam_unlocked")
	if not &"agawam_mill_pond" in GameState.unlocked_maps:
		GameState.unlocked_maps.append(&"agawam_mill_pond")
	open_goal("gwam")
	map_hint.emit(BUS_STOP_AT, "Bus stop")


## Off the bus at another lake (the journal's 'Gwam goal).
func on_arrived(map_id: StringName) -> void:
	if map_id == &"agawam_mill_pond":
		tick_step("gwam", "bus")
	if GameState.bus_trips >= TRUCK_AFTER_TRIPS and truck == "wreck" and not goals.has("truck"):
		open_goal("truck")
		think_once("bus_tired")


# ------------------------------------------------------------ the truck

## Bruce can be asked about a truck once you're tired of the bus (or you've seen it).
func truck_ask_ready() -> bool:
	return (goals.has("truck") or flag("saw_truck")) and truck == "wreck" and not flag("truck_asked")


func on_asked_truck() -> void:
	set_flag("truck_asked")
	open_goal("truck")
	if not flag("saw_truck"):
		map_hint.emit(TRUCK_HINT, "Truck?")


## Where a truck part lies now (moved if you set it down off the cart somewhere).
func part_pos(id: String) -> Vector2:
	return part_spots.get(id, TRUCK_PARTS[id][1])


## Is the hand cart free? (not under the barrel, a part, or a load of logs)
func cart_free() -> bool:
	return barrel != "carried" and cart_part == "" and HomeBase.cart_logs() <= 0


func has_all_parts() -> bool:
	return truck_parts.size() >= TRUCK_PARTS.size()


## Can Joe be asked? (every part found, the truck still in the woods)
func joe_ready() -> bool:
	return flag("saw_truck") and has_all_parts() and truck == "wreck"


## Paying for Joe: he tows it in tonight; it's in the lot the next morning.
func pay_joe() -> bool:
	if truck != "wreck" or not GameState.spend(JOE_PRICE):
		return false
	truck = "towed"
	truck_ready_day = WorldClock.day + 1
	tick_step("truck", "joe")
	changed.emit()
	return true


func truck_runs() -> bool:
	return active() and truck == "ready"


## Is the truck parked on this lake? (where it's drawn, and where you can drive from)
func truck_here() -> bool:
	return truck_runs() and truck_at == GameState.map_id and TRUCK_PARK.has(GameState.map_id)


func truck_spot() -> Vector2:
	return TRUCK_PARK[GameState.map_id][0] if TRUCK_PARK.has(GameState.map_id) else Vector2.INF


func truck_yaw() -> float:
	return float(TRUCK_PARK[GameState.map_id][1]) if TRUCK_PARK.has(GameState.map_id) else 0.0


## Driving off: the truck (and anything in its bed) goes with you.
func drove_to(map_id: StringName) -> void:
	truck_at = map_id
	changed.emit()


func _found_truck() -> void:
	if flag("saw_truck"):
		return
	set_flag("saw_truck")
	open_goal("truck")
	tick_step("truck", "find")


func _truck_tick() -> void:
	if truck == "towed" and (WorldClock.day > truck_ready_day or (WorldClock.day == truck_ready_day and WorldClock.minutes >= JOE_READY_MIN)):
		truck = "ready"
		truck_at = GameState.HOME_MAP
		finish_goal("truck")
		think_once("truck_ready")
		changed.emit()


func on_asked_boat() -> void:
	hear_rumor("canoe")
	open_goal("canoe")
	if not flag("canoe_found"):
		map_hint.emit(CANOE_HINT, "Canoe?")   # (where he thinks he saw it: close, not exact)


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
	if not active() or goals.is_empty() or not GameState.at_home():
		return ""   # (every spot below is on Turner Pond)
	if goal_open("camp"):
		if Camp.has_camp():
			tick_step("camp", "tent")
		if HomeBase.fire_lit():
			tick_step("camp", "fire")
	if HomeBase.has_axe and not goal_done("axe"):
		finish_goal("axe")
	if not flag("canoe_found") and player_tile != Vector2.INF and player_tile.distance_to(CANOE_AT) < 2.5:
		_found_canoe()
	if player_tile != Vector2.INF:
		for id in PLACES:
			if not id in thoughts_had and player_tile.distance_to(PLACES[id][0]) < float(PLACES[id][1]):
				think_once(id)
	if not found.has("jeep") and player_tile != Vector2.INF and player_tile.distance_to(JEEP_AT) < JEEP_SEEN:
		add_find("jeep")
	if barrel == "buried" and not flag("barrel_found") and player_tile != Vector2.INF and player_tile.distance_to(BARREL_AT) < BARREL_SEEN:
		set_flag("barrel_found")
		open_goal("barrel")
	_pickup_day()
	_truck_tick()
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
	if not active() or not GameState.at_home():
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
	for id in LOOKS:
		var lk: Dictionary = LOOKS[id]
		if not (lk.get("once", false) and id in taken):
			consider.call("look", id, LOOK_LABELS[lk.kind], lk.pos, float(LOOK_REACH_OF.get(id, LOOK_REACH)))
	if truck == "wreck":
		consider.call("truck_look", "", "Look", TRUCK_WRECK_AT, TRUCK_REACH)
		if flag("saw_truck"):
			for id in TRUCK_PARTS:
				if not id in truck_parts and id != cart_part:
					var lbl := "Pick up"
					if id in TRUCK_HEAVY:
						lbl = "Load cart" if GameState.has_gear(&"hand_cart") else "Too heavy"
					consider.call("truck_part", id, lbl, part_pos(id), PART_REACH)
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
		"look":
			return look(String(t.id))
		"truck_look":
			_found_truck()
			_say("truck")
			Camp.acted.emit("pickup")
			changed.emit()
			return "Old truck"
		"truck_part":
			var id := String(t.id)
			if id in truck_parts or not TRUCK_PARTS.has(id):
				return ""
			if id in TRUCK_HEAVY:
				if not GameState.has_gear(&"hand_cart"):
					return "Need a hand cart"
				if not cart_free():
					return "Cart's full"
				cart_part = id
				changed.emit()
				return "%s on the cart" % TRUCK_PARTS[id][0]
			truck_parts.append(id)
			Camp.acted.emit("pickup")
			if has_all_parts():
				tick_step("truck", "parts")
				think_once("truck_parts")
			changed.emit()
			return "%s %d/%d" % [TRUCK_PARTS[id][0], truck_parts.size(), TRUCK_PARTS.size()]
		"barrel_load":
			if not GameState.has_gear(&"hand_cart"):
				return "Need a hand cart"
			barrel = "carried"
			changed.emit()
			return "On the cart"
	return ""


## Reading, searching or picking something up (LOOKS). Returns a line for the HUD.
func look(id: String) -> String:
	var lk: Dictionary = LOOKS.get(id, {})
	if lk.is_empty():
		return ""
	if lk.get("once", false):
		if id in taken:
			return ""
		taken.append(id)
	var said := ""
	if lk.has("find"):
		var f: String = lk.find
		if not found.has(f):
			add_find(f)
			said = String(FINDS[f].label)
		_say(String(lk.get("think", f)))
	elif lk.has("think"):
		_say(String(lk.think))
	if lk.has("flag"):
		set_flag(String(lk.flag))
	if lk.has("sell"):
		old_finds[lk.sell] = int(old_finds.get(lk.sell, 0)) + 1
		said = "Old %s" % lk.sell
	match id:
		"research_sign":
			open_goal("hoax")
			tick_step("hoax", "sign")
		"hoax_proof":
			if not goals.has("hoax"):
				open_goal("hoax")
			tick_step("hoax", "sign")
			tick_step("hoax", "proof")
	Camp.acted.emit("pickup")
	changed.emit()
	return said


## A thought, if there's a line for it (THOUGHT_TEXT): read again, it shows again.
func _say(id: String) -> void:
	if THOUGHT_TEXT.has(id):
		thought.emit(String(THOUGHT_TEXT[id]))


func old_finds_value() -> int:
	var v := 0
	for k in old_finds:
		v += int(old_finds[k]) * int(SELL_PRICE.get(k, 0))
	return v


## Bruce buys the old plates and bottles.
func sell_old_finds() -> int:
	var v := old_finds_value()
	old_finds.clear()
	if v > 0:
		GameState.add_cash(v)
	changed.emit()
	return v


## Showing Bruce the proof closes the hoax goal.
func on_showed_proof() -> void:
	tick_step("hoax", "bruce")


## Setting the cart down (Square while carrying): at the bait shop lot it waits for the
## hazmat pickup.
func set_barrel_down(at: Vector2) -> String:
	if cart_part != "":
		return _set_part_down(at)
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


## A heavy part off the cart: by the truck it goes in; anywhere else it waits on the ground.
func _set_part_down(at: Vector2) -> String:
	var id := cart_part
	cart_part = ""
	if truck == "wreck" and at.distance_to(TRUCK_WRECK_AT) <= DELIVER_REACH:
		part_spots.erase(id)
		truck_parts.append(id)
		if has_all_parts():
			tick_step("truck", "parts")
			think_once("truck_parts")
		changed.emit()
		return "%s at the truck %d/%d" % [TRUCK_PARTS[id][0], truck_parts.size(), TRUCK_PARTS.size()]
	part_spots[id] = at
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
	# (only the home canoe: away, the boat is the boatyard's; in the truck bed it's off the map)
	if boat_ref and is_instance_valid(boat_ref) and active() and GameState.at_home() and not canoe_in_bed:
		canoe_spot = boat_ref.position
		canoe_heading = boat_ref.heading
		canoe_ashore = boat_ref.ashore or boat_ref.carried
	return {"intro_seen": intro_seen, "met_keeper": met_keeper, "goals": goals.duplicate(true),
		"rumors": rumors.duplicate(true), "tips": tips.duplicate(true), "found": found.duplicate(true),
		"thoughts": thoughts_had.duplicate(), "pinned": pinned, "unread": unread,
		"flags": flags.duplicate(), "dam_junk": dam_junk_taken.duplicate(), "treatments": treatments,
		"canoe": [canoe_spot.x, canoe_spot.y, canoe_heading, canoe_ashore] if canoe_spot != Vector2.INF else [],
		"largemouth": largemouth, "trophies": trophies.duplicate(),
		"taken": taken.duplicate(), "old_finds": old_finds.duplicate(),
		"barrel": barrel, "barrel_spot": [barrel_spot.x, barrel_spot.y] if barrel_spot != Vector2.INF else [],
		"truck": truck, "truck_parts": truck_parts.duplicate(), "truck_ready_day": truck_ready_day,
		"truck_at": String(truck_at), "canoe_in_bed": canoe_in_bed, "cart_part": cart_part,
		"part_spots": _vec_dict(part_spots)}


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
	largemouth = int(d.get("largemouth", 0))
	trophies = (d.get("trophies", {}) as Dictionary).duplicate()
	taken = Array(d.get("taken", []))
	old_finds = (d.get("old_finds", {}) as Dictionary).duplicate()
	var c: Array = d.get("canoe", [])
	canoe_spot = Vector2(float(c[0]), float(c[1])) if c.size() >= 4 else Vector2.INF
	canoe_heading = float(c[2]) if c.size() >= 4 else 0.0
	canoe_ashore = bool(c[3]) if c.size() >= 4 else true
	barrel = String(d.get("barrel", "buried"))
	var bs: Array = d.get("barrel_spot", [])
	barrel_spot = Vector2(float(bs[0]), float(bs[1])) if bs.size() == 2 else Vector2.INF
	truck = String(d.get("truck", "wreck"))
	truck_parts = Array(d.get("truck_parts", []))
	truck_ready_day = int(d.get("truck_ready_day", -1))
	truck_at = StringName(d.get("truck_at", ""))
	canoe_in_bed = bool(d.get("canoe_in_bed", false))
	cart_part = String(d.get("cart_part", ""))
	part_spots = {}
	var ps: Dictionary = d.get("part_spots", {})
	for k in ps:
		part_spots[String(k)] = Vector2(float(ps[k][0]), float(ps[k][1]))
	changed.emit()


static func _vec_dict(dv: Dictionary) -> Dictionary:
	var out := {}
	for k in dv:
		out[k] = [dv[k].x, dv[k].y]
	return out
